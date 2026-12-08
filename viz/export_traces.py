#!/usr/bin/env python3
"""Export cycle-by-cycle traces from the Verilog simulation for the web viewer.

For every tests/*.s program this:
  1. assembles it and runs it on the pipelined CPU in Icarus Verilog with
     +json=..., which makes tb/tb_mips.v write one JSON object per clock cycle,
  2. replays the register and memory writes recorded in that trace and checks
     the result equals the CPU's own end-of-run dump (and the reference model),
  3. writes build/traces.json and builds viz/pipeline_viewer.html, a single
     self-contained page with the traces embedded.

Usage:  python viz/export_traces.py            (needs iverilog/vvp on PATH)
"""
import glob
import json
import os
import re
import sys

VIZ = os.path.dirname(os.path.abspath(__file__))
HERE = os.path.dirname(VIZ)
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "asm"))
import run_tests  # noqa: E402
import mips_asm   # noqa: E402
import mips_iss   # noqa: E402

M32 = 0xFFFFFFFF
RN = ["zero", "at", "v0", "v1", "a0", "a1", "a2", "a3", "t0", "t1", "t2", "t3", "t4", "t5", "t6", "t7",
      "s0", "s1", "s2", "s3", "s4", "s5", "s6", "s7", "t8", "t9", "k0", "k1", "gp", "sp", "fp", "ra"]


def R(i):
    return "$" + RN[i]


def sx16(v):
    return v - 0x10000 if v & 0x8000 else v


def disasm(w, pc):
    """Disassemble one instruction word (class instruction list)."""
    op, rs, rt, rd = w >> 26, (w >> 21) & 31, (w >> 16) & 31, (w >> 11) & 31
    sa, fn, imm = (w >> 6) & 31, w & 63, w & 0xFFFF
    if w == 0:
        return "nop"
    if op == 0:
        if fn == 0x0D:
            return "halt"
        if fn == 0x00:
            return f"sll {R(rd)}, {R(rt)}, {sa}"
        if fn == 0x02:
            return f"{'rotr' if rs == 1 else 'srl'} {R(rd)}, {R(rt)}, {sa}"
        if fn == 0x03:
            return f"sra {R(rd)}, {R(rt)}, {sa}"
        if fn in (0x04, 0x06, 0x07):
            m = {0x04: "sllv", 0x06: "rotrv" if sa == 1 else "srlv", 0x07: "srav"}[fn]
            return f"{m} {R(rd)}, {R(rt)}, {R(rs)}"
        if fn == 0x08:
            return f"jr {R(rs)}"
        if fn in (0x10, 0x12):
            return f"{'mfhi' if fn == 0x10 else 'mflo'} {R(rd)}"
        if fn in (0x11, 0x13):
            return f"{'mthi' if fn == 0x11 else 'mtlo'} {R(rs)}"
        if fn in (0x18, 0x19):
            return f"{'mult' if fn == 0x18 else 'multu'} {R(rs)}, {R(rt)}"
        names = {0x20: "add", 0x21: "addu", 0x22: "sub", 0x24: "and", 0x25: "or", 0x26: "xor",
                 0x27: "nor", 0x2A: "slt", 0x2B: "sltu", 0x0A: "movz", 0x0B: "movn"}
        if fn in names:
            return f"{names[fn]} {R(rd)}, {R(rs)}, {R(rt)}"
    if op == 0x1C:
        if fn == 0x02:
            return f"mul {R(rd)}, {R(rs)}, {R(rt)}"
        if fn in (0x00, 0x04):
            return f"{'madd' if fn == 0 else 'msub'} {R(rs)}, {R(rt)}"
    if op == 0x1F and fn == 0x20:
        return f"{'seb' if sa == 0x10 else 'seh'} {R(rd)}, {R(rt)}"
    if op in (0x02, 0x03):
        t = ((w & 0x3FFFFFF) << 2)
        return f"{'j' if op == 2 else 'jal'} 0x{t:x}"
    if op in (0x04, 0x05):
        return f"{'beq' if op == 4 else 'bne'} {R(rs)}, {R(rt)}, 0x{(pc + 4 + sx16(imm) * 4) & M32:x}"
    if op in (0x06, 0x07):
        return f"{'blez' if op == 6 else 'bgtz'} {R(rs)}, 0x{(pc + 4 + sx16(imm) * 4) & M32:x}"
    if op == 0x01:
        return f"{'bgez' if rt == 1 else 'bltz'} {R(rs)}, 0x{(pc + 4 + sx16(imm) * 4) & M32:x}"
    if op == 0x0F:
        return f"lui {R(rt)}, 0x{imm:x}"
    ia = {0x08: "addi", 0x09: "addiu", 0x0A: "slti", 0x0B: "sltiu"}
    if op in ia:
        return f"{ia[op]} {R(rt)}, {R(rs)}, {sx16(imm)}"
    il = {0x0C: "andi", 0x0D: "ori", 0x0E: "xori"}
    if op in il:
        return f"{il[op]} {R(rt)}, {R(rs)}, 0x{imm:x}"
    mm = {0x20: "lb", 0x21: "lh", 0x23: "lw", 0x28: "sb", 0x29: "sh", 0x2B: "sw"}
    if op in mm:
        return f"{mm[op]} {R(rt)}, {sx16(imm)}({R(rs)})"
    return f".word 0x{w:08x}"


