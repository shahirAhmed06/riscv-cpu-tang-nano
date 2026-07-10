// ============================================================================
// soc.v — the "system on chip": CPU + RAM + peripherals on one bus
//
// The CPU alone can only compute; this file gives it somewhere to live.
// It wires the core's memory port to:
//
//   0x0000_0000 .. 0x0000_7FFF   32 KB RAM (FPGA block RAM, holds code+data,
//                                preloaded with the program at bitstream time)
//   0x1000_0000 + 0x00           UART data   (write: send byte / read: recv byte)
//   0x1000_0000 + 0x04           UART status (bit0 tx_busy, bit1 rx_avail)
//   0x1000_0000 + 0x10           LEDs        (write, 6 bits)
//   0x1000_0000 + 0x14           buttons     (read, 2 bits, 1 = pressed)
//   0x1000_0000 + 0x20/0x24      cycle counter lo/hi (64-bit, reads of `lo`
//                                snapshot `hi` so the pair is consistent)
//   0x1000_0000 + 0xF0           sim-exit: in simulation the testbench ends
//                                the run when written; harmless on hardware
//
// "Memory-mapped I/O": peripherals pretend to be memory addresses, so
// C code talks to hardware with plain pointer reads/writes.
// ============================================================================

`ifndef FIRMWARE_HEX
`define FIRMWARE_HEX "build/firmware.hex"
`endif

module soc #(
    parameter integer CLK_HZ = 27_000_000,
    parameter integer BAUD   = 115_200
)(
    input  wire       clk,
    output wire [5:0] led,        // active-high here; board top inverts as needed
    output wire       uart_txd,
    input  wire       uart_rxd,
    input  wire [1:0] btn         // active-high here (1 = pressed)
);
    // ------------------------------------------------------------------
    // Power-on reset: hold the system in reset for the first 256 clocks.
    // FPGA registers wake up with known values after configuration, which
    // is what makes this simple counter trick legitimate.
    // ------------------------------------------------------------------
    reg [7:0] rstcnt = 0;
    wire resetn = &rstcnt;
    always @(posedge clk) if (!resetn) rstcnt <= rstcnt + 1;

    // ------------------------------------------------------------------
    // CPU
    // ------------------------------------------------------------------
    wire        mem_valid;
    wire [31:0] mem_addr;
    wire [31:0] mem_wdata;
    wire [3:0]  mem_wstrb;
    wire [31:0] mem_rdata;
    wire        cpu_trap;

    reg         mem_ready;

    cpu u_cpu (
        .clk       (clk),
        .resetn    (resetn),
        .mem_valid (mem_valid),
        .mem_addr  (mem_addr),
        .mem_wdata (mem_wdata),
        .mem_wstrb (mem_wstrb),
        .mem_ready (mem_ready),
        .mem_rdata (mem_rdata),
        .trap      (cpu_trap)
    );

    // Every device here answers in exactly one cycle, so the bus protocol
    // collapses to: `do_op` fires on the first cycle of each transaction,
    // and mem_ready pulses on the next.
    wire do_op = mem_valid && !mem_ready;
    always @(posedge clk) mem_ready <= resetn && do_op;

    wire sel_ram = (mem_addr[31:28] == 4'h0);
    wire sel_io  = (mem_addr[31:28] == 4'h1);
    wire [7:0] io_reg = mem_addr[7:0];

    // ------------------------------------------------------------------
    // RAM: 8192 x 32 bits = 32 KB, byte-writable, program preloaded by
    // $readmemh (the synthesizer bakes the hex file into the block RAM
    // initialization, so "flashing the board" includes the program).
    // ------------------------------------------------------------------
    reg [31:0] ram [0:8191];
    initial $readmemh(`FIRMWARE_HEX, ram);

    wire [12:0] ram_word = mem_addr[14:2];   // word index: drop the 2 byte bits
    reg  [31:0] ram_rdata;

    always @(posedge clk) begin
        if (do_op && sel_ram) begin
            if (mem_wstrb[0]) ram[ram_word][7:0]   <= mem_wdata[7:0];
            if (mem_wstrb[1]) ram[ram_word][15:8]  <= mem_wdata[15:8];
            if (mem_wstrb[2]) ram[ram_word][23:16] <= mem_wdata[23:16];
            if (mem_wstrb[3]) ram[ram_word][31:24] <= mem_wdata[31:24];
            ram_rdata <= ram[ram_word];
        end
    end

    // ------------------------------------------------------------------
    // Peripherals
    // ------------------------------------------------------------------
    localparam integer UART_DIV = CLK_HZ / BAUD;

    wire       tx_busy;
    wire [7:0] rx_data;
    wire       rx_avail;

    wire uart_wr = do_op && sel_io && (io_reg == 8'h00) && mem_wstrb[0];
    wire uart_rd = do_op && sel_io && (io_reg == 8'h00) && (mem_wstrb == 4'b0);

    uart_tx #(.DIV(UART_DIV)) u_tx (
        .clk(clk), .resetn(resetn),
        .start(uart_wr), .data(mem_wdata[7:0]),
        .busy(tx_busy), .tx(uart_txd)
    );

    uart_rx #(.DIV(UART_DIV)) u_rx (
        .clk(clk), .resetn(resetn),
        .rx(uart_rxd),
        .data(rx_data), .avail(rx_avail), .clear(uart_rd)
    );

    reg [5:0] led_reg;
    always @(posedge clk) begin
        if (!resetn) led_reg <= 6'b0;
        else if (do_op && sel_io && (io_reg == 8'h10) && mem_wstrb[0])
            led_reg <= mem_wdata[5:0];
    end
    // On a trap, override the LEDs to all-on: a visible "the CPU crashed".
    assign led = cpu_trap ? 6'b111111 : led_reg;

    // Button synchronizers (buttons are asynchronous mechanical inputs)
    reg [1:0] btn_s0, btn_s1;
    always @(posedge clk) begin
        btn_s0 <= btn;
        btn_s1 <= btn_s0;
    end

    // 64-bit cycle counter; reading `lo` snapshots `hi`
    reg [63:0] cycle_cnt;
    reg [31:0] cycle_hi_snap;
    always @(posedge clk) begin
        if (!resetn) cycle_cnt <= 64'b0;
        else cycle_cnt <= cycle_cnt + 1;
    end

    // Simulation exit register (testbench watches these; inert on hardware)
    reg        sim_exit;
    reg [31:0] sim_exit_code;
    always @(posedge clk) begin
        if (!resetn) sim_exit <= 1'b0;
        else if (do_op && sel_io && (io_reg == 8'hF0) && (mem_wstrb != 4'b0)) begin
            sim_exit      <= 1'b1;
            sim_exit_code <= mem_wdata;
        end
    end

    // I/O read mux (registered, like the RAM, so both take one cycle)
    reg [31:0] io_rdata;
    reg        rsel_ram;
    always @(posedge clk) begin
        if (do_op) begin
            rsel_ram <= sel_ram;
            case (io_reg)
                8'h00: io_rdata <= {24'b0, rx_data};
                8'h04: io_rdata <= {30'b0, rx_avail, tx_busy};
                8'h10: io_rdata <= {26'b0, led_reg};
                8'h14: io_rdata <= {30'b0, btn_s1};
                8'h20: begin
                    io_rdata      <= cycle_cnt[31:0];
                    cycle_hi_snap <= cycle_cnt[63:32];
                end
                8'h24: io_rdata <= cycle_hi_snap;
                default: io_rdata <= 32'b0;
            endcase
        end
    end

    assign mem_rdata = rsel_ram ? ram_rdata : io_rdata;

endmodule
