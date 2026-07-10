// ============================================================================
// cpu.v — a multi-cycle RISC-V RV32I CPU core
//
// This is the whole CPU. Everything else in this repo is either memory,
// peripherals, or tooling.
//
// Design: a 3-state machine. Every instruction goes:
//
//   FETCH  --> read the 32-bit instruction at address `pc` from memory
//   EXEC   --> decode it, read registers, compute; most instructions finish
//              here (write result, bump pc, back to FETCH)
//   MEM    --> only loads/stores take this extra state, to do their memory
//              access
//   TRAP   --> parking state for illegal instructions, misaligned accesses,
//              and ebreak/ecall. The core halts here and raises `trap`.
//
// No pipeline. That costs ~3x in speed but means there are no hazards, no
// forwarding, no flushes — every instruction runs to completion before the
// next begins, exactly like the textbook fetch/decode/execute story.
//
// Memory interface (one shared port for instructions and data):
//   The core asserts mem_valid with an address (and wstrb+wdata for writes),
//   and holds everything stable until the memory answers with mem_ready=1.
//   wstrb is a 4-bit "write strobe": one bit per byte lane of the 32-bit
//   word. wstrb=0000 means "this is a read". This handshake lets slow
//   memories (like the PSRAM we may use later) simply delay mem_ready.
// ============================================================================

