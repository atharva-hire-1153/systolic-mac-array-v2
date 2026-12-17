# Week 1: OpenLane dry run on v1

Setup: WSL2 Ubuntu, OpenLane 2 via Nix, Sky130, 20 ns clock (50 MHz), default settings.

## v1 top (systolic_array): FAILED at stage 5
- Yosys Verilog-2005 frontend rejects unpacked array ports (array4x4.v line 49: weight_col_in [0:N-1]).
- This OpenLane version has no SystemVerilog (slang) frontend option.
- Decision: v2 uses plain Verilog with flattened ports.

## v1 PE (pe): PASSED full 78-stage flow in about 73 s
- DRC, LVS, antenna clean. No setup/hold/slew/cap violations.
- 1579 cells (48 flops, 994 combinational), cell area 10206 um2, die ~160x170 um, utilization ~47%.
- Worst setup slack +2.22 ns (slow corner ss_100C_1v60), worst hold +0.107 ns.
- Unpipelined multiply-add: realistic clock around 50-70 MHz in Sky130.

## Rough scaling
- 8x8: ~0.65 mm2 of cells. 16x16: ~2.6 mm2 of cells (planning numbers, +-30%).

## Decisions for v2
- Plain Verilog, flattened ports, synchronous reset, split load/compute.
- Pick clock target and decide on multiplier pipelining in Week 2.
- Run OpenLane at every milestone, not only at the end.
