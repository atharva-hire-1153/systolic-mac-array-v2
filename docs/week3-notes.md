# Week 3: v2 array

Built: pe_grid (NxN datapath, flat ports), systolic_array (controller with start_load and start_compute, per-column capture registers), NumPy golden-vector testbench for N = 3, 4 and 8, timing document (docs/array-timing.md).

Verified: 400 of 400 result checks per size in Vivado and Icarus, including worst-case weights. Four deliberately broken versions are all caught.

OpenLane, 4x4 array at 15 ns (Sky130): all 78 stages complete.
- 578 flops, 13197 cells, 85437 um2, die 449 x 460 um, 44.6 percent filled
- worst setup slack +2.17 ns, worst hold slack +0.111 ns; no setup, hold or slew violations
- DRC 0 errors, LVS clean
- Open items (flow settings, not RTL): antenna fails on 2 nets; 1 max-capacitance violation; about 24 max-fanout violations per corner (clock-tree buffers). To be fixed first thing in Week 4.
- about 5340 um2 per PE inside the array, versus 6630 um2 for the PE on its own

Decisions and reasons: docs/design-rationale.md (D1 to D15 plus evidence sections).

Next (Week 4): close the open items above, regression script, v1 vs v2 Vivado comparison, first look at the 8x8.