module cpu (
    input  wire        clk,
    input  wire        resetn,      // active-low reset

    output reg         mem_valid,
    output reg  [31:0] mem_addr,
    output reg  [31:0] mem_wdata,
    output reg  [3:0]  mem_wstrb,   // 0000 = read, else byte-lane write enables
    input  wire        mem_ready,
    input  wire [31:0] mem_rdata,

    output reg         trap         // high forever once the core hits TRAP
);

    // ------------------------------------------------------------------
    // State
    // ------------------------------------------------------------------
    localparam [1:0] ST_FETCH = 2'd0,
                     ST_EXEC  = 2'd1,
                     ST_MEM   = 2'd2,
                     ST_TRAP  = 2'd3;

    reg [1:0]  state;
    reg [31:0] pc;
    reg [31:0] instr;       // instruction register, latched at end of FETCH

    // Load/store details latched during EXEC, used during MEM
    reg [31:0] m_addr;
    reg [31:0] m_wdata;
    reg [3:0]  m_wstrb;
    reg        m_isload;
    reg [2:0]  m_funct3;
    reg [4:0]  m_rd;

    // ------------------------------------------------------------------
    // Register file: 32 registers of 32 bits. x0 is hardwired to zero —
    // we implement that by never writing it and forcing reads of it to 0.
    // ------------------------------------------------------------------
    reg [31:0] rf [0:31];

    integer i;
    initial for (i = 0; i < 32; i = i + 1) rf[i] = 32'b0;

    // ------------------------------------------------------------------
    // Instruction decode. RISC-V packs fields into fixed bit positions,
    // which is why this is just wire slicing — no lookup tables needed.
    // ------------------------------------------------------------------
    wire [6:0] opcode = instr[6:0];
    wire [4:0] rd     = instr[11:7];
    wire [2:0] funct3 = instr[14:12];
    wire [4:0] rs1    = instr[19:15];
    wire [4:0] rs2    = instr[24:20];
    wire [6:0] funct7 = instr[31:25];

    wire [31:0] rs1_val = (rs1 != 5'd0) ? rf[rs1] : 32'd0;
    wire [31:0] rs2_val = (rs2 != 5'd0) ? rf[rs2] : 32'd0;

    // The five immediate formats. All are sign-extended from bit 31 of the
    // instruction (a deliberate ISA choice: the sign bit is always in the
    // same place, so this logic stays cheap).
    wire [31:0] imm_i = {{20{instr[31]}}, instr[31:20]};
    wire [31:0] imm_s = {{20{instr[31]}}, instr[31:25], instr[11:7]};
    wire [31:0] imm_b = {{19{instr[31]}}, instr[31], instr[7], instr[30:25], instr[11:8], 1'b0};
    wire [31:0] imm_u = {instr[31:12], 12'b0};
    wire [31:0] imm_j = {{11{instr[31]}}, instr[31], instr[19:12], instr[20], instr[30:21], 1'b0};

    wire is_op    = (opcode == 7'b0110011);  // register-register ALU ops
    wire is_opimm = (opcode == 7'b0010011);  // register-immediate ALU ops

    // ------------------------------------------------------------------
    // ALU. funct3 selects the operation; instr[30] disambiguates
    // ADD/SUB and SRL/SRA (logical vs arithmetic right shift).
    // ------------------------------------------------------------------
    wire [31:0] alu_b  = is_op ? rs2_val : imm_i;
    wire [4:0]  shamt  = is_op ? rs2_val[4:0] : instr[24:20];
    wire        do_sub = is_op && instr[30];
    wire        do_sra = instr[30];

    // SRA computed as its own wire: inside a ?: with an unsigned branch,
    // Verilog silently treats >>> as a LOGICAL shift (signedness of an
    // expression comes from ALL its operands). The riscv-tests suite
    // caught exactly this.
    wire [31:0] sra_result = $signed(rs1_val) >>> shamt;

    reg [31:0] alu;
    always @* begin
        case (funct3)
            3'b000: alu = do_sub ? (rs1_val - alu_b) : (rs1_val + alu_b); // ADD/SUB
            3'b001: alu = rs1_val << shamt;                               // SLL
            3'b010: alu = {31'b0, $signed(rs1_val) < $signed(alu_b)};     // SLT
            3'b011: alu = {31'b0, rs1_val < alu_b};                       // SLTU
            3'b100: alu = rs1_val ^ alu_b;                                // XOR
            3'b101: alu = do_sra ? sra_result : (rs1_val >> shamt);       // SRL/SRA
            3'b110: alu = rs1_val | alu_b;                                // OR
            3'b111: alu = rs1_val & alu_b;                                // AND
        endcase
    end

    // funct7 must match the spec exactly, otherwise the encoding is illegal
    // (catching this is what makes the compliance tests pass).
    wire f7_zero  = (funct7 == 7'b0000000);
    wire f7_alt   = (funct7 == 7'b0100000);
    wire illegal_alu =
        (is_opimm && funct3 == 3'b001 && !f7_zero)             ||  // SLLI
        (is_opimm && funct3 == 3'b101 && !(f7_zero || f7_alt)) ||  // SRLI/SRAI
        (is_op    && funct3 == 3'b000 && !(f7_zero || f7_alt)) ||  // ADD/SUB
        (is_op    && funct3 == 3'b101 && !(f7_zero || f7_alt)) ||  // SRL/SRA
        (is_op    && funct3 != 3'b000 && funct3 != 3'b101 && !f7_zero);

    // ------------------------------------------------------------------
    // Branch condition
    // ------------------------------------------------------------------
    reg branch_taken;
    always @* begin
        case (funct3)
            3'b000:  branch_taken = (rs1_val == rs2_val);                    // BEQ
            3'b001:  branch_taken = (rs1_val != rs2_val);                    // BNE
            3'b100:  branch_taken = ($signed(rs1_val) <  $signed(rs2_val));  // BLT
            3'b101:  branch_taken = ($signed(rs1_val) >= $signed(rs2_val));  // BGE
            3'b110:  branch_taken = (rs1_val <  rs2_val);                    // BLTU
            3'b111:  branch_taken = (rs1_val >= rs2_val);                    // BGEU
            default: branch_taken = 1'b0;                                    // 010/011 illegal
        endcase
    end

    // ------------------------------------------------------------------
    // Effective addresses and targets
    // ------------------------------------------------------------------
    wire [31:0] jal_target  = pc + imm_j;
    wire [31:0] br_target   = pc + imm_b;
    wire [31:0] jalr_target = (rs1_val + imm_i) & 32'hFFFF_FFFE; // spec: clear bit 0
    wire [31:0] load_addr   = rs1_val + imm_i;
    wire [31:0] store_addr  = rs1_val + imm_s;

    // Alignment checks: a 32-bit access must land on a 4-byte boundary,
    // 16-bit on 2 bytes. We trap on violations rather than silently
    // returning garbage — much kinder when debugging software.
    wire load_misaligned  = (funct3[1:0] == 2'b01 && load_addr[0])         ||
                            (funct3[1:0] == 2'b10 && load_addr[1:0] != 2'b00);
    wire store_misaligned = (funct3 == 3'b001 && store_addr[0])            ||
                            (funct3 == 3'b010 && store_addr[1:0] != 2'b00);

    wire load_legal  = (funct3 == 3'b000) || (funct3 == 3'b001) || (funct3 == 3'b010) ||
                       (funct3 == 3'b100) || (funct3 == 3'b101);
    wire store_legal = (funct3 == 3'b000) || (funct3 == 3'b001) || (funct3 == 3'b010);

    // Store data placement: replicate the byte/halfword across all lanes,
    // then let wstrb pick which lanes the memory actually writes.
    reg [31:0] s_data;
    reg [3:0]  s_strb;
    always @* begin
        case (funct3)
            3'b000: begin s_data = {4{rs2_val[7:0]}};   s_strb = 4'b0001 << store_addr[1:0];        end // SB
            3'b001: begin s_data = {2{rs2_val[15:0]}};  s_strb = store_addr[1] ? 4'b1100 : 4'b0011; end // SH
            default:begin s_data = rs2_val;             s_strb = 4'b1111;                           end // SW
        endcase
    end

    // Load result extraction: shift the addressed byte down to bit 0,
    // then sign- or zero-extend per the load type.
    wire [31:0] l_shifted = mem_rdata >> {m_addr[1:0], 3'b000};
    reg  [31:0] load_result;
    always @* begin
        case (m_funct3)
            3'b000:  load_result = {{24{l_shifted[7]}},  l_shifted[7:0]};  // LB
            3'b001:  load_result = {{16{l_shifted[15]}}, l_shifted[15:0]}; // LH
            3'b100:  load_result = {24'b0, l_shifted[7:0]};                // LBU
            3'b101:  load_result = {16'b0, l_shifted[15:0]};               // LHU
            default: load_result = l_shifted;                              // LW
        endcase
    end

    // ------------------------------------------------------------------
    // Memory port outputs (combinational from state)
    // ------------------------------------------------------------------
    always @* begin
        mem_valid = 1'b0;
        mem_addr  = 32'b0;
        mem_wdata = 32'b0;
        mem_wstrb = 4'b0;
        case (state)
            ST_FETCH: begin
                mem_valid = 1'b1;
                mem_addr  = pc;
            end
            ST_MEM: begin
                mem_valid = 1'b1;
                mem_addr  = m_addr;
                mem_wdata = m_wdata;
                mem_wstrb = m_wstrb;
            end
            default: ;
        endcase
    end

    // ------------------------------------------------------------------
    // The main state machine.
    //
    // Verilog note for later reading: `<=` is a *non-blocking* assignment.
    // All right-hand sides are evaluated with the values from the start of
    // this clock edge, and all updates land together at the end of it.
    // When the same register is assigned twice in one pass, the LAST
    // assignment wins — we use that: `state <= ST_FETCH; pc <= pc + 4;`
    // act as defaults that specific cases below override.
    // ------------------------------------------------------------------
    always @(posedge clk) begin
        if (!resetn) begin
            state <= ST_FETCH;
            pc    <= 32'h0000_0000;   // the reset vector: execution starts here
            trap  <= 1'b0;
        end else begin
            case (state)

                ST_FETCH: if (mem_ready) begin
                    instr <= mem_rdata;
                    state <= ST_EXEC;
                end

                ST_EXEC: begin
                    state <= ST_FETCH;   // default: instruction done in this cycle
                    pc    <= pc + 4;     // default: fall through to next instruction

                    case (opcode)

                        7'b0110111:                                   // LUI
                            if (rd != 0) rf[rd] <= imm_u;

                        7'b0010111:                                   // AUIPC
                            if (rd != 0) rf[rd] <= pc + imm_u;

                        7'b1101111: begin                             // JAL
                            if (jal_target[1:0] != 2'b00) begin
                                state <= ST_TRAP; pc <= pc;
                            end else begin
                                if (rd != 0) rf[rd] <= pc + 4;
                                pc <= jal_target;
                            end
                        end

                        7'b1100111: begin                             // JALR
                            if (funct3 != 3'b000 || jalr_target[1]) begin
                                state <= ST_TRAP; pc <= pc;
                            end else begin
                                if (rd != 0) rf[rd] <= pc + 4;
                                pc <= jalr_target;
                            end
                        end

                        7'b1100011: begin                             // branches
                            if (funct3 == 3'b010 || funct3 == 3'b011) begin
                                state <= ST_TRAP; pc <= pc;
                            end else if (branch_taken) begin
                                if (br_target[1:0] != 2'b00) begin
                                    state <= ST_TRAP; pc <= pc;
                                end else
                                    pc <= br_target;
                            end
                            // not taken: defaults already advance pc by 4
                        end

                        7'b0000011: begin                             // loads
                            if (!load_legal || load_misaligned) begin
                                state <= ST_TRAP; pc <= pc;
                            end else begin
                                m_addr   <= load_addr;
                                m_wstrb  <= 4'b0000;
                                m_isload <= 1'b1;
                                m_funct3 <= funct3;
                                m_rd     <= rd;
                                state    <= ST_MEM;
                            end
                        end

                        7'b0100011: begin                             // stores
                            if (!store_legal || store_misaligned) begin
                                state <= ST_TRAP; pc <= pc;
                            end else begin
                                m_addr   <= store_addr;
                                m_wdata  <= s_data;
                                m_wstrb  <= s_strb;
                                m_isload <= 1'b0;
                                state    <= ST_MEM;
                            end
                        end

                        7'b0010011, 7'b0110011: begin                 // ALU ops
                            if (illegal_alu) begin
                                state <= ST_TRAP; pc <= pc;
                            end else if (rd != 0)
                                rf[rd] <= alu;
                        end

                        7'b0001111: ;   // FENCE — a no-op here: one core, no cache

                        // SYSTEM: ECALL/EBREAK/CSRs. v1 has no CSRs and no
                        // interrupt machinery, so all of these halt the core.
                        // Software uses EBREAK as "stop here" (and the
                        // testbench treats it as end-of-simulation).
                        7'b1110011: begin state <= ST_TRAP; pc <= pc; end

                        default:    begin state <= ST_TRAP; pc <= pc; end
                    endcase
                end

                ST_MEM: if (mem_ready) begin
                    if (m_isload && m_rd != 0)
                        rf[m_rd] <= load_result;
                    state <= ST_FETCH;
                end

                ST_TRAP: trap <= 1'b1;

            endcase
        end
    end

endmodule
