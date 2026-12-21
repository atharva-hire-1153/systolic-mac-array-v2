# Week 4: regression, FPGA comparison, antenna recipe, first 8x8

Done:
- scripts/regress.py: one command runs the PE and array testbenches, a Yosys synthesis check and the NumPy vector check; with --mutants it breaks the design 7 ways and requires each to be caught (all caught).
- FPGA comparison (Artix-7, 4x4): v2 no hint 1191 LUTs / 583 FFs / 0 DSP; v2 with DSP hint 17 LUTs / 111 FFs / 16 DSP (v1 with hint: 93 / 371 / 16). See D18.
- 4x4 array in OpenLane: antenna fixed with heuristic diode insertion, threshold 150 um (+2.6 percent area). See D16.
- First 8x8 in OpenLane: 0.365 mm2, DRC and LVS clean, setup +2.20 ns at 15 ns, 23 minutes. See D19 and D20.

Open items (carried to Weeks 8 and 9): 8x8 antenna 2 to 4 nets, max-cap about 9, max-slew 6, max-fanout about 450 (advisory).

Next (Week 5): skew bank and self-feeding controller.