def listing(text, words):
    """pc -> (source line number, label) using the assembler's own pass-1 rules."""
    pc, out, labels_at = 0, {}, {}
    for lineno, raw in enumerate(text.splitlines(), 1):
        line = raw.split("#", 1)[0].strip()
        while True:
            m = re.match(r"^([A-Za-z_][\w.]*):\s*(.*)$", line)
            if not m:
                break
            labels_at.setdefault(pc, m.group(1))
            line = m.group(2).strip()
        if not line:
            continue
        parts = line.split(None, 1)
        args = [a.strip() for a in parts[1].split(",")] if len(parts) > 1 else []
        for m2, a2 in mips_asm.expand(parts[0].lower(), args):
            size = 1
            if m2 == "li":
                try:
                    size = mips_asm.li_words(mips_asm.num(a2[1]))
                except mips_asm.AsmError:
                    size = 2
            for k in range(size):
                out[pc + 4 * k] = lineno
            pc += 4 * size
    rows = []
    for i, w in enumerate(words):
        p = 4 * i
        rows.append({"pc": p, "w": w, "asm": disasm(w, p), "line": out.get(p, 0), "label": labels_at.get(p, "")})
    return rows


# fields kept per cycle, in this order (the page reads them by name)
FIELDS = ["c", "pc", "if", "npc", "pcsrc", "taken", "id", "ex", "mem", "wb",
          "stall", "squash", "lu", "brex", "brmem", "fa", "fb", "fida", "fidb", "ida", "idb",
          "exa", "exb", "alua", "alub", "aluop", "exres", "hiw", "low", "mov", "exrw", "exdst",
          "hi", "lo", "alu64", "mr", "mw", "maddr", "mwdata", "msize", "mrdata",
          "we", "wa", "wd", "wsel", "wjal", "mword"]


def export_one(path):
    text = open(path).read()
    name = os.path.splitext(os.path.basename(path))[0]
    words = mips_asm.assemble(text)
    jpath = os.path.join(run_tests.BUILD, name + ".jsonl")
    got = run_tests.simulate(words, name, json_out=jpath)
    ref = mips_iss.run(words)
    cyc = [json.loads(l) for l in open(jpath)]

    # replay register / memory writes from the trace and compare with the CPU dump
    regs, mem, hi, lo = [0] * 32, {}, 0, 0
    for c in cyc:
        c["mword"] = None
        if c["mw"]:
            a = c["maddr"] & M32
            i = (a >> 2) % 1024
            old = mem.get(i, 0)
            if c["msize"] == 1:
                sh = 8 * (a & 3); mask = 0xFF << sh
            elif c["msize"] == 2:
                sh = 16 if a & 2 else 0; mask = 0xFFFF << sh
            else:
                sh = 0; mask = M32
            new = (old & ~mask & M32) | ((c["mwdata"] << sh) & mask)
            mem[i] = new
            c["mword"] = [i * 4, new]
        if c["we"] and c["wa"]:
            regs[c["wa"]] = c["wd"]
    last = cyc[-1]
    # HI/LO written by the instruction in EX at the final edge are not in "hi"/"lo" yet
    hi = int(last["alu64"][:8], 16) if last["hiw"] else last["hi"]
    lo = int(last["alu64"][8:], 16) if last["low"] else last["lo"]
    errs = []
    for r in range(1, 32):
        if regs[r] != got["regs"][r]:
            errs.append(f"r{r}: trace {regs[r]:08x} cpu {got['regs'][r]:08x}")
    if {k * 4: v for k, v in mem.items() if v} != got["mem"]:
        errs.append("memory differs between trace replay and CPU dump")
    if (hi, lo) != (got["hi"], got["lo"]):
        errs.append("HI/LO differ")
    errs += run_tests.compare(ref, got, run_tests.parse_expects(text))
    if errs:
        raise SystemExit(f"{name}: " + "; ".join(errs[:5]))

    title = ""
    for line in text.splitlines():
        if line.startswith("#"):
            title += line.lstrip("# ").rstrip() + " "
        else:
            break
    return {
        "name": name, "title": title.strip(), "source": text, "listing": listing(text, words),
        "fields": FIELDS, "rows": [[c[f] for f in FIELDS] for c in cyc],
        "stats": {"cycles": got["cycles"], "stalls": got["stalls"], "squashes": got["squashes"],
                  "instructions": ref["instructions"]},
        "final": {"regs": got["regs"], "hi": got["hi"], "lo": got["lo"], "mem": got["mem"]},
    }


def main():
    run_tests.build()
    files = sorted(glob.glob(os.path.join(HERE, "tests", "*.s")))
    progs = []
    for f in files:
        p = export_one(f)
        progs.append(p)
        print(f"{p['name']:<22}{len(p['rows']):>6} cycles  trace replay matches CPU dump")
    data = json.dumps({"programs": progs}, separators=(",", ":"))
    with open(os.path.join(run_tests.BUILD, "traces.json"), "w") as f:
        f.write(data)
    tpl = open(os.path.join(VIZ, "viewer_template.html"), encoding="utf-8").read()
    html = tpl.replace("/*__TRACE_DATA__*/null", data.replace("</", "<\\/"))
    out = os.path.join(VIZ, "pipeline_viewer.html")
    with open(out, "w", encoding="utf-8") as f:
        f.write(html)
    print(f"wrote {out} ({len(html) // 1024} KB)")


if __name__ == "__main__":
    main()
