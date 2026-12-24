# nightlight-led-controller
SystemVerilog LED strip controller on Artix-7 FPGA

SystemVerilog controller for WS2812B LED strips on a Cmod A7 (Artix-7),
driving 10 strips of 60 LEDs in parallel on a teststand.

- `led_transmitter.sv`: WS2812B timing and state-machine logic for all strips at once
- `top_level_module.sv`: top-level control
- `programs.sv`: colours and teststand patterns
- `program_switch.sv`: button debouncing (teststand only)
- `testbench.sv`: self-checking testbench
- `Cmod-A7-Master.xdc`: pin constraints


