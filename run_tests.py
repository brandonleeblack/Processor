#!/usr/bin/env python3
"""Build the processor with Icarus Verilog and run every test program.

For each tests/*.s program this:
  1. assembles it (asm/mips_asm.py),
  2. runs it on the instruction-at-a-time reference model (asm/mips_iss.py),
  3. runs it on the pipelined Verilog CPU (rtl/*.v) in Icarus Verilog,
  4. checks registers, HI/LO and data memory match, plus any "# expect" lines.

Usage:
  python run_tests.py                 # all directed tests
  python run_tests.py tests/hazards.s --trace   # one test with a cycle-by-cycle trace
  python run_tests.py --fuzz 200      # also run 200 random programs
"""
import glob
import os
import random
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "asm"))
import mips_asm  # noqa: E402
import mips_iss  # noqa: E402

BUILD = os.path.join(HERE, "build")
SIM = os.path.join(BUILD, "sim.vvp")


def build():
    os.makedirs(BUILD, exist_ok=True)
    srcs = [os.path.join(HERE, "tb", "tb_mips.v")] + sorted(glob.glob(os.path.join(HERE, "rtl", "*.v")))
    cmd = ["iverilog", "-g2012", "-I", os.path.join(HERE, "rtl"), "-o", SIM] + srcs
    subprocess.run(cmd, check=True)


def simulate(words, name, trace=False, vcd=None, json_out=None):
    hexf = os.path.join(BUILD, name + ".hex")
    dumpf = os.path.join(BUILD, name + ".dump")
    with open(hexf, "w") as f:
        f.writelines(f"{w:08x}\n" for w in list(words) + [0] * (1024 - len(words)))
    if os.path.exists(dumpf):
        os.remove(dumpf)
    cmd = ["vvp", "-n", SIM, f"+prog={hexf}", f"+dump={dumpf}"]
    if trace:
        cmd.append("+trace")
    if vcd:
        cmd.append(f"+vcd={vcd}")
    if json_out:                      # per-cycle trace for viz/pipeline_viewer.html
        cmd.append(f"+json={json_out}")
    out = subprocess.run(cmd, capture_output=True, text=True).stdout
    if trace:
        print(out)
    if not os.path.exists(dumpf):
        raise RuntimeError("simulation did not halt:\n" + out[-2000:])
    st = {"regs": [0] * 32, "mem": {}}
    for line in open(dumpf):
        k, v = line.split()
        if k in ("cycles", "stalls", "squashes"):
            st[k] = int(v)
        elif k in ("hi", "lo"):
            st[k] = int(v, 16)
        elif k[0] == "r":
            st["regs"][int(k[1:])] = int(v, 16)
        elif k[0] == "m":
            st["mem"][int(k[1:])] = int(v, 16)
    return st


def parse_expects(text):
    exp = []
    for m in re.finditer(r"#\s*expect\s+(\S+)\s*=\s*(\S+)", text):
        exp.append((m.group(1), int(m.group(2), 0) & 0xFFFFFFFF))
    return exp


def compare(ref, got, expects):
    errs = []
    for i in range(1, 32):
        if ref["regs"][i] != got["regs"][i]:
            errs.append(f"${i}: model {ref['regs'][i]:08x}, cpu {got['regs'][i]:08x}")
    for k in ("hi", "lo"):
        if ref[k] != got[k]:
            errs.append(f"{k}: model {ref[k]:08x}, cpu {got[k]:08x}")
    for i, w in enumerate(ref["mem"]):
        if w != got["mem"].get(i * 4, 0):
            errs.append(f"mem[{i*4:#x}]: model {w:08x}, cpu {got['mem'].get(i*4, 0):08x}")
    for loc, val in expects:
        if loc.startswith("mem["):
            actual = got["mem"].get(int(loc[4:-1], 0), 0)
        elif loc in ("hi", "lo"):
            actual = got[loc]
        else:
            actual = got["regs"][mips_asm.reg(loc)]
        if actual != val:
            errs.append(f"expect {loc} = {val:#010x}, cpu has {actual:#010x}")
    return errs


def run_one(name, words, expects, trace=False, vcd=None):
    ref = mips_iss.run(words)
    got = simulate(words, name, trace, vcd)
    errs = compare(ref, got, expects)
    return errs, ref["instructions"], got


