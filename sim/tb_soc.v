// ============================================================================
// tb_soc.v — simulation testbench
//
// This file never becomes hardware. It wraps the SoC in a fake world:
// generates a clock, watches the bus, and turns UART writes into console
// output so you see printf() instantly (rather than decoding the serial
// waveform at real-time speed).
//
// Run:  make sim                  (console output only)
//       make sim PLUSARGS=+vcd    (also dump build/waves.vcd for gtkwave)
// ============================================================================
`timescale 1ns/1ps

module tb;

    reg clk = 0;
    always #18.5 clk = ~clk;    // ~27 MHz

    wire [5:0] led;
    wire       uart_txd;
    reg        uart_rxd = 1'b1; // idle high
    reg  [1:0] btn = 2'b00;

    soc dut (
        .clk      (clk),
        .led      (led),
        .uart_txd (uart_txd),
        .uart_rxd (uart_rxd),
        .btn      (btn)
    );

    initial begin
        if ($test$plusargs("vcd")) begin
            $dumpfile("build/waves.vcd");
            $dumpvars(0, tb);
        end
    end

    // Console: snoop writes to the UART data register on the bus
    always @(posedge clk)
        if (dut.uart_wr) begin
            $write("%c", dut.mem_wdata[7:0]);
            $fflush(32'h8000_0001);
        end

    // Clean exit: firmware wrote its exit code to the sim-exit register
    always @(posedge clk)
        if (dut.sim_exit) begin
            $display("\n[TB] program exited with code %0d after %0d cycles",
                     dut.sim_exit_code, dut.cycle_cnt);
            if (dut.sim_exit_code == 0) $display("[TB] PASS");
            else                        $display("[TB] FAIL");
            $finish;
        end

    // Trap: the CPU halted (illegal instruction, misaligned access, ebreak)
    always @(posedge clk)
        if (dut.cpu_trap) begin
            $display("\n[TB] CPU TRAP at pc=%08h instr=%08h",
                     dut.u_cpu.pc, dut.u_cpu.instr);
            $finish;
        end

    // Safety net
    initial begin
        repeat (20_000_000) @(posedge clk);
        $display("\n[TB] TIMEOUT — program never exited");
        $finish;
    end

endmodule
