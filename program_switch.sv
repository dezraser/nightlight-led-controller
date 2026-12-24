`timescale 1ns / 1ps

// 1. Two flip-flops synchronise the button to the clock (it can change at any time).
// 2. The input must stay at its new level for STABLE_CYCLES cycles before it is accepted;
//    the few milliseconds of contact bounce never last that long.
// 3. `pressed` pulses high for exactly one clock cycle when a press is accepted.
 
module button_debounce #(
    parameter int STABLE_CYCLES  = 120_000,  // 10 ms at 12 MHz
    parameter bit ACTIVE_HIGH = 1'b1      // 1 if the pin reads high while pressed
) (
    input  logic clk,
    input  logic reset,
    input  logic button_pin,
    output logic pressed
);
    localparam int COUNTERWIDTH = $clog2(STABLE_CYCLES + 1);
 
    logic            sync1, sync2;  // synchroniser
    logic            stable;        // debounced level, 1 = pressed
    logic [COUNTERWIDTH-1:0] count;
 
    always_ff @(posedge clk) begin
        sync1 <= ACTIVE_HIGH ? button_pin : ~button_pin;  // normalise: 1 = pressed
        sync2 <= sync1; //synchronizer logic avoids metastability (when a signal is accidentally sampled on the clock edge)
    end
 
    always_ff @(posedge clk) begin
        pressed <= 1'b0;
        if (reset) begin
            stable <= 1'b0;
            count    <= '0;
        end else if (sync2 == stable) begin
            count <= '0;                         // no change: keep waiting
        end else if (count == COUNTERWIDTH'(STABLE_CYCLES - 1)) begin
            stable  <= sync2;                  // new level held long enough
            count     <= '0;
            pressed <= sync2;                  // pulse on press, not on release
        end else begin
            count <= count + 1'b1;
        end
    end
endmodule
