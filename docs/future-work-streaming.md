# Future work: streaming engine (engine B)

Status: not built. Deferred because of schedule. The analysis is kept here.

## Idea
Accept a new activation vector every cycle so several vectors are in flight at once, each a diagonal wave through the array.

## Hardware needed (N = 8)
- Input skew bank: row r delayed by r cycles, plus an input register: about 288 flip-flops.
- Output de-skew bank: column c delayed by N-1-c cycles so all results of one vector appear in the same cycle: about 532 flip-flops.
- Valid tracker: a small shift register, about 16 flip-flops.
- The per-column capture registers of the current design (152 flip-flops) are no longer needed.
- Net: about +680 flip-flops, roughly +5 percent area (estimate).

## Predicted effect (N = 8, estimate)
- Latency: unchanged, about 2N+1 cycles.
- Throughput: one vector per cycle in steady state. A burst of M vectors takes M + 2N cycles against M * (2N+1) for engine A. Speed-up: 1x (M = 1), 5.7x (M = 8), 13.6x (M = 64), up to 17x for long streams.
- Energy per vector: expected lower when the array stays busy (to be measured).

## Why it is not in the current plan
- Behind a 32-bit AXI-Lite register interface, total throughput is limited by the bus (two writes per vector and several reads), so the benefit would show at the core, not at the system level.
- Using it behind AXI-Lite would need input and output FIFOs in the wrapper.
- The schedule favours finishing engine A with the bus wrapper and a clean layout.

## Test plan if built
Same NumPy vectors, bursts with random gaps, N = 3, 4, 8. Checks: results, burst length M + 2N, valid tracking. Break-it checks: skew off by one, wrong de-skew, valid misaligned.
