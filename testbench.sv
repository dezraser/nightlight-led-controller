`timescale 1ns / 1ps
 
// tb_top_level.sv
// Self-checking testbench for top_level_module.
//
// How it checks: for every frame it builds the colours each LED should receive from an
// independent model of the team's ESP32 C++ (used only in the teststand), turns them into the ideal WS2812B waveform, and compares every
// strip pin against that waveform on EVERY clock cycle. One cycle wrong on one pin
// (wrong bit, pulse a cycle too long or short, glitch, extra pulse, strips out of step)
// fails the LED it belongs to.
//
// Every frame is checked, including frames during which a button is pressed: the design
// captures its state at the start of each frame, so a press must only take effect from the
// next frame. Tests 7 to 9 aim a mode change, a restart and a reset at the middle of a frame.
//
// What it prints: a banner per test, then for every frame one line per LED with
// PASS or FAIL for all 10 strips. A FAIL gets a detail line underneath.
// Ends with an overall PASS or FAIL.

module tb_top_level;
    import patterns_package::*;
 
    // Settings
    localparam int NUM_STRIPS  = 10;      //adjustable
    localparam int CYCLE_BIT   = 15;     // must match ws2812_tx
    localparam int CYCLE_T0H   = 5;
    localparam int CYCLE_T1H   = 10;
    localparam int CYCLE_LATCH = 3600;
    localparam int FRAME_BITS  = 24 * NUM_LEDS;          // 1,440 bits per strip
    localparam int DATA_CYCLES = FRAME_BITS * CYCLE_BIT; // 21,600 cycles of data
 
    // Shrunk timing so the whole run is about a million clock cycles.
    // The WS2812 waveform is counted in clock cycles, so it is NOT shrunk.
    localparam int SIM_CLOCK_HZ  = 120_000;  // tick = 120,000 / 4 = 30,000 cycles (a frame is 25,200)
    localparam int SIM_TICK_HZ   = 4;
    localparam int SIM_COLOUR_S  = 1;        // colour cycle changes every 4 ticks
    localparam int SIM_TIMEOUT_S = 3;        // switch off after 12 ticks with no press
    localparam int SIM_DEBOUNCE  = 50;       // clock cycles
 
    // 1 = LED lines for every frame (about 2,000 lines)
    // 0 = LED lines only for the first frame of each program and for any frame with a FAIL
    localparam bit PRINT_EVERY_FRAME = 1;
 
    // Mode numbers, in the order of mode_t in top_level_module
    localparam int M_OFF = 0, M_IMAGE = 1, M_CHASE = 2, M_CYCLE = 3;
 
    // Clock and the dut
    logic                  clk = 1'b0;
    logic                  reset_button = 1'b1;
    logic [3:0]            button = '0;
    logic [NUM_STRIPS-1:0] strip_dout;
    logic                  heartbeat;
 
    always #41.667 clk = ~clk;   // 12 MHz
 
    top_level_module #(
        .NUM_STRIPS      (NUM_STRIPS),
        .CLOCK_HZ        (SIM_CLOCK_HZ),
        .TICK_HZ         (SIM_TICK_HZ),
        .COLOUR_SECONDS  (SIM_COLOUR_S),
        .TIMEOUT_SECONDS (SIM_TIMEOUT_S),
        .DEBOUNCE_CYCLES (SIM_DEBOUNCE)
    ) dut (
        .system_clk   (clk),
        .reset_button (reset_button),
        .button       (button),
        .strip_dout   (strip_dout),
        .heartbeat    (heartbeat)
    );
 
    // Reference model of the team's ESP32 code (colours written as R, G, B)
    localparam logic [23:0] C_RED    = 24'hFF_00_00;
    localparam logic [23:0] C_GREEN  = 24'h00_FF_00; 
    localparam logic [23:0] C_BLUE   = 24'h00_00_FF;
    localparam logic [23:0] C_YELLOW = 24'hFF_FF_00;
    localparam logic [23:0] C_WHITE  = 24'hFF_FF_FF;
    localparam logic [7:0]  WHITE_CAP = 8'd255;       // our deliberate change: white limited to ~2 A
 
    function automatic logic [7:0] ref_scale(input logic [7:0] v, input logic [7:0] bri);
        return 8'((16'(v) * (16'(bri) + 16'd1)) >> 8);   // FsetBrightness maths
    endfunction
 
    // R,G,B at a brightness -> the G,R,B order the strip receives
    function automatic logic [23:0] to_grb(input logic [23:0] rgb, input logic [7:0] bri);
        return {ref_scale(rgb[15:8], bri), ref_scale(rgb[23:16], bri), ref_scale(rgb[7:0], bri)};
    endfunction
 
    logic [23:0] expected [NUM_STRIPS][NUM_LEDS];   //what each LED should receive this frame
 
    function automatic void build_expected(input int mode, input int step, input int colour);
        logic [23:0] leds [NUM_LEDS + 1];   // one spare slot catches leds[60]
        logic [7:0]  bri;
        int i;
        for (int s = 0; s < NUM_STRIPS; s++) begin
            for (int k = 0; k <= NUM_LEDS; k++) leds[k] = '0;   // FastLED.clear()
            bri = 8'd255;
            case (mode)
                M_IMAGE: begin          // code 1
                    for (int k = 0; k < NUM_LEDS; k++) leds[k] = C_YELLOW;
                    if (s == 3) begin leds[1] = '0; leds[8] = '0; end
                    if (s == 4) begin leds[2] = '0; leds[7] = '0; end
                    if (s == 5) for (int k = 3; k <= 6; k++) leds[k] = '0;
                    bri = 8'd200;
                end
                M_CHASE: begin          // code 2
                    i = step;
                    leds[i] = C_RED;
                    if (i > 0) leds[i - 1] = C_GREEN;
                    if (i < NUM_LEDS) leds[i + 1] = C_BLUE;
                    leds[NUM_LEDS - i] = C_RED;
                    if (i > 0) leds[NUM_LEDS - i + 1] = C_GREEN;
                    if (i < NUM_LEDS) leds[NUM_LEDS - i - 1] = C_BLUE;
                    bri = 8'd80;
                end
                M_CYCLE: begin          // code 3
                    case (colour)
                        0: for (int k = 0; k < NUM_LEDS; k++) leds[k] = C_RED;
                        1: for (int k = 0; k < NUM_LEDS; k++) leds[k] = C_GREEN;
                        2: for (int k = 0; k < NUM_LEDS; k++) leds[k] = C_BLUE;
                        default: begin
                            for (int k = 0; k < NUM_LEDS; k++) leds[k] = C_WHITE;
                            bri = WHITE_CAP;
                        end
                    endcase
                end
                default: ;              // off: all black
            endcase
            for (int k = 0; k < NUM_LEDS; k++) expected[s][k] = to_grb(leds[k], bri);
        end
    endfunction
 
    function automatic string mode_name(input int m);
        case (m)
            M_OFF:   return "OFF";
            M_IMAGE: return "STATIC IMAGE";
            M_CHASE: return "CHASE";
            M_CYCLE: return "COLOUR CYCLE";
            default: return "UNKNOWN";
        endcase
    endfunction
 
    // Statisctical counters
    int errors      = 0;   // everything that went wrong, of any kind
    int led_pass    = 0;   // LED results (one per strip per LED per frame)
    int led_fail    = 0;
    int frames_done = 0;
    int frame_no    = 0;
 
    // per frame
    bit          in_frame = 0, was_busy = 0, press_in_frame = 0;
    bit          press_since_start = 0;   // a press since the last frame started
    bit          press_before_frame = 0;  // a press between the previous frame's start and this one's
    bit          reset_recent = 0;        // reset was active this cycle or the one before
    bit          ref_found;          // first rising edge of the frame seen
    int          ref_wait;           // cycles waited for it
    int          cyc;                // cycles since that edge
    int          latch_len;
    bit          tail_bad;           // a line went high after the data
    int          frame_mode, frame_step, frame_colour;
    int          prev_printed_mode = -1;
 
    bit          led_bad   [NUM_STRIPS][NUM_LEDS];
    int          first_bad [NUM_STRIPS][NUM_LEDS];   // first wrong cycle, counted from the LED's start
    logic [23:0] got       [NUM_STRIPS][NUM_LEDS];   // what was decoded, for FAIL details
    logic [23:0] shift_in  [NUM_STRIPS];
    int          high_len  [NUM_STRIPS];
    int          nbits     [NUM_STRIPS];
 
    // across the run
    int   last_chase_frame = -10, last_chase_step = -1;
    bit   [3:0] colours_seen = '0;
    int   press_count [4] = '{0, 0, 0, 0};   // presses the design detected
    int   presses_sent [4] = '{0, 0, 0, 0};  // presses the testbench made
    int   mid_frame_presses = 0;             // frames during which a press was accepted
    int   aborted_frames = 0;                // frames cut short by reset
    int   first_step_after_press = -1;       // step of the first frame after a press
    int   heartbeat_toggles = 0;
    logic prev_heartbeat = 1'b0;
 
    function automatic void report(input string msg);
        errors++;
        $display("    !! FAIL: %s", msg);
    endfunction
 
    // End of frame: print one line per LED, PASS or FAIL for every strip
    function automatic void end_of_frame();
        string line;
        int    bad_here = 0;
        bit    print_leds;
 
        frame_no++;
 
        // whole-frame checks
        for (int s = 0; s < NUM_STRIPS; s++)
            if (nbits[s] != FRAME_BITS)
                report($sformatf("frame %0d strip %0d sent %0d bits, expected %0d", frame_no, s, nbits[s], FRAME_BITS));
        if (latch_len != CYCLE_LATCH)
            report($sformatf("frame %0d latch lasted %0d cycles, expected %0d", frame_no, latch_len, CYCLE_LATCH));
        if (tail_bad)
            report($sformatf("frame %0d: a strip line went high after the last bit (during the latch)", frame_no));
        if (press_before_frame) first_step_after_press = frame_step;
        if (frame_mode == M_CHASE) begin
            if (frame_no == last_chase_frame + 1 && !press_before_frame &&
                frame_step != (last_chase_step + 1) % NUM_LEDS)
                report($sformatf("chase jumped from step %0d to %0d", last_chase_step, frame_step));
            last_chase_frame = frame_no;
            last_chase_step  = frame_step;
        end
        if (frame_mode == M_CYCLE) colours_seen[frame_colour] = 1'b1;
 
        for (int s = 0; s < NUM_STRIPS; s++)
            for (int k = 0; k < NUM_LEDS; k++)
                if (led_bad[s][k]) bad_here++;
 
        print_leds = PRINT_EVERY_FRAME || (frame_mode != prev_printed_mode) || (bad_here != 0);
        prev_printed_mode = frame_mode;
 
        $display("  frame %0d | %s, step %0d, colour %0d | %0d of %0d LED results PASS",
                 frame_no, mode_name(frame_mode), frame_step, frame_colour,
                 NUM_STRIPS * NUM_LEDS - bad_here, NUM_STRIPS * NUM_LEDS);
        if (press_in_frame) begin
            mid_frame_presses++;
            $display("           (a button press was accepted while this frame was being sent; it must not change this frame)");
        end
 
        if (print_leds) begin
            line = "           |";
            for (int s = 0; s < NUM_STRIPS; s++) line = {line, $sformatf("  S%0d ", s)};
            $display("%s", line);
            for (int k = 0; k < NUM_LEDS; k++) begin
                line = $sformatf("    LED %2d |", k);
                for (int s = 0; s < NUM_STRIPS; s++)
                    line = {line, led_bad[s][k] ? " FAIL" : " PASS"};
                $display("%s", line);
                for (int s = 0; s < NUM_STRIPS; s++)
                    if (led_bad[s][k])
                        $display("           |   S%0d: got GRB %06h, expected %06h; first wrong cycle: bit %0d of this LED, cycle %0d of 15",
                                 s, got[s][k], expected[s][k],
                                 first_bad[s][k] / CYCLE_BIT, first_bad[s][k] % CYCLE_BIT + 1);
            end
        end
 
        led_fail += bad_here;
        led_pass += NUM_STRIPS * NUM_LEDS - bad_here;
        if (bad_here != 0) errors += bad_here;
        frames_done++;
    endfunction
 
    // Every clock cycle: compare every pin with the ideal waveform
    always @(posedge clk) begin
        int n, phase, led, bitpos;
        bit want;
 
        // ---- a frame starts in this cycle: work out what it must contain ----
        // ---- reset cuts a frame short: that frame is expected to be incomplete ----
        if (dut.reset && in_frame) begin
            $display("  frame %0d cut short by reset (expected: the driver stops at once)", frame_no + 1);
            frame_no++;
            aborted_frames++;
            in_frame = 0;
        end
 
        if (dut.start) begin
            // the frame is built from the state captured one cycle earlier
            frame_mode   = int'(dut.frame_mode);
            frame_step   = int'(dut.frame_step);
            frame_colour = int'(dut.frame_colour);
            press_before_frame = press_since_start;
            press_since_start  = 0;
            build_expected(frame_mode, frame_step, frame_colour);
            in_frame       = 1;
            press_in_frame = 0;
            ref_found      = 0;
            ref_wait       = 0;
            cyc            = 0;
            latch_len      = 0;
            tail_bad       = 0;
            for (int s = 0; s < NUM_STRIPS; s++) begin
                nbits[s] = 0;
                high_len[s] = 0;
                for (int k = 0; k < NUM_LEDS; k++) begin
                    led_bad[s][k]   = 0;
                    first_bad[s][k] = 0;
                    got[s][k]       = 'x;
                end
            end
        end else if (!in_frame && !reset_recent && strip_dout != '0) begin
            report("a strip line went high between frames");
        end
 
        if (in_frame) begin
            // Every bit starts with a rising edge on every strip, so the first cycle any
            // line is high is cycle 0 of bit 0. All strips are timed from that one cycle,
            // so a strip that is even one cycle out of step with the others fails.
            if (!ref_found) begin
                if (strip_dout != '0) ref_found = 1;
                else if (++ref_wait > 100) begin
                    report($sformatf("frame %0d: no data appeared within 100 cycles of start", frame_no + 1));
                    in_frame = 0;
                end
            end
 
            if (ref_found) begin
                if (cyc < DATA_CYCLES) begin
                    n      = cyc / CYCLE_BIT;          // which bit of the frame 
                    phase  = cyc % CYCLE_BIT;          // which cycle of that bit 
                    led    = n / 24;                   // which LED
                    bitpos = 23 - (n % 24);            // which bit of that LED's colour
                    for (int s = 0; s < NUM_STRIPS; s++) begin
                        want = (phase < (expected[s][led][bitpos] ? CYCLE_T1H : CYCLE_T0H));
                        if (strip_dout[s] !== want && !led_bad[s][led]) begin
                            led_bad[s][led]   = 1;
                            first_bad[s][led] = cyc - led * 24 * CYCLE_BIT;
                        end
                    end
                end else if (strip_dout != '0) begin
                    tail_bad = 1;
                end
                cyc++;
            end
 
            // decode what was actually sent (only used to when there is a FAIL)
            for (int s = 0; s < NUM_STRIPS; s++) begin
                if (strip_dout[s]) begin
                    high_len[s]++;
                end else if (high_len[s] != 0) begin
                    shift_in[s] = {shift_in[s][22:0], (high_len[s] > (CYCLE_T0H + CYCLE_T1H) / 2)};
                    nbits[s]++;
                    if (nbits[s] % 24 == 0 && nbits[s] / 24 <= NUM_LEDS)
                        got[s][nbits[s] / 24 - 1] = shift_in[s];
                    high_len[s] = 0;
                end
            end
 
            if (int'(dut.u_tx.state) == 2) latch_len++;   // 2 = LATCH
        end
 
        // ---- buttons and heartbeat ----
        for (int b = 0; b < 4; b++)
            if (dut.press[b]) begin
                press_count[b]++;
                press_since_start = 1;
                if (in_frame) press_in_frame = 1;
            end
        if (heartbeat != prev_heartbeat) heartbeat_toggles++;
        prev_heartbeat = heartbeat;
 
        // ---- the frame has finished ----
        if (in_frame && was_busy && !dut.u_tx.busy) begin
            in_frame = 0;
            end_of_frame();
        end
        was_busy = dut.u_tx.busy;
        reset_recent = dut.reset;
    end
 
    // Test sequence
    task automatic banner(input string title);
        $display("");
        $display("==========================================================================");
        $display(" %s", title);
        $display("==========================================================================");
    endtask
 
    // A press with contact bounce on both press and release.
    task automatic press_button(input int b);
        presses_sent[b]++;
        repeat (3) begin
            button[b] = 1'b1; repeat (7) @(posedge clk);
            button[b] = 1'b0; repeat (5) @(posedge clk);
        end
        button[b] = 1'b1; repeat (SIM_DEBOUNCE + 40) @(posedge clk);   // held
        repeat (3) begin
            button[b] = 1'b0; repeat (5) @(posedge clk);
            button[b] = 1'b1; repeat (5) @(posedge clk);
        end
        button[b] = 1'b0; repeat (SIM_DEBOUNCE + 40) @(posedge clk);   // released
    endtask
 
    // Press so that the debounced press lands in the middle of a frame (around LED 14):
    // wait for a frame to start, then 5,000 cycles into its 21,600 cycles of data.
    task automatic press_mid_frame(input int b);
        @(posedge clk iff dut.start);
        repeat (5000) @(posedge clk);
        press_button(b);
    endtask
 
    task automatic wait_frames(input int n);
        repeat (n) @(negedge dut.u_tx.busy);
        repeat (2) @(posedge clk);
    endtask
 
    task automatic expect_mode(input int m, input string when);
        if (int'(dut.mode) != m)
            report($sformatf("%s: program is %s, expected %s", when, mode_name(int'(dut.mode)), mode_name(m)));
        else
            $display("  OK: %s, program is %s", when, mode_name(m));
    endtask
 
    initial begin
        $display("tb_top_level: %0d strips x %0d LEDs, every pin compared on every clock cycle", NUM_STRIPS, NUM_LEDS);
        repeat (20) @(posedge clk);
        reset_button = 1'b0;
 
        banner("TEST 1 of 9: OFF after reset (all LEDs black)");
        wait_frames(2);
        expect_mode(M_OFF, "after reset");
 
        banner("TEST 2 of 9: STATIC IMAGE (press DIGITAL9)");
        press_button(0);
        wait_frames(3);
        expect_mode(M_IMAGE, "after DIGITAL9");
 
        banner("TEST 3 of 9: CHASE (press DIGITAL10), must move one LED per frame");
        press_button(1);
        wait_frames(4);
        expect_mode(M_CHASE, "after DIGITAL10");
 
        banner("TEST 4 of 9: COLOUR CYCLE (press DIGITAL11), must change red to green");
        press_button(2);
        wait_frames(7);
        expect_mode(M_CYCLE, "after DIGITAL11");
        if (!(colours_seen[0] && colours_seen[1]))
            report("colour cycle did not move from red to green");
 
        banner("TEST 5 of 9: OFF (press DIGITAL12)");
        press_button(3);
        wait_frames(2);
        expect_mode(M_OFF, "after DIGITAL12");
 
        banner("TEST 6 of 9: TIMEOUT (STATIC IMAGE, then no presses)");
        press_button(0);
        wait_frames(SIM_TIMEOUT_S * SIM_TICK_HZ - 3);
        expect_mode(M_IMAGE, "just before the timeout");
        wait_frames(6);
        expect_mode(M_OFF, "after the timeout");
 
        banner("TEST 7 of 9: CHANGE PROGRAM MID-FRAME (STATIC IMAGE, then DIGITAL10 during a frame)");
        press_button(0);
        wait_frames(2);
        begin
            int count_before;
            count_before = mid_frame_presses;
            press_mid_frame(1);
            wait_frames(3);
            if (mid_frame_presses == count_before)
                report("test 7: the press did not land inside a frame, so the test proved nothing");
            else
                $display("  OK: the press landed mid-frame; that frame stayed pure STATIC IMAGE (all its LEDs passed above)");
        end
        expect_mode(M_CHASE, "after the mid-frame DIGITAL10");
 
        banner("TEST 8 of 9: RESTART THE SAME PROGRAM MID-FRAME (DIGITAL10 again during a CHASE frame)");
        wait_frames(3);
        begin
            int count_before;
            count_before = mid_frame_presses;
            press_mid_frame(1);
            wait_frames(3);
            if (mid_frame_presses == count_before)
                report("test 8: the press did not land inside a frame, so the test proved nothing");
            if (first_step_after_press != 1)
                report($sformatf("test 8: the first frame after the restart was at step %0d, expected 1", first_step_after_press));
            else
                $display("  OK: the chase restarted from the ends (first frame after the press at step 1)");
        end
        expect_mode(M_CHASE, "after the restart");
 
        banner("TEST 9 of 9: RESET MID-FRAME (Cmod BTN0 during a CHASE frame)");
        begin
            int count_before;
            count_before = aborted_frames;
            @(posedge clk iff dut.start);
            repeat (5000) @(posedge clk);
            reset_button = 1'b1;
            repeat (20) @(posedge clk);
            reset_button = 1'b0;
            wait_frames(2);
            if (aborted_frames == count_before)
                report("test 9: the reset did not land inside a frame, so the test proved nothing");
            else
                $display("  OK: the frame was cut short, and the frames after it are clean (checked above)");
        end
        expect_mode(M_OFF, "after the reset");
 
        banner("BUTTONS AND HEARTBEAT");
        for (int b = 0; b < 4; b++) begin
            if (press_count[b] != presses_sent[b])
                report($sformatf("button %0d: %0d presses detected, %0d made (each bouncy press must count once)",
                                 b, press_count[b], presses_sent[b]));
            else
                $display("  OK: button %0d counted all %0d bouncy presses exactly once each", b, presses_sent[b]);
        end
        if (heartbeat_toggles == 0) report("heartbeat never toggled");
        else $display("  OK: heartbeat toggled %0d times", heartbeat_toggles);
 
        banner("RESULT");
        $display("  %0d frames checked (%0d with a press during them), %0d cut short by reset",
                 frames_done, mid_frame_presses, aborted_frames);
        $display("  %0d LED results PASS, %0d FAIL, %0d errors in total", led_pass, led_fail, errors);
        if (errors == 0) $display("  >>> PASS <<<");
        else             $display("  >>> FAIL <<<");
        $finish;
    end
 
    // Safety net: stop if something hangs
    initial begin
        #200_000_000;
        $display("  >>> FAIL: simulation timed out <<<");
        $finish;
    end
 
endmodule