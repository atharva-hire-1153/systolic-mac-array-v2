# Synthesis-only timing target for the FPGA comparison (Artix-7 xc7a200t)
create_clock -period 10.000 -name clk [get_ports clk]
