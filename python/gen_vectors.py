#!/usr/bin/env python3
"""Golden test vectors for the v2 INT8 systolic array.

For every array size N, two test sets are written to sim/vectors/:
  set 0 : random weights, random activation vectors plus corner cases
  set 1 : worst-case weights (all -128) with extreme activation vectors,
          which pushes the accumulator to its largest possible value

Per set there are three hex files (one flat word per line):
  N{n}_s{k}_weights.hex   N lines, row 0 of W first (row r, element c = W[r][c])
  N{n}_s{k}_acts.hex      NV lines, element r = activation for row r
  N{n}_s{k}_expected.hex  NV lines, element c = y[c] = sum_r act[r] * W[r][c]

Element i of a flat word sits at bits [i*width +: width], two's complement,
exactly as the Verilog buses are laid out.

Usage:  python python/gen_vectors.py            (N = 3, 4, 8, 200 vectors)
        python python/gen_vectors.py --n 2 5 --nv 50
"""
import argparse
import os

import numpy as np

DW = 8                       # data width (INT8)
LO, HI = -(1 << (DW - 1)), (1 << (DW - 1)) - 1


def clog2(n):
    """Ceiling of log2(n), same as Verilog $clog2."""
    return (n - 1).bit_length() if n > 1 else 0


def flat_word(values, width):
    """Pack values into one integer, element i at bits [i*width +: width]."""
    word = 0
    for i, v in enumerate(values):
        word |= (int(v) & ((1 << width) - 1)) << (i * width)
    return word


def hex_line(values, width):
    ndigits = (len(values) * width + 3) // 4
    return format(flat_word(values, width), "0%dx" % ndigits)


def make_set(n, nv, rng, worst):
    if worst:
        W = np.full((n, n), LO, dtype=np.int64)
    else:
        W = rng.integers(LO, HI + 1, size=(n, n), dtype=np.int64)
        W[0, 0] = LO
        W[n - 1, n - 1] = HI
    acts = [np.full(n, LO), np.full(n, HI), np.zeros(n, dtype=np.int64),
            np.full(n, -1), np.array([LO if i % 2 == 0 else HI for i in range(n)])]
    while len(acts) < nv:
        if worst:
            acts.append(rng.choice([LO, HI, 0, -1], size=n))
        else:
            acts.append(rng.integers(LO, HI + 1, size=n))
    acts = np.array(acts[:nv], dtype=np.int64)
    expected = acts @ W                      # expected[v][c] = sum_r acts[v][r] * W[r][c]
    return W, acts, expected


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    ap = argparse.ArgumentParser()
    ap.add_argument("--n", type=int, nargs="+", default=[3, 4, 8])
    ap.add_argument("--nv", type=int, default=200)
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--out", default=os.path.join(here, "..", "sim", "vectors"))
    args = ap.parse_args()
    os.makedirs(args.out, exist_ok=True)

    for n in args.n:
        aw = 2 * DW + clog2(n)
        for k, worst in enumerate([False, True]):
            rng = np.random.default_rng(args.seed * 1000 + n * 10 + k)
            W, acts, exp = make_set(n, args.nv, rng, worst)
            lim = 1 << (aw - 1)
            assert exp.min() >= -lim and exp.max() <= lim - 1, "accumulator overflow"
            base = os.path.join(args.out, "N%d_s%d_" % (n, k))
            with open(base + "weights.hex", "w", newline="\n") as f:
                f.write("\n".join(hex_line(W[r, :], DW) for r in range(n)) + "\n")
            with open(base + "acts.hex", "w", newline="\n") as f:
                f.write("\n".join(hex_line(a, DW) for a in acts) + "\n")
            with open(base + "expected.hex", "w", newline="\n") as f:
                f.write("\n".join(hex_line(e, aw) for e in exp) + "\n")
            print("N=%d set %d (%s): %d vectors, results from %d to %d, accumulator %d bits (limit +-%d)"
                  % (n, k, "worst-case" if worst else "random", args.nv,
                     exp.min(), exp.max(), aw, lim))


if __name__ == "__main__":
    main()
