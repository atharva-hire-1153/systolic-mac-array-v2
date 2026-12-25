# AXI-Lite wrapper spec (engine A; N a multiple of 4)

Module: systolic_axil (wraps systolic_engine). 32-bit data, 8-bit byte address, word-aligned accesses.

## Register map for N = 8
| Offset | Name | Access | Meaning |
|---|---|---|---|
| 0x00 | CONTROL | write | bit 0 = START_LOAD, bit 1 = START_COMPUTE. Writing 1 makes a one-cycle pulse. Reads return 0. |
| 0x04 | STATUS | read | bit 0 = BUSY, bit 1 = RESULT_VALID |
| 0x10-0x4C | WEIGHT0..15 | read/write | weight matrix, row-major, four 8-bit weights per word, lowest byte = lowest index |
| 0x50-0x54 | ACT0..1 | read/write | activation vector, four 8-bit values per word |
| 0x60-0x7C | RESULT0..7 | read | result of column c, sign-extended from ACC_WIDTH to 32 bits |

General N: weight words = N*N*8/32, activation words = N*8/32, result words = N.

## Behaviour (proposed)
- WEIGHT and ACT registers keep their value until overwritten. This satisfies the engine rule "hold the data until busy falls".
- Writes to WEIGHT and ACT while BUSY are ignored, so software cannot change the engine inputs mid-pass.
- CONTROL writes while BUSY are ignored (the core ignores them as well).
- RESULT registers hold the last finished result; STATUS.RESULT_VALID says when it is fresh.
- One outstanding transaction at a time. BRESP and RRESP are always OKAY. Unmapped reads return 0, unmapped writes are ignored. Byte strobes are honoured for WEIGHT and ACT.
- No interrupt; software polls STATUS.
- BUSY also covers the cycle between a CONTROL write and the engine starting, and RESULT_VALID is never 1 while BUSY is 1, so software can poll immediately after a START.
- Why N must be a multiple of 4: the activation vector is N*8 bits and the weights are N*N*8 bits; both must fill whole 32-bit words.

## Software sequence
1. Write WEIGHT0..15, write CONTROL = 1 (load), poll STATUS until BUSY = 0.
2. Write ACT0..1, write CONTROL = 2 (compute), poll STATUS until RESULT_VALID = 1.
3. Read RESULT0..7.

## Costs and notes
- The wrapper holds a second copy of the weights and the vector: about 576 flip-flops at N = 8 (estimate: +4 percent area). Loading the weights row by row would avoid most of it (possible later optimization).
- Pins: engine ports alone at N = 8 would need about 734; the AXI-Lite interface needs about 100.
