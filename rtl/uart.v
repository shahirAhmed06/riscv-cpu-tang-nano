// ============================================================================
// uart.v — serial port (transmit + receive)
//
// A UART sends a byte as 10 bits on a single wire: one low START bit,
// 8 data bits (least-significant first), one high STOP bit. The line
// idles high. Both ends agree on the bit duration in advance — that's
// the "baud rate". At 115200 baud with a 27 MHz clock, one bit lasts
// 27_000_000 / 115_200 = 234.4 clock cycles (DIV below).
//
// On the Tang Nano 9K this wire runs into the on-board USB chip, which
// presents it to your PC as /dev/ttyUSB* — so printf() from the CPU
// lands in a terminal window.
// ============================================================================

module uart_tx #(
    parameter integer DIV = 234        // clocks per bit
)(
    input  wire       clk,
    input  wire       resetn,
    input  wire       start,           // one-cycle pulse: send `data`
    input  wire [7:0] data,
    output wire       busy,
    output wire       tx
);
    reg [9:0]  shift;   // {stop, data[7:0], start}
    reg [3:0]  bits;    // bits left to send
    reg [15:0] cnt;

    assign busy = (bits != 0);
    assign tx   = busy ? shift[0] : 1'b1;   // idle high

    always @(posedge clk) begin
        if (!resetn) begin
            bits  <= 0;
            shift <= 10'b1111111111;
            cnt   <= 0;
        end else if (!busy) begin
            if (start) begin
                shift <= {1'b1, data, 1'b0};
                bits  <= 10;
                cnt   <= 0;
            end
        end else if (cnt == DIV - 1) begin
            cnt   <= 0;
            shift <= {1'b1, shift[9:1]};    // shift right, fill with idle level
            bits  <= bits - 1;
        end else
            cnt <= cnt + 1;
    end
endmodule


module uart_rx #(
    parameter integer DIV = 234
)(
    input  wire       clk,
    input  wire       resetn,
    input  wire       rx,
    output reg  [7:0] data,
    output reg        avail,           // sticky: a byte is waiting
    input  wire       clear            // one-cycle pulse: byte was read
);
    // Two flip-flops synchronize the async input to our clock. Without
    // this, a transition arriving right at a clock edge can leave a
    // flip-flop metastable — the classic hardware gotcha.
    reg [1:0] sync;
    always @(posedge clk) sync <= {sync[0], rx};
    wire rxs = sync[1];

    localparam [1:0] R_IDLE = 0, R_START = 1, R_DATA = 2, R_STOP = 3;
    reg [1:0]  rstate;
    reg [15:0] cnt;
    reg [2:0]  biti;
    reg [7:0]  sr;

    always @(posedge clk) begin
        if (!resetn) begin
            rstate <= R_IDLE;
            avail  <= 0;
            cnt    <= 0;
            biti   <= 0;
        end else begin
            if (clear) avail <= 0;
            case (rstate)
                R_IDLE: if (!rxs) begin           // falling edge = start bit
                    cnt    <= DIV / 2;            // aim for mid-bit sampling
                    rstate <= R_START;
                end
                R_START: if (cnt == 0) begin
                    if (!rxs) begin               // still low: genuine start
                        cnt    <= DIV - 1;
                        biti   <= 0;
                        rstate <= R_DATA;
                    end else
                        rstate <= R_IDLE;         // glitch, ignore
                end else
                    cnt <= cnt - 1;
                R_DATA: if (cnt == 0) begin
                    sr   <= {rxs, sr[7:1]};       // LSB arrives first
                    cnt  <= DIV - 1;
                    if (biti == 7)
                        rstate <= R_STOP;
                    else
                        biti <= biti + 1;
                end else
                    cnt <= cnt - 1;
                R_STOP: if (cnt == 0) begin
                    if (rxs) begin                // valid stop bit
                        data  <= sr;
                        avail <= 1;
                    end
                    rstate <= R_IDLE;
                end else
                    cnt <= cnt - 1;
            endcase
        end
    end
endmodule
