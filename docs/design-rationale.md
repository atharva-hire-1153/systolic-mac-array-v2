# Design rationale log (v2)

Running record of every design decision: what, why, alternatives, evidence.
This file feeds the final design report.

## D1. Plain Verilog with flattened ports
- Why: v1's unpacked array ports (weight_col_in [0:N-1]) made OpenLane fail at stage 5, because the Yosys Verilog-2005 frontend cannot parse them.
- Alternative: SystemVerilog plus a slang frontend. Not available in this OpenLane version.
- Evidence: docs/week1-notes.md.

## D2. Right-sized accumulator: ACC_WIDTH = 2*DATA_WIDTH + clog2(N)
- Why: a signed 8x8 product needs 16 bits. Summing N products grows the result by log2(N) bits. Worst case for N=8 is 8 x 2^14 = 2^17, which needs 19 signed bits. v1 used 32 bits, so 13 flops per PE were wasted and the adder carry chain was longer than needed.
- Alternative: fixed 32-bit accumulator. Simpler, but costs area and delay in every PE.
- Evidence: to be measured in Week 2 (OpenLane runs at ACC_WIDTH=32 vs 19).

## D3. Synchronous active-low reset
- Why: the reset becomes ordinary D-input logic, so timing analysis treats it as a normal data path. No recovery/removal checks, no async-deassertion hazard, and plain flops instead of flops with a dedicated reset pin.
- Trade-off: one extra gate per flop, and the clock must be running during reset.
- Evidence: to be measured in Week 2.

## D4. Separate weight_en and compute_en
- Why: the PE holds its state whenever neither is asserted. In v1 the pipeline kept recomputing and overwrote correct results (fixed later with output-capture registers). An explicit enable stops that at the source, and it is the PE-level half of the split start_load / start_compute interface.
- Priority: reset > weight_en > compute_en > hold.

## D5. No multiplier pipelining for now
- Why: a pipeline stage in the multiplier adds a cycle to the psum path. Activations must then be delayed equally, which changes the skew and complicates the controller.
- Evidence: v1 PE worst setup slack was +2.22 ns at 20 ns (slow corner), so about 50-70 MHz is realistic unpipelined. Revisit as a stretch after the 8x8 flow closes.

## D6. Run OpenLane at every milestone
- Why: the PE flow takes about 73 s, so physical problems surface early instead of in Week 8.

## D7. Clock target: 20 ns (50 MHz), provisional
- To be confirmed by the clock sweep in Week 2.

## D8. Verification approach for the PE
- Why: random stimulus checked every cycle against an independent 64-bit reference model finds sign and width bugs that directed tests miss. A short hand-computed directed test guards against the model and the RTL sharing a misconception. Corner values (most negative, most positive, -1, 0) are oversampled because overflow and sign bugs live there.
- Four width combinations (8/19, 8/32, 4/12, 12/28) show the parameters work, not just the defaults.
- Evidence: three deliberately broken PEs (unsigned act_in, swapped enable priority, product truncated to 8 bits) are all caught.

## D3 evidence (added in Week 2)
- Vivado elaboration infers synchronous-reset registers (RTL_REG_SYNC with RST and CE pins) for all three register banks (psum_out, act_out, weight_reg).

## Week 2 evidence: v1 PE vs v2 PE (Sky130, 20 ns clock, OpenLane default settings)

| Run | Flops | Cells | Cell area (um2) | Worst setup slack (ns) | Worst hold slack (ns) |
|---|---|---|---|---|---|
| v1 PE (32-bit acc, async reset) | 48 | 1579 | 10206 | 2.22 | 0.107 |
| v2 PE, ACC_WIDTH=32 (sync reset + enables) | 48 | 1615 | 10202 | 3.23 | 0.116 |
| v2 PE, ACC_WIDTH=19 | 35 | 995 | 6630 | 6.20 | 0.117 |

- D2 (right-sized accumulator): going from 32 to 19 bits cut cell area by 35 percent and cell count by 38 percent, and gained about 3 ns of setup slack. This accounts for essentially all of the improvement over v1.
- D3/D4 (sync reset + enables): area-neutral at the same width (-0.04 percent), +36 cells, no timing penalty (+1.0 ns slack vs v1). The reset and enable logic costs nothing measurable.
- Power estimates (v1 1.90, v2-32 0.86, v2-19 0.52 mW) assume default vectorless activity and are not used for decisions.

