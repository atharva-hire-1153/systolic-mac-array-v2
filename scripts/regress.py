#!/usr/bin/env python3
"""Run every test with one command.

    python3 scripts/regress.py            run all tests
    python3 scripts/regress.py --mutants  also break the design on purpose in 16 ways
                                          and check that the tests notice each one

Needs (Ubuntu / WSL):   sudo apt install -y iverilog python3-numpy yosys
Exit code 0 = everything passed, 1 = something failed.
"""
import argparse
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BUILD = ROOT / "build"

# tb_array.v reads its vectors from ../../../../../../sim/vectors/ relative to the
# simulator's working directory (where Vivado runs it). We run the simulator from a
# folder of the same depth inside build/, so the same testbench works unchanged.
RUNDIR = BUILD / "a" / "b" / "c" / "d" / "e"

RTL = ["rtl/PE_MAC.v", "rtl/pe_grid.v", "rtl/systolic_array.v"]
ENGINE_RTL = RTL + ["rtl/systolic_engine.v"]
AXIL_RTL = ENGINE_RTL + ["rtl/systolic_axil.v"]


def run(cmd, cwd=ROOT):
    return subprocess.run(cmd, cwd=str(cwd), capture_output=True, text=True)


def simulate(name, files, src_root=ROOT):
    """Compile with Icarus Verilog (Verilog-2005 mode) and run. Returns (log, compiled_ok)."""
    BUILD.mkdir(exist_ok=True)
    out = BUILD / (name + ".out")
    c = run(["iverilog", "-g2005", "-Wno-timescale", "-o", str(out)]
            + [str(src_root / f) for f in files])
    if c.returncode != 0:
        return c.stdout + c.stderr, False
    RUNDIR.mkdir(parents=True, exist_ok=True)
    r = run(["vvp", str(out)], cwd=RUNDIR)
    return r.stdout + r.stderr, True


def test_pe():
    log, ok = simulate("tb_pe", ["rtl/PE_MAC.v", "tb/tb_pe.v"])
    return ok and "ALL TESTS PASSED" in log, log


def test_array():
    log, ok = simulate("tb_array", RTL + ["tb/tb_array.v"])
    return ok and "ALL TESTS PASSED" in log, log


def test_engine():
    log, ok = simulate("tb_engine", ENGINE_RTL + ["tb/tb_engine.v"])
    return ok and "ALL TESTS PASSED" in log, log


def test_axil():
    log, ok = simulate("tb_axil", AXIL_RTL + ["tb/tb_axil.v"])
    return ok and "ALL TESTS PASSED" in log, log


def test_yosys(files=None, top="systolic_array"):
    """Can the open-source synthesis tool (the one OpenLane uses) read and synthesize the RTL?
    This is the check that v1's array-style ports would have failed."""
    if not shutil.which("yosys"):
        return None, "yosys not installed, skipped (sudo apt install yosys)"
    script = ("read_verilog " + " ".join(files or RTL) +
              "; hierarchy -top %s; synth -top %s -flatten" % (top, top))
    r = run(["yosys", "-q", "-p", script])
    return r.returncode == 0, r.stdout + r.stderr


def vectors_match():
    """Informational: does regenerating the NumPy vectors give the committed files?"""
    out = BUILD / "vectors_check"
    shutil.rmtree(out, ignore_errors=True)
    r = run([sys.executable, "python/gen_vectors.py", "--out", str(out)])
    if r.returncode != 0:
        return None, r.stdout + r.stderr
    committed = sorted((ROOT / "sim" / "vectors").glob("*.hex"))
    fresh = sorted(out.glob("*.hex"))
    if [p.name for p in committed] != [p.name for p in fresh]:
        return False, "different set of files"
    for a, b in zip(committed, fresh):
        if a.read_bytes().replace(b"\r\n", b"\n") != b.read_bytes().replace(b"\r\n", b"\n"):
            return False, a.name + " differs"
    return True, ""


