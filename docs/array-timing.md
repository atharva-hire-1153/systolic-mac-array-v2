# Array timing (N x N, weight stationary)

Dataflow: activations move right one PE per cycle, partial sums move down one PE per cycle. Weights are stored in the PEs.

    a0 --> [PE00] --> [PE01] -->
              |          |
              v          v
    a1 --> [PE10] --> [PE11] -->
              |          |
              v          v
             y0         y1

## Weight load (N cycles, weight_en high)
- Feed the bottom row of W first, the top row last. Each cycle every row copies the row above (shift register).
- After N cycles, PE[r][c] holds W[r][c].

## Compute (compute_en high for 2N cycles, cycle 0 is the first)
- Row r receives its activation at cycle r (skew of one cycle per row).
- PE[r][c] does its useful multiply-add at cycle r + c.
- Column c's answer is at the bottom PE during cycle N + c, so a capture register per column latches it then.
- Total: 2N cycles. All answers are captured by cycle 2N - 1.

## Worked example, N = 2
W = [[1, 2], [3, 4]], a = [5, 6], expected y = [23, 34].
- cycle 0: PE00 = 0 + 5*1 = 5
- cycle 1: PE01 = 0 + 5*2 = 10, PE10 = 5 + 6*3 = 23 (y0)
- cycle 2: PE11 = 10 + 6*4 = 34 (y1); capture y0 now
- cycle 3: capture y1 now

## Why per-column capture registers
After its answer appears, the bottom PE keeps computing and overwrites it one cycle later. v1 had this bug (pipeline recomputing and erasing results). The fix is to latch each column's answer at its own cycle (N + c).