## D2 addendum: why 32 -> 19 bits saved 35 percent, not about 5 percent
- Counting only the 13 removed flops and 13 removed adder bits predicts a saving of a few percent. The measured saving was 35 percent (about 275 um2 per accumulator bit).
- Evidence: the gate census shows XOR/XNOR gates falling from 92-99 to 45, with total logic roughly halving.
- Best explanation (consistent with the data, not confirmed in the synthesis tool internals): the multiplier adds about 9 rows (8 partial products plus psum_in), and each row is sign-extended to the full accumulator width. Widening by 13 bits adds 13 columns to about 9 rows, roughly 117 one-bit additions, not 13.

## D7 (resolved). Clock target: 15 ns (67 MHz), stretch 12 ns
- Sweep of the v2 PE (ACC_WIDTH=19), worst-corner setup slack: 20 ns +6.20, 15 ns +2.23, 12 ns +0.19, 10 ns -0.45 (fails).
- Area is flat down to 15 ns (6630 um2), +0.2 percent at 12 ns, +7 percent at 10 ns where the tool upsizes gates and still fails.
- Why 15 ns: over 2 ns of margin at no area cost. A full array has longer wires and a heavier clock load, so slack will shrink. 12 ns is a stretch goal once the array closes timing.
- Note: OpenLane reports "Flow complete" even when slack is negative, so always read the slack value.

## D2 addendum: why 32 -> 19 bits saved 35 percent, not about 5 percent
- Counting only the 13 removed flops and 13 removed adder bits predicts a saving of a few percent. The measured saving was 35 percent (about 275 um2 per accumulator bit).
- Evidence: the gate census shows XOR/XNOR gates falling from 92-99 to 45, with total logic roughly halving.
- Best explanation (consistent with the data, not confirmed in the synthesis tool internals): the multiplier adds about 9 rows (8 partial products plus psum_in), and each row is sign-extended to the full accumulator width. Widening by 13 bits adds 13 columns to about 9 rows, roughly 117 one-bit additions, not 13.

## D7 (resolved). Clock target: 15 ns (67 MHz), stretch 12 ns
- Sweep of the v2 PE (ACC_WIDTH=19), worst-corner setup slack: 20 ns +6.20, 15 ns +2.23, 12 ns +0.19, 10 ns -0.45 (fails).
- Area is flat down to 15 ns (6630 um2), +0.2 percent at 12 ns, +7 percent at 10 ns where the tool upsizes gates and still fails.
- Why 15 ns: over 2 ns of margin at no area cost. A full array has longer wires and a heavier clock load, so slack will shrink. 12 ns is a stretch goal once the array closes timing.
- Note: OpenLane reports "Flow complete" even when slack is negative, so always read the slack value.

## D9. Flat bit-vector ports with indexed slicing
- Why: v1's unpacked array ports could not be parsed by OpenLane's Yosys frontend. One wide bus per port, with element i at bits [i*W +: W], is plain Verilog-2001 and works everywhere.
- Evidence: pe_grid passes Yosys read and synthesis with no errors, and passes simulation for N = 2, 3, 4 and 8.

## D10. Datapath (pe_grid) separate from the controller
- Why: the grid only wires PEs together; timing and control live elsewhere. This lets the Week 5 controller (self-feeding, with a skew bank) replace the testbench-driven control without touching the datapath, and makes each piece testable on its own.
- ACC_WIDTH is derived from N inside the grid (2*DATA_WIDTH + clog2(N)), so the accumulator can never be too narrow for the array size (D2).

## D11. Two commands, weights persist (start_load, start_compute)
- Why: v1 reloaded weights on every pass. Splitting load from compute lets one load serve many compute passes, which is the point of a weight-stationary design.
- Commands are one-cycle pulses accepted only when idle. A command that arrives while busy is ignored, so a late or repeated pulse cannot corrupt a running operation.
- Known limit: one input vector per compute pass (2N cycles). Back-to-back streaming of vectors is not implemented.

## D12. Per-column capture registers at compute cycle N + c
- Why: after column c's answer appears at the bottom PE, the pipeline keeps running and overwrites it one cycle later (the v1 bug). Latching each column at exactly cycle N + c freezes it.
- Evidence: with the capture one cycle late, the test fails with hundreds of errors.