# (description, file to change, text to find, replacement, which testbench should notice)
MUTANTS = [
    ("PE: act_in loses 'signed'", "rtl/PE_MAC.v",
     "input  wire signed [DATA_WIDTH-1:0]  act_in,",
     "input  wire        [DATA_WIDTH-1:0]  act_in,", "pe"),
    ("PE: product truncated to 8 bits", "rtl/PE_MAC.v",
     "wire signed [2*DATA_WIDTH-1:0] product;",
     "wire signed [DATA_WIDTH-1:0] product;", "pe"),
    ("PE: compute beats weight load", "rtl/PE_MAC.v",
     "        end else if (weight_en) begin\n"
     "            weight_reg <= weight_in;\n"
     "        end else if (compute_en) begin\n"
     "            act_out  <= act_in;\n"
     "            psum_out <= psum_in + product;\n"
     "        end",
     "        end else if (compute_en) begin\n"
     "            act_out  <= act_in;\n"
     "            psum_out <= psum_in + product;\n"
     "        end else if (weight_en) begin\n"
     "            weight_reg <= weight_in;\n"
     "        end", "pe"),
    ("Array: capture one cycle late", "rtl/systolic_array.v",
     "if (cnt == N + i)", "if (cnt == N + i + 1)", "array"),
    ("Array: command accepted while busy", "rtl/systolic_array.v",
     "                COMPUTE: begin\n",
     "                COMPUTE: begin\n"
     "                    if (start_load) begin state <= LOAD; cnt <= 0; end\n", "array"),
    ("Array: result_valid not held", "rtl/systolic_array.v",
     "                IDLE: begin\n",
     "                IDLE: begin\n"
     "                    result_valid <= 1'b0;\n", "array"),
    ("Testbench: weights fed in wrong order", "tb/tb_array.v",
     "weight_col_in = wmem[N-1-k];", "weight_col_in = wmem[k];", "array"),
    ("Engine: weight rows fed top row first", "rtl/systolic_engine.v",
     "cycle_idx == N - 1 - wi", "cycle_idx == wi", "engine"),
    ("Engine: vector only present at cycle 0", "rtl/systolic_engine.v",
     "wire [N*DATA_WIDTH-1:0] act_row = act_vector;",
     "wire [N*DATA_WIDTH-1:0] act_row = (cycle_idx == 0) ? act_vector : {N*DATA_WIDTH{1'b0}};", "engine"),
    ("Engine: vector one cycle late", "rtl/systolic_engine.v",
     "wire [N*DATA_WIDTH-1:0] act_row = act_vector;",
     "wire [N*DATA_WIDTH-1:0] act_row = (cycle_idx > 0) ? act_vector : {N*DATA_WIDTH{1'b0}};", "engine"),
    ("AXI-Lite: results zero-extended, not sign-extended", "rtl/systolic_axil.v",
     "rd_mux = {{(32-ACC){result[rk*ACC + ACC - 1]}}, result[rk*ACC +: ACC]};",
     "rd_mux = {{(32-ACC){1'b0}}, result[rk*ACC +: ACC]};", "axil"),
    ("AXI-Lite: weight/act writes accepted while busy", "rtl/systolic_axil.v",
     "if (do_write && !busy_ext) begin", "if (do_write) begin", "axil"),
    ("AXI-Lite: RESULT_VALID not masked by BUSY", "rtl/systolic_axil.v",
     "{30'd0, result_valid & ~busy_ext, busy_ext}", "{30'd0, result_valid, busy_ext}", "axil"),
    ("AXI-Lite: BUSY misses the start-pulse cycle", "rtl/systolic_axil.v",
     "wire             busy_ext = engine_busy | start_load_q | start_compute_q;",
     "wire             busy_ext = engine_busy;", "axil"),
    ("AXI-Lite: byte strobes ignored", "rtl/systolic_axil.v",
     "wstrb_q <= s_axi_wstrb;", "wstrb_q <= 4'hF;", "axil"),
    ("AXI-Lite: weight words written in reverse order", "rtl/systolic_axil.v",
     "if (waddr_q == WEIGHT_WORD + wi)", "if (waddr_q == WEIGHT_WORD + (WW - 1 - wi))", "axil"),
]


