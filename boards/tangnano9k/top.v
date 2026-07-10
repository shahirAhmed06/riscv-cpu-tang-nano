// top.v — Tang Nano 9K board wrapper.
//
// The SoC itself is board-agnostic; this file adapts its ports to this
// board's electrical quirks: LEDs and buttons are ACTIVE LOW (wired to
// ground when on/pressed), so we invert both here and keep the logical
// active-high convention everywhere else.

module top (
    input  wire       clk,       // 27 MHz on-board crystal
    output wire [5:0] led,       // active low
    output wire       uart_tx,   // to the on-board USB-serial chip
    input  wire       uart_rx,
    input  wire [1:0] btn        // active low
);
    wire [5:0] led_soc;

    soc u_soc (
        .clk      (clk),
        .led      (led_soc),
        .uart_txd (uart_tx),
        .uart_rxd (uart_rx),
        .btn      (~btn)
    );

    assign led = ~led_soc;
endmodule