## D13. result_valid is held until the next command
- Why: the result stays readable at any time while idle. This simplifies verification and the later AXI-Lite wrapper (software can read whenever it likes). It drops when a new command starts.

## D14. Counter width follows N: clog2(2*N) bits
- Why: v1 counters were sized for N=4 only. The count range is 0 to 2N-1, so the width is computed from N and the design works for any N.

## D15. Array verification: NumPy golden vectors, two test sets per size
- Why: the golden model is one NumPy matrix product, independent of the Verilog, so it cannot share a misunderstanding of the timing. Set 0 is random weights and activations plus corner cases. Set 1 uses worst-case weights (all -128) and extreme activations to push the accumulator to its limit.
- N = 3, 4 and 8 are tested. N = 3 is not a power of two, so it exercises the counter and capture logic differently.
- Weights are loaded once and 200 passes run on them, which shows that weights persist (D11).
- Evidence for D2: the worst-case result is N * 2^14. For N=4 that is 65536, one more than a 17-bit signed number can hold (65535). For N=8 it is 131072, one more than an 18-bit signed number can hold (131071). For powers of two the formula 2*DATA_WIDTH + clog2(N) is exactly the minimum safe width.
- The testbench also checks busy and result_valid behaviour, that a stray start_load during a pass is ignored (D11), and that results stay put while idle (D13).
- Test-the-test: four deliberately broken versions (capture one cycle late, weights in the wrong order, command accepted while busy, result_valid not held) are all caught.

## Week 3 evidence: first OpenLane run of the 4x4 array (Sky130, 15 ns)
- D1/D9 (flat ports): the 4x4 array (three files, flat buses) completes all 78 flow stages. The v1 array stopped at stage 5.
- Result: 578 flops, 13197 cells, 85437 um2 cell area, die 449 x 460 um (44.6 percent filled), worst setup slack +2.17 ns, worst hold slack +0.111 ns. No setup, hold or slew violations. DRC (Magic and KLayout) 0 errors, LVS clean.
- Open items (flow settings, not RTL), to be fixed at the start of Week 4:
  1. Antenna check FAILS in the final report: 2 nets, 2 pins. An earlier antenna report (step 39) lists 9 nets and 14 pins, so the repair step fixed most but not all. Rule violated: required side-area ratio 400.
  2. One max-capacitance violation (headline count), net not yet identified.
  3. About 24 max-fanout violations per timing corner, mainly clock-tree buffers driving 13 to 18 sinks against a limit of 10.
- The array's critical path is the same multiply-add path as the single PE (PE alone at 15 ns: +2.23 ns), so the controller and wiring cost almost no speed.
- Area per PE inside the array is about 5340 um2, 19 percent below the standalone PE (6630 um2): a standalone PE needs a buffer on every pin, which array-internal wires do not.
- Updated size estimates (+-20 percent): 8x8 about 0.35 to 0.40 mm2 of cells, 16x16 about 1.5 mm2.

## D16. OpenLane clean-up recipe for the 4x4 array (antenna fix)
- Problem: the first 4x4 run failed antenna on 2 nets. The failing nets were the weight_en distribution tree (a gate computing state == LOAD, buffered across the die). The violated rule was the met1/met2 side-area ratio, 1 to 31 percent over the limit of 400.
- Recipe (15 ns clock): CTS_SINK_CLUSTERING_SIZE=10, GRT_ANTENNA_MARGIN=30, RUN_HEURISTIC_DIODE_INSERTION=true, HEURISTIC_ANTENNA_THRESHOLD=150 (um).
- What each does: smaller clock-tree clusters cut max-fanout violations from 24 to 13; heuristic diode insertion puts a protection diode at the sinks of long nets before routing; the threshold decides how long a net must be to get diodes (default 90 um).
- Threshold sweep (area, antenna nets, fanout violations): no diode step 85357 um2, 3, 13; 90 um 93422 um2, 0, 318; 150 um 87554 um2, 0, 88; 250 um 86113 um2, 1, 31; 350 um 85602 um2, 2, 17. Each extra cell has area 2.50 um2, the size of one diode cell.
- Chosen: 150 um. Antenna 0, area +2.6 percent over the no-diode run (the default threshold cost +9.4 percent). Setup slack about +2.2 ns, hold +0.11 ns, DRC and LVS clean.
- Known and deferred to Week 9 (8x8): (a) max-fanout violations are advisory (a design guideline in the constraints, not a foundry rule; slew has 0 violations); (b) one max-capacitance violation on the clock root buffer, 0.207 pF against a 0.200 pF limit (3.5 percent over). The 8x8 builds a different clock tree, so it is fixed there.
- Note for the 8x8: the die is about twice as wide, so more nets exceed 150 um. Re-check the threshold there.