def test_mutants():
    """Break the design one way at a time. Every break must make a testbench FAIL."""
    results = []
    mut = BUILD / "mut"
    for desc, fname, old, new, which in MUTANTS:
        shutil.rmtree(mut, ignore_errors=True)
        (mut / "rtl").mkdir(parents=True)
        (mut / "tb").mkdir(parents=True)
        for f in list((ROOT / "rtl").glob("*.v")) + list((ROOT / "tb").glob("*.v")):
            text = f.read_text().replace("\r\n", "\n")
            (mut / f.parent.name / f.name).write_text(text)
        target = mut / fname
        text = target.read_text()
        if text.count(old) != 1:
            results.append((desc, "SCRIPT ERROR", "pattern found %d times" % text.count(old)))
            continue
        target.write_text(text.replace(old, new))
        if which == "pe":
            log, ok = simulate("mut_pe", ["rtl/PE_MAC.v", "tb/tb_pe.v"], src_root=mut)
        elif which == "engine":
            log, ok = simulate("mut_engine", ENGINE_RTL + ["tb/tb_engine.v"], src_root=mut)
        elif which == "axil":
            log, ok = simulate("mut_axil", AXIL_RTL + ["tb/tb_axil.v"], src_root=mut)
        else:
            log, ok = simulate("mut_array", RTL + ["tb/tb_array.v"], src_root=mut)
        if not ok:
            results.append((desc, "SCRIPT ERROR", "broken version did not compile"))
        elif "TESTS FAILED" in log:
            results.append((desc, "CAUGHT", ""))
        else:
            results.append((desc, "MISSED", "the tests still passed"))
    shutil.rmtree(mut, ignore_errors=True)
    return results


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--mutants", action="store_true",
                    help="also run the break-it-on-purpose checks")
    args = ap.parse_args()

    for tool in ("iverilog", "vvp", "python3"):
        if not shutil.which(tool):
            print("Missing tool: %s\nInstall with: sudo apt install -y iverilog python3-numpy yosys" % tool)
            return 2

    failed = False
    print("Running tests in", ROOT)

    ok, log = test_pe()
    print("  PE testbench ..................... %s" % ("PASS" if ok else "FAIL"))
    if not ok:
        failed = True
        print(log[-1500:])

    ok, log = test_array()
    print("  Array testbench (N=3,4,8) ........ %s" % ("PASS" if ok else "FAIL"))
    if not ok:
        failed = True
        print(log[-1500:])

    ok, log = test_engine()
    print("  Engine testbench (N=3,4,8) ....... %s" % ("PASS" if ok else "FAIL"))
    if not ok:
        failed = True
        print(log[-1500:])
    else:
        for line in log.splitlines():
            if line.startswith(("LATENCY", "THROUGHPUT")):
                print("      " + line)

    ok, log = test_axil()
    print("  AXI-Lite testbench (N=4,8) ....... %s" % ("PASS" if ok else "FAIL"))
    if not ok:
        failed = True
        print(log[-1500:])
    else:
        for line in log.splitlines():
            if line.startswith("SYSTEM"):
                print("      " + line)

    ok, log = test_yosys()
    label = "skipped" if ok is None else ("PASS" if ok else "FAIL")
    print("  Yosys reads and synthesizes ...... %s" % label)
    if ok is False:
        failed = True
        print(log[-1500:])
    elif ok is None:
        print("      (%s)" % log)

    ok, log = test_yosys(ENGINE_RTL, "systolic_engine")
    label = "skipped" if ok is None else ("PASS" if ok else "FAIL")
    print("  Yosys reads the engine ........... %s" % label)
    if ok is False:
        failed = True
        print(log[-1500:])

    ok, log = test_yosys(AXIL_RTL, "systolic_axil")
    label = "skipped" if ok is None else ("PASS" if ok else "FAIL")
    print("  Yosys reads the AXI-Lite wrapper . %s" % label)
    if ok is False:
        failed = True
        print(log[-1500:])

    ok, note = vectors_match()
    if ok is True:
        print("  NumPy vectors reproducible ....... same as committed files")
    elif ok is False:
        print("  NumPy vectors reproducible ....... differ (%s); probably a NumPy version"
              " difference, the tests above ran on the committed files" % note)
    else:
        print("  NumPy vectors reproducible ....... could not check")
        print(note[-500:])

    if args.mutants:
        print("\nBreak-it-on-purpose checks (each one must be CAUGHT):")
        for desc, verdict, extra in test_mutants():
            print("  %-42s %s %s" % (desc, verdict, extra))
            if verdict != "CAUGHT":
                failed = True

    print("\nRESULT:", "FAILED" if failed else "ALL GOOD")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
