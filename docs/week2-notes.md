# Week 2: v2 PE

Built: parameterized PE (sync reset, weight_en and compute_en, right-sized accumulator), self-checking testbench (directed + 4 random width configs, all pass), mutation check (broken PEs are caught).

Results (Sky130, OpenLane defaults): v1 PE 10206 um2 -> v2 PE 6630 um2 (-35 percent), 48 -> 35 flops, setup slack +2.22 -> +6.20 ns at 20 ns.
Sweep: passes at 20, 15, 12 ns; fails at 10 ns. Chosen target: 15 ns.

Decisions and reasons: see docs/design-rationale.md (D1 to D8).

Next (Week 3): v2 NxN array core with flattened ports and split load/compute.
