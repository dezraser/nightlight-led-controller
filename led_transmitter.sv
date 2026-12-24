`timescale 1ns / 1ps

// ws2812_tx: drives all LED strips at once with exact WS2812B timing.
// One shared controller and state machine, one 24-bit colour register per strip.

module ws2812_tx #(
    parameter int NUM_STRIPS = 10,     // number of strips
    parameter int NUM_LEDS   = 60,     // LEDs per strip (60 on the current strips)
    parameter int CYCLE_BIT    = 15,
    parameter int CYCLE_T0H    = 5,
    parameter int CYCLE_T1H    = 10,
    parameter int CYCLE_LATCH  = 3600
) (
    input  logic                             clk,
    input  logic                             reset,        // synchronous, active high
    input  logic                             start,      // 1-cycle pulse: send a frame
    input  logic [NUM_STRIPS-1:0][23:0]      pixel_rgb,  // LED led_idx's colour, per strip
    output logic [$clog2(NUM_LEDS + 1)-1:0]  led_idx,    // LED number needed next
    output logic                             busy,
    output logic [NUM_STRIPS-1:0]            dout        // to the strips, via level shifters
);

    localparam int INDEXWIDTH = $clog2(NUM_LEDS + 1);
    localparam int BITWIDTH = $clog2(CYCLE_BIT);     // 15 cycles per bit (4 bits)
    localparam int LATCHWIDTH = $clog2(CYCLE_LATCH);   // 3600 cycles (12 bits)

    // ---- shared control ----
    logic [BITWIDTH-1:0] cycle_in_bit;  // position inside the current bit, 0..14
    logic [4:0]      bits_left;   // which bit of the LED is on the wire, 23 down to 0
    logic [LATCHWIDTH-1:0] latch_count;   // counts the 300 us wait, 0..3599
 
    // ---- per strip ----
    logic [NUM_STRIPS-1:0][23:0] colour_register;  // the colour of the LED being sent, per strip
 
    typedef enum logic [1:0] {IDLE, SEND, LATCH} state_t;
    state_t state;
 
    assign busy = (state != IDLE);
 
    always_ff @(posedge clk) begin
        if (reset) begin
            state      <= IDLE;
            led_idx    <= '0;
            cycle_in_bit <= '0;
            bits_left  <= '0;
            latch_count  <= '0;
            colour_register     <= '0;
            dout       <= '0;
        end else begin
            dout <= '0;  // all lines low unless SEND says otherwise
 
            case (state)
                // Waiting. led_idx is 0 here, so pixel_rgb already holds LED 0's colours.
                IDLE: begin
                    if (start) begin
                        colour_register <= pixel_rgb;
                        led_idx    <= INDEXWIDTH'(1);   // ask for LED 1 while LED 0 is sent
                        bits_left  <= 5'd23;
                        cycle_in_bit <= '0;
                        state      <= SEND;
                    end
                end
 
                // Send 24 bits per LED on every strip at once. For each bit the line goes
                // high, then low after 5 cycles (a 0) or 10 cycles (a 1). dout is a register
                // output, so the waveform cannot glitch.
                SEND: begin
                    for (int s = 0; s < NUM_STRIPS; s++) //NUM_STRIPS copies of the comparator and output flip-flop running in parallel, per strip
                        dout[s] <= (cycle_in_bit < BITWIDTH'(colour_register[s][bits_left] ? CYCLE_T1H : CYCLE_T0H)); 
                    if (cycle_in_bit == BITWIDTH'(CYCLE_BIT - 1)) begin   // end of this bit
                        cycle_in_bit <= '0;
                        if (bits_left == 0) begin                 // end of this LED
                            if (led_idx == INDEXWIDTH'(NUM_LEDS)) begin
                                state <= LATCH;                   // every LED sent, transition to LATCH
                            end else begin
                                colour_register <= pixel_rgb; // load next LED
                                led_idx <= led_idx + 1'b1;
                                bits_left <= 5'd23;
                            end
                        end else begin //move to next bit in the current LED
                            bits_left <= bits_left - 1'b1;
                        end
                    end else begin //keep counting cycles within one bit
                        cycle_in_bit <= cycle_in_bit + 1'b1;
                    end
                end
 
                // Hold every line low so the strips latch and display the frame.
                LATCH: begin
                    if (latch_count == LATCHWIDTH'(CYCLE_LATCH - 1)) begin
                        latch_count <= '0;
                        led_idx <= '0;
                        state <= IDLE;
                    end else begin
                        latch_count <= latch_count + 1'b1;
                    end
                end
 
                default: state <= IDLE;
            endcase
        end
    end  
endmodule
