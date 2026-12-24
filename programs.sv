`timescale 1ns / 1ps

// Each function answers: "what colour is LED number `led` on strip `strip` right now?"
// Colours are RGB: R = [23:16], G = [15:8], B = [7:0].
 
package patterns_package;
 
    localparam int NUM_LEDS = 60;
 
    typedef logic [23:0] rgb_t;
 
    localparam rgb_t BLACK  = 24'h00_00_00; //colors
    localparam rgb_t RED    = 24'hFF_00_00; 
    localparam rgb_t GREEN  = 24'h00_FF_00;
    localparam rgb_t BLUE   = 24'h00_00_FF;
    localparam rgb_t YELLOW = 24'hFF_FF_00;
    localparam rgb_t WHITE  = 24'hFF_FF_FF;
 
    localparam logic [7:0] WHITE_LIMIT = 8'd200; //white color brightness can be adjusted to decrease the current draw

    function automatic logic [7:0] scale8(input logic [7:0] colorValue, input logic [7:0] brightness);
        return 8'((16'(colorValue) * (16'(brightness) + 16'd1)) >> 8);
    endfunction
 
    function automatic rgb_t dim(input rgb_t c, input logic [7:0] brightness);
        return {scale8(c[15:8], brightness), scale8(c[23:16], brightness), scale8(c[7:0], brightness)};
        //the controller in WS2812B LEDs expects green color first 
    endfunction

    //THE PROGRAMS BELOW ARE USED ONLY FOR THE TESTSTAND:
    
    // ---- Code 1: static image ----
    // All yellow, with 8 black pixels on strips 3-5 (leds3[1], leds3[8], leds4[2],
    // leds4[7], leds5[3..6]). Brightness 200.
    function automatic rgb_t image_px(input int strip, input int led);
        rgb_t c;
        c = YELLOW;
        if ((strip == 3 && (led == 1 || led == 8)) ||
            (strip == 4 && (led == 2 || led == 7)) ||
            (strip == 5 && led >= 3 && led <= 6))
            c = BLACK;
        return dim(c, 8'd200);
    endfunction
 
    // ---- Code 2: chase ----
    // Red/green/blue dots run in from both ends; `step` is the C++ loop variable i.
    // Assignments are in the same order as the C++, so where dots overlap the same
    // colour wins. Writes past the end (leds[60]) simply match no LED. Brightness 80.
    function automatic rgb_t chase_px(input int led, input int step);
        rgb_t c;
        c = BLACK;
        if (led == step)                           c = RED;
        if (step > 0 && led == step - 1)           c = GREEN;
        if (led == step + 1)                       c = BLUE;
        if (led == NUM_LEDS - step)                c = RED;
        if (step > 0 && led == NUM_LEDS - step + 1) c = GREEN;
        if (led == NUM_LEDS - step - 1)            c = BLUE;
        return dim(c, 8'd80);
    endfunction
 
    // ---- Code 3: colour cycle ----
    // Whole strip red, green, blue, white; the top level changes `colour` every 5 s.
    function automatic rgb_t cycle_px(input logic [1:0] colour);
        case (colour)
            2'd0:    return dim(RED,   8'd255);
            2'd1:    return dim(GREEN, 8'd255);
            2'd2:    return dim(BLUE,  8'd255);
            default: return dim(WHITE, WHITE_LIMIT);
        endcase
    endfunction
endpackage