## D17. One-command regression with built-in mutation testing
- Why: running every test by clicking through Vivado is slow and easy to skip. scripts/regress.py runs the PE testbench, the array testbench on the NumPy vectors, and a Yosys read-and-synthesize check (the step v1's array failed) in about 16 seconds, and returns a non-zero exit code on any failure.
- With --mutants it breaks the design on purpose in 7 ways (unsigned activation, truncated product, wrong enable priority, late capture, command accepted while busy, result_valid not held, weights fed in the wrong order) and requires that a testbench fails each time. A test suite that cannot fail proves nothing; this proves it can.
- Icarus Verilog is used for the script and gives identical error counts to Vivado on every test. Vivado remains the tool for waveforms.

## D18. FPGA comparison (Artix-7 xc7a200t, 4x4 array, 100 MHz target)
- Table (LUTs / flip-flops / DSPs / setup slack): v1 + DSP hint 93 / 371 / 16 / +5.526 ns (synthesis only); v1 no hint 1222 / n.r. / 0 / n.r.; v2 no hint 1191 / 583 / 0 / +4.505 ns synthesis-only, +3.437 ns after place and route; v2 + hint 17 / 111 / 16 / +7.991 ns synthesis-only.
- v2 has no vendor attribute in the repo RTL (portability). The FPGA hint is a one-line variant: add (* use_dsp = "yes" *) in front of the product wire declaration. Yosys and Icarus ignore it.
- With the hint, Vivado absorbs the weight, activation and partial-sum registers into the DSP48E1 blocks and chains the partial sums through the PCIN cascade (weights through BCIN): the 4x4 datapath becomes 16 cascaded DSPs. Likely reason v1 did not get this: v1 used an asynchronous reset, and the DSP registers support only synchronous reset (inferred, not tested).
- The DSP block's minimum clock period is 2.863 ns (about 349 MHz), so that is the synthesis-only ceiling.
- Without the hint, right-sizing the accumulator saves only 2.5 percent of LUTs on the FPGA (1191 vs 1222), because FPGA adders use dedicated carry chains. The large saving (35 percent area) is an ASIC effect (D2).
- These are Vivado results at 100 MHz without I/O constraints; internal register-to-register paths only.

## D19. First 8x8 run through OpenLane (Sky130, 15 ns, 4x4 clean-up recipe unchanged)
- Flow completes. DRC clean, LVS clean, setup +2.20 ns, hold +0.104 ns.
- 59621 cells, 364976 um2 (0.365 mm2), 2295 flops, die 915 x 926 um. Four times the PEs cost 4.17 times the area; the critical path (PE multiply-add) is unchanged from the 4x4 (+2.20 vs +2.18 ns).
- Open items, same three kinds as the 4x4 but larger: antenna 2 nets / 2 pins (4x4: 0), max-capacitance 10 (4x4: 1), max-fanout 440 (4x4: 88). The 4x4 recipe (cluster size 10, antenna margin 30, heuristic diodes at 150 um) is a starting point, not final: the die is about twice as wide.
- Predictions made before the run (area, flops, die size, timing) all held.
- Decision: the 8x8 is cleaned up in time-boxed rounds now (one diagnostic round and one fix run), and fully closed after the RTL is final (skew bank, new controller and AXI-Lite wrapper in Weeks 5 to 7 change the layout).

## D20. 8x8 clean-up attempt: flow settings alone did not converge
- Run array8_fix1 changed four things at once: CTS_MAX_CAP 0.18 pF (clock tree target below the 0.2 pF limit), GRT_ANTENNA_MARGIN 30 to 50, GRT_ANTENNA_ITERS 3 to 6, and the post-placement and post-routing repair capacitance margins to 25 percent.
- Result against the first 8x8 run: antenna 2 to 4 nets, max-cap 10 to 9, max-slew 6 (not recorded before), max-fanout 440 to 461, area 364976 to 365207 um2 (+0.06 percent), setup +2.20 to +2.21 ns, hold +0.104 ns unchanged. DRC and LVS clean in both.
- Reading: the area barely moved, so these knobs have little effect on the structure; the last few antenna nets are near the limit and vary from run to run. My predictions (antenna 0, fewer capacitance violations, +1 to 3 percent area) were wrong.
- Decision: stop tuning flow settings now. The RTL still changes (Weeks 5 to 7), so closure is done on the final design in Weeks 8 to 9. Levers to try then, in order: re-sweep the diode threshold (worked on the 4x4), per-row local copies of weight_en and compute_en in RTL, lower floorplan density.
- Label: not fixed, deferred with a plan. About 2 to 4 antenna nets of roughly 60000 cells, 9 capacitance and 6 slew violations remain at 8x8.

## D21. Engine A: the skew is implicit for a held vector (and a correction)
- Engine A feeds the weight rows bottom-first by selecting with the core's cycle counter, and passes the held activation vector straight into the array. No skew logic exists.
- Why it works: each PE passes its activation on through one register, and the partial sum has no feedback (psum_out = psum_in + product). Row r therefore only needs act_vector[r] valid at compute cycle r; a vector held steady for the whole pass satisfies that for every row.
- Correction: an earlier statement in this log's source discussion said activations must be zero outside their slot. That is too strict for single-vector passes. It was found when a break-it-on-purpose check (remove the gating) was missed by the tests: it was an equivalent change, not a test gap.
- Streaming (overlapping vectors) does need real skew registers, because several vectors are in flight at once. That is the reason for engine B.

## D22. LATE report: definition and engine A baseline
- LATE = Latency, Area, Throughput, Energy. Latency and throughput are measured in cycles by the testbench and converted to time with the achieved clock; area from OpenLane cell area; energy as a relative estimate (same assumptions for every variant).
- Engine A baseline (measured): latency 2N+1 cycles (7, 9, 17 for N = 3, 4, 8); throughput one vector per 2N+1 cycles. For N=8 at 15 ns: 255 ns latency and about 0.25 GMAC/s.
- Core throughput and system throughput (through the bus wrapper) will be reported separately.

## D24. Scope decision: engine B deferred, finish engine A with AXI-Lite and a clean layout
- Reason: limited time (end of vacation, busy semester). A complete verified system with a real layout is worth more than a larger unfinished one, and behind AXI-Lite the streaming benefit would mostly not reach the system level.
- Recorded as a limitation and future work: docs/future-work-streaming.md (design sketch, cost and speed-up estimates, test plan).
- Definition of done: Level 1 = wrapper verified and the full design through OpenLane at 8x8 with DRC and LVS clean and timing met at 15 ns; Level 2 = antenna, capacitance and slew clean or each remaining item documented; Level 3 (if time) = tiling reference, Conv2d demo, FPGA fmax study.
- Terminology: the OpenLane result is a hardened macro (a finished block layout with pins), not a full chip with a pad ring.

## D25. AXI-Lite wrapper (engine A) and what its tests found
- Built as spec'd: register file holds weights and the activation vector; CONTROL bits make one-cycle start pulses; STATUS = BUSY and RESULT_VALID; results sign-extended to 32 bits; WEIGHT/ACT/CONTROL writes ignored while BUSY; byte strobes honoured; weight/act registers have no reset (saves area, undefined until written).
- Correction to the spec: N must be a multiple of 4 (not just even), because the activation vector (N*8 bits) must fill whole 32-bit words.
- Test gap found and closed: the first bus-master model did one transaction at a time, so two break-it checks (BUSY not covering the start-pulse cycle; RESULT_VALID not masked by BUSY) were missed. AXI read and write channels are independent, so a master can read STATUS in the cycle the write response appears. A second bus-master task now does exactly that, and both checks are caught.
- Verified: N = 4 and 8, 60 vectors per set from the NumPy files, delayed BREADY/RREADY, byte strobes, register map, ignored writes during BUSY (N = 8). Regression now has 16 break-it checks, all caught.
- System throughput measured through the bus with the test master (about 4 to 5 cycles per transaction, tight polling): N = 4 about 41 cycles per vector (core: 9); N = 8 about 72 cycles per vector (core: 17), i.e. about 4.2 to 4.6 times slower than the core. Report core and system throughput separately.
