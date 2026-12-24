`timescale 1ns / 1ps

//   Buttons (university board):  btn[0] - static image   btn[1] - chase
//                                btn[2] - colour cycle   btn[3] - off
//   Every 25 ms the animation moves on one step and a frame is sent to all strips.
//   After TIMEOUT_SECONDS without a button press, the strips switch off.
//   Cmod LED 0 blinks once a second while the design is running (heartbeat representation).
//
// Inside: reset synchroniser -> 4 button debouncers -> mode register and timers
//         -> pattern functions (patterns_pkg) -> one shared ws2812_tx -> strips
 
 // J1 pins 29 to 38 on the university fpga board (MUST BE ADJUSTED) are assigned as outputs from which data goes to led strips
 //J2 pin 0 is assigned as a shared ground (MUST BE ADJUSTED)
 //The Cmod device must share a ground with the LEDs
module top_level_module
    import patterns_package::*;
#(
    parameter int NUM_STRIPS         = 10,       // number of strips
    parameter int CLOCK_HZ           = 12000000, //clock frequency in Hz
    parameter int TICK_HZ            = 40,       // 25 ms per tick
    parameter int COLOUR_SECONDS     = 5,        // code 3: delay(5000) between colours
    parameter int TIMEOUT_SECONDS    = 60,       // switch off after this much time if no press took place
    parameter int DEBOUNCE_CYCLES    = 120000,  // 10 ms at 12 MHz clock frequency
    parameter bit BUTTON_ACTIVE_HIGH = 1'b1      // university board buttons read 1 when pressed
) (
    input  logic                  system_clk,      // 12 MHz oscillator on the Cmod
    input  logic                  reset_button,   // Cmod button 0
    input  logic [3:0]            button,         // university board buttons
    output logic [NUM_STRIPS-1:0] strip_dout,  // to the LED strips
    output logic                  heartbeat    // Cmod LED 0
);
 
    // ---------------------------------------------------------------------------
    // Derived numbers
    // ---------------------------------------------------------------------------
    localparam int TICK_CYCLES   = CLOCK_HZ / TICK_HZ;            // 300,000 cycles = 25 ms
    localparam int COLOUR_TICKS  = COLOUR_SECONDS * TICK_HZ;      // 200 ticks = 5 s
    localparam int TIMEOUT_TICKS = TIMEOUT_SECONDS * TICK_HZ;     // 2,400 ticks = 60 s
    localparam int BLINK_TICKS   = TICK_HZ / 2;                   // 20 ticks = 0.5 s
 
    localparam int TICKWIDTH     = $clog2(TICK_CYCLES);
    localparam int COLOURWIDTH   = $clog2(COLOUR_TICKS);
    localparam int TIMEOUTWIDTH  = $clog2(TIMEOUT_TICKS);
    localparam int BLINKWIDTH    = $clog2(BLINK_TICKS);
    localparam int STEPWIDTH     = $clog2(NUM_LEDS);              // chase position 0..59
    localparam int INDEXWIDTH    = $clog2(NUM_LEDS + 1);          // must match ws2812_tx
 
    
    // 1. Reset synchroniser
    logic [1:0] reset_sync;
    logic       reset;
 
    always_ff @(posedge system_clk)
        reset_sync <= {reset_sync[0], reset_button};
 
    assign reset = reset_sync[1];
 
   
    // 2. Four debounced buttons: press[b] is a one-cycle pulse per press
    logic [3:0] press;
 
    for (genvar b = 0; b < 4; b++) begin : g_button
        button_debounce #(
            .STABLE_CYCLES (DEBOUNCE_CYCLES),
            .ACTIVE_HIGH   (BUTTON_ACTIVE_HIGH)
        ) u_debounce (
            .clk       (system_clk),
            .reset     (reset),
            .button_pin (button[b]),
            .pressed   (press[b])
        );
    end
 
   
    // 3. Mode register, 25 ms tick, animation state, timeout and heartbeat
    typedef enum logic [1:0] {MODE_OFF, MODE_IMAGE, MODE_CHASE, MODE_CYCLE} mode_t;
    mode_t mode;
 
    logic [TICKWIDTH-1:0]    tick_count;    // counts clock cycles up to one tick
    logic                    tick;          // one-cycle pulse every 25 ms
    logic                    start;         // tick delayed by one cycle: starts a frame
    logic [STEPWIDTH-1:0]    step;          // chase position, the C++ loop variable i
    logic [1:0]              colour;        // colour cycle: 0 red, 1 green, 2 blue, 3 white
    logic [COLOURWIDTH-1:0]  colour_ticks;  // counts ticks up to 5 s
    logic [TIMEOUTWIDTH-1:0] idle_ticks;    // counts ticks since the last press
    logic [BLINKWIDTH-1:0]   blink_ticks;   // counts ticks up to 0.5 s
    logic capture;
    mode_t frame_mode;  
    logic [STEPWIDTH-1:0] frame_step;  
    logic [1:0] frame_colour;
 
    always_ff @(posedge system_clk) begin
        if (reset) begin
            tick_count   <= '0;
            tick         <= 1'b0;
            start        <= 1'b0;
            mode         <= MODE_OFF;
            step         <= '0;
            colour       <= '0;
            colour_ticks <= '0;
            idle_ticks   <= '0;
            blink_ticks  <= '0;
            heartbeat    <= 1'b0;
            frame_step   <= '0;
            frame_colour <= '0;
            frame_mode   <= MODE_OFF;
            capture      <= 1'b0;
        end else begin
            // (a) the 25 ms tick
            if (tick_count == TICKWIDTH'(TICK_CYCLES - 1)) begin
                tick_count <= '0;
                tick       <= 1'b1;
            end else begin
                tick_count <= tick_count + 1'b1;
                tick       <= 1'b0;
            end
            
         if (capture) begin
      frame_mode   <= mode;
      frame_step   <= step;
      frame_colour <= colour;
      end
 
            capture <= tick;
            start <= capture;
 
            // (c) once per tick: move the animations, blink, check for timeout
            if (tick) begin
                step <= (step == STEPWIDTH'(NUM_LEDS - 1)) ? '0 : step + 1'b1;
 
                if (colour_ticks == COLOURWIDTH'(COLOUR_TICKS - 1)) begin
                    colour_ticks <= '0;
                    colour       <= colour + 1'b1;   // 3 + 1 wraps back to 0
                end else begin
                    colour_ticks <= colour_ticks + 1'b1;
                end
 
                if (blink_ticks == BLINKWIDTH'(BLINK_TICKS - 1)) begin
                    blink_ticks <= '0;
                    heartbeat   <= ~heartbeat;
                end else begin
                    blink_ticks <= blink_ticks + 1'b1;
                end
 
                if (mode != MODE_OFF) begin
                    if (idle_ticks == TIMEOUTWIDTH'(TIMEOUT_TICKS - 1)) begin
                        mode       <= MODE_OFF;               // nobody pressed anything
                        idle_ticks <= '0;
                    end else begin
                        idle_ticks <= idle_ticks + 1'b1;
                    end
                end
            end
 
            // (d) a button press picks the mode and restarts the animation and timeout.
            //     It comes last, so it wins over anything (c) did in the same cycle.
            if (|press) begin
                idle_ticks   <= '0;
                step         <= '0;
                colour       <= '0;
                colour_ticks <= '0;
                if      (press[0]) mode <= MODE_IMAGE;
                else if (press[1]) mode <= MODE_CHASE;
                else if (press[2]) mode <= MODE_CYCLE;
                else               mode <= MODE_OFF;
            end
        end
    end
 
    // 4. Pattern selection: the colour of LED led_idx on every strip at a given moment in time
    logic [INDEXWIDTH-1:0]       led_idx;
    logic [NUM_STRIPS-1:0][23:0]  pixel_rgb;
 
    always_comb begin
        for (int s = 0; s < NUM_STRIPS; s++) begin
            case (frame_mode)
                MODE_IMAGE: pixel_rgb[s] = image_px(s, int'(led_idx));
                MODE_CHASE:  pixel_rgb[s] = chase_px(int'(led_idx), int'(frame_step));
                MODE_CYCLE:  pixel_rgb[s] = cycle_px(colour);
                default:     pixel_rgb[s] = BLACK;   // off
            endcase
        end
    end
 
    // 5. The shared strip driver
    ws2812_tx #(
        .NUM_STRIPS (NUM_STRIPS),
        .NUM_LEDS   (NUM_LEDS)
    ) u_tx (
        .clk       (system_clk),
        .reset     (reset),
        .start     (start),
        .pixel_rgb (pixel_rgb),
        .led_idx   (led_idx),
        .busy      (),            // not needed: a frame (2.1 ms) ends long before the next tick
        .dout      (strip_dout)
    );
 
endmodule