def random_program(rng, n=60):
    """Random straight-line + forward-branch code that stresses forwarding,
    load-use and branch hazards with a small register pool."""
    regs = ["$t0", "$t1", "$t2", "$t3", "$s0", "$s1"]
    lines = [f"li {r}, {rng.randint(-50, 50)}" for r in regs]
    lines.append("li $gp, 0x100")
    lab = 0
    for i in range(n):
        r = lambda: rng.choice(regs)
        k = rng.random()
        if k < 0.30:
            lines.append(f"{rng.choice(['add','addu','sub','and','or','xor','nor','slt','sltu'])} {r()}, {r()}, {r()}")
        elif k < 0.42:
            op = rng.choice(['addi', 'addiu', 'slti', 'sltiu', 'andi', 'ori', 'xori'])
            imm = rng.randint(0, 0xFFFF) if op in ('andi', 'ori', 'xori') else rng.randint(-32768, 32767)
            lines.append(f"{op} {r()}, {r()}, {imm}")
        elif k < 0.48:
            lines.append(f"{rng.choice(['sll','srl','sra','rotr'])} {r()}, {r()}, {rng.randint(0, 31)}")
        elif k < 0.52:
            lines.append(f"{rng.choice(['sllv','srlv','srav','rotrv'])} {r()}, {r()}, {r()}")
        elif k < 0.55:
            lines.append(f"{rng.choice(['seb','seh'])} {r()}, {r()}")
        elif k < 0.65:
            off = rng.randrange(0, 64, 4)
            lines.append(f"sw {r()}, {off}($gp)")
            ld = rng.choice(['lw', 'lb', 'lh'])
            adj = {'lw': 0, 'lh': rng.choice([0, 2])}.get(ld, rng.randint(0, 3))
            lines.append(f"{ld} {r()}, {off + adj}($gp)")
        elif k < 0.70:
            lines.append(f"{rng.choice(['sb','sh'])} {r()}, {rng.randrange(0, 64, 2)}($gp)")
        elif k < 0.76:
            lines.append(f"{rng.choice(['mult','multu','madd','msub'])} {r()}, {r()}")
            lines.append(f"{rng.choice(['mfhi','mflo'])} {r()}")
        elif k < 0.80:
            lines.append(f"{rng.choice(['movz','movn'])} {r()}, {r()}, {r()}")
        elif k < 0.82:
            lines.append(f"mul {r()}, {r()}, {r()}")
        elif k < 0.95:
            lab += 1
            br = rng.choice(["beq", "bne", "blez", "bgtz", "bltz", "bgez"])
            if br in ("beq", "bne"):
                lines.append(f"{br} {r()}, {r()}, L{lab}")
            else:
                lines.append(f"{br} {r()}, L{lab}")
            for _ in range(rng.randint(0, 3)):
                lines.append(f"addiu {r()}, {r()}, {rng.randint(1, 9)}")
            lines.append(f"L{lab}:")
        else:
            lab += 1
            lines.append(f"jal F{lab}")
            lines.append(f"j E{lab}")
            lines.append(f"F{lab}: addiu {r()}, $ra, 3")
            lines.append("jr $ra")
            lines.append(f"E{lab}:")
    # make the outcome visible in memory too
    for j, rg in enumerate(regs):
        lines.append(f"sw {rg}, {0x80 + 4 * j}($gp)")
    lines.append("halt")
    return "\n".join(lines)


def main():
    args = sys.argv[1:]
    trace = "--trace" in args
    fuzz = 0
    if "--fuzz" in args:
        fuzz = int(args[args.index("--fuzz") + 1])
    files = [a for a in args if a.endswith(".s")] or sorted(glob.glob(os.path.join(HERE, "tests", "*.s")))
    build()
    failed = 0
    print(f"{'program':<22}{'instrs':>8}{'cycles':>8}{'stalls':>8}{'squash':>8}{'CPI':>7}  result")
    for path in files:
        text = open(path).read()
        name = os.path.splitext(os.path.basename(path))[0]
        words = mips_asm.assemble(text)
        vcd = os.path.join(BUILD, name + ".vcd") if trace else None
        errs, n, got = run_one(name, words, parse_expects(text), trace, vcd)
        cpi = (got["cycles"] - 4) / n   # subtract pipeline fill
        status = "PASS" if not errs else "FAIL"
        failed += bool(errs)
        print(f"{name:<22}{n:>8}{got['cycles']:>8}{got['stalls']:>8}{got['squashes']:>8}{cpi:>7.2f}  {status}")
        for e in errs[:10]:
            print("    " + e)
    if fuzz:
        rng = random.Random(1234)
        fz_fail = 0
        for i in range(fuzz):
            text = random_program(rng)
            words = mips_asm.assemble(text)
            errs, n, got = run_one("fuzz", words, [])
            if errs:
                fz_fail += 1
                with open(os.path.join(BUILD, f"fuzz_fail_{i}.s"), "w") as f:
                    f.write(text)
                if fz_fail <= 3:
                    print(f"fuzz #{i} FAIL: " + "; ".join(errs[:5]))
        print(f"random programs: {fuzz - fz_fail}/{fuzz} match the reference model")
        failed += fz_fail
    print("ALL PASS" if not failed else f"{failed} FAILED")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
