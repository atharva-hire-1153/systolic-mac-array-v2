# Engine interface (Week 5, engine A): flat matrix in, flat results out

Module: systolic_engine (wraps systolic_array). Plain Verilog-2001, flat buses. One input vector per pass.

## Ports
- clk, rst_n: clock and synchronous active-low reset
- start_load: one-cycle pulse, accepted only when busy = 0
- weight_matrix: N*N*DATA_WIDTH bits, row-major. Element (r,c) is at bits [(r*N + c)*DATA_WIDTH +: DATA_WIDTH]
- start_compute: one-cycle pulse, accepted only when busy = 0
- act_vector: N*DATA_WIDTH bits. Element r is at bits [r*DATA_WIDTH +: DATA_WIDTH]
- result: N*ACC_WIDTH bits. Element c is at bits [c*ACC_WIDTH +: ACC_WIDTH], two's complement
- result_valid: high when result holds a finished pass; stays high until the next command
- busy: high while loading or computing (it rises in the cycle after the pulse)

## The one rule for the sender
After start_load, hold weight_matrix stable until busy has risen and fallen. After start_compute, hold act_vector stable until busy has risen and fallen.

## What the engine does (no work for the sender)
- Load takes N cycles. In load cycle k the engine feeds matrix row N-1-k (bottom row first), selected with the core's cycle counter.
- Compute takes 2N cycles. The held act_vector goes straight into the array. No skew logic is needed: every PE passes its activation on through its own register, so the vector reaches column c exactly c cycles after row 0, and the partial sums (which have no feedback) pick up each row's product at exactly the right cycle. Row r only needs act_vector[r] valid at compute cycle r.
- Result: result[c] = sum over r of act_vector[r] * weight_matrix[r][c].
- Measured: latency from start_compute to result_valid = 2N+1 cycles (7, 9, 17 for N = 3, 4, 8); one vector per 2N+1 cycles when passes are issued back to back.

## Out of scope (engine B, streaming)
Overlapping vectors (a new one every cycle) needs a real input skew bank and an output de-skew bank; see the Week 5/6 streaming engine.
