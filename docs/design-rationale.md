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
