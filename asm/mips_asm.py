#!/usr/bin/env python3
"""Small MIPS assembler for the pipelined processor's instruction set.

Instruction set: the class list in "MIPS Commands 10-29-17.xlsx".
Usage: python mips_asm.py prog.s prog.hex
Supports labels, '#' comments, register names ($t0 or $8), decimal/hex
immediates, and pseudo-ops: nop, move, li, la(=li of label address), b, halt.
"""
import re
import sys

REGS = {n: i for i, n in enumerate(
    "zero at v0 v1 a0 a1 a2 a3 t0 t1 t2 t3 t4 t5 t6 t7 "
    "s0 s1 s2 s3 s4 s5 s6 s7 t8 t9 k0 k1 gp sp fp ra".split())}
REGS["s8"] = 30

R3 = {"add": 0x20, "addu": 0x21, "sub": 0x22, "and": 0x24, "or": 0x25,
      "xor": 0x26, "nor": 0x27, "slt": 0x2A, "sltu": 0x2B, "movz": 0x0A, "movn": 0x0B}
SHIFT_IMM = {"sll": (0x00, 0), "srl": (0x02, 0), "sra": (0x03, 0), "rotr": (0x02, 1)}   # (funct, rs field)
SHIFT_VAR = {"sllv": (0x04, 0), "srlv": (0x06, 0), "srav": (0x07, 0), "rotrv": (0x06, 1)}  # (funct, sa field)
MULDIV = {"mult": 0x18, "multu": 0x19}
SPECIAL2 = {"madd": 0x00, "msub": 0x04}
SEXT = {"seb": 0x10, "seh": 0x18}
IMM_ARITH = {"addi": 0x08, "addiu": 0x09, "slti": 0x0A, "sltiu": 0x0B,
             "andi": 0x0C, "ori": 0x0D, "xori": 0x0E}
MEM = {"lb": 0x20, "lh": 0x21, "lw": 0x23, "sb": 0x28, "sh": 0x29, "sw": 0x2B}


class AsmError(Exception):
    pass


def reg(tok):
    tok = tok.strip()
    if not tok.startswith("$"):
        raise AsmError(f"expected register, got {tok!r}")
    name = tok[1:]
    if name.isdigit() and 0 <= int(name) < 32:
        return int(name)
    if name in REGS:
        return REGS[name]
    raise AsmError(f"unknown register {tok!r}")


def num(tok, labels=None):
    tok = tok.strip()
    if labels is not None and tok in labels:
        return labels[tok]
    try:
        return int(tok, 0)
    except ValueError:
        raise AsmError(f"bad number {tok!r}")


def r_type(rs, rt, rd, shamt, funct, op=0):
    return (op << 26) | (rs << 21) | (rt << 16) | (rd << 11) | (shamt << 6) | funct


def i_type(op, rs, rt, imm):
    return (op << 26) | (rs << 21) | (rt << 16) | (imm & 0xFFFF)


def expand(mnem, args):
    """Expand pseudo-instructions into (mnemonic, args) pairs."""
    if mnem == "nop":
        return [("sll", ["$0", "$0", "0"])]
    if mnem == "move":
        return [("addu", [args[0], args[1], "$0"])]
    if mnem == "b":
        return [("beq", ["$0", "$0", args[0]])]
    if mnem in ("li", "la"):
        return [("li", args)]          # sized in pass 1 (1 or 2 words)
    if mnem == "halt":
        return [("break", [])]
    return [(mnem, args)]


def li_words(value):
    value &= 0xFFFFFFFF
    sval = value - (1 << 32) if value & 0x80000000 else value
    if -32768 <= sval <= 32767:
        return 1
    if value & 0xFFFF == 0 or value <= 0xFFFF:
        return 1
    return 2


def assemble(text):
    lines = []
    labels = {}
    pc = 0
    # pass 1: labels and sizes
    for lineno, raw in enumerate(text.splitlines(), 1):
        line = raw.split("#", 1)[0].strip()
        while True:
            m = re.match(r"^([A-Za-z_][\w.]*):\s*(.*)$", line)
            if not m:
                break
            labels[m.group(1)] = pc
            line = m.group(2).strip()
        if not line:
            continue
        parts = line.split(None, 1)
        mnem = parts[0].lower()
        args = [a.strip() for a in parts[1].split(",")] if len(parts) > 1 else []
        for m2, a2 in expand(mnem, args):
            size = 1
            if m2 == "li":
                try:
                    size = li_words(num(a2[1]))
                except AsmError:
                    size = 2      # label: always use lui/ori
            lines.append((lineno, raw, m2, a2, pc))
            pc += 4 * size
    # pass 2: encode
    words = []
    for lineno, raw, mnem, args, pc in lines:
        try:
            words.extend(encode(mnem, args, pc, labels))
        except (AsmError, IndexError) as e:
            raise AsmError(f"line {lineno}: {raw.strip()}: {e}")
    return words


def encode(mnem, a, pc, labels):
    if mnem in R3:
        return [r_type(reg(a[1]), reg(a[2]), reg(a[0]), 0, R3[mnem])]
    if mnem in SHIFT_IMM:   # sll rd, rt, sa
        fn, rs = SHIFT_IMM[mnem]
        return [r_type(rs, reg(a[1]), reg(a[0]), num(a[2]) & 31, fn)]
    if mnem in SHIFT_VAR:   # sllv rd, rt, rs
        fn, sa = SHIFT_VAR[mnem]
        return [r_type(reg(a[2]), reg(a[1]), reg(a[0]), sa, fn)]
    if mnem in SEXT:        # seb rd, rt
        return [r_type(0, reg(a[1]), reg(a[0]), SEXT[mnem], 0x20, op=0x1F)]
    if mnem in MULDIV:
        return [r_type(reg(a[0]), reg(a[1]), 0, 0, MULDIV[mnem])]
    if mnem in SPECIAL2:
        return [r_type(reg(a[0]), reg(a[1]), 0, 0, SPECIAL2[mnem], op=0x1C)]
    if mnem == "mul":
        return [r_type(reg(a[1]), reg(a[2]), reg(a[0]), 0, 0x02, op=0x1C)]
    if mnem in ("mfhi", "mflo"):
        return [r_type(0, 0, reg(a[0]), 0, 0x10 if mnem == "mfhi" else 0x12)]
    if mnem in ("mthi", "mtlo"):
        return [r_type(reg(a[0]), 0, 0, 0, 0x11 if mnem == "mthi" else 0x13)]
    if mnem == "jr":
        return [r_type(reg(a[0]), 0, 0, 0, 0x08)]
    if mnem == "break":
        return [0x0000000D]
    if mnem in IMM_ARITH:
        return [i_type(IMM_ARITH[mnem], reg(a[1]), reg(a[0]), num(a[2], labels))]
    if mnem == "lui":
        return [i_type(0x0F, 0, reg(a[0]), num(a[1], labels))]
    if mnem == "li":
        rt = reg(a[0])
        v = num(a[1], labels) & 0xFFFFFFFF
        label = a[1].strip() in labels
        sval = v - (1 << 32) if v & 0x80000000 else v
        if not label and -32768 <= sval <= 32767:
            return [i_type(0x09, 0, rt, sval)]
        if not label and v <= 0xFFFF:
            return [i_type(0x0D, 0, rt, v)]
        if not label and v & 0xFFFF == 0:
            return [i_type(0x0F, 0, rt, v >> 16)]
        return [i_type(0x0F, 0, rt, v >> 16), i_type(0x0D, rt, rt, v & 0xFFFF)]
    if mnem in MEM:
        m = re.match(r"^(.*)\((\$\w+)\)$", a[1].replace(" ", ""))
        if not m:
            raise AsmError("expected offset($reg)")
        off = num(m.group(1) or "0", labels)
        return [i_type(MEM[mnem], reg(m.group(2)), reg(a[0]), off)]
    if mnem in ("beq", "bne"):
        off = (num(a[2], labels) - (pc + 4)) >> 2
        return [i_type(0x04 if mnem == "beq" else 0x05, reg(a[0]), reg(a[1]), off)]
    if mnem in ("blez", "bgtz", "bltz", "bgez"):
        off = (num(a[1], labels) - (pc + 4)) >> 2
        op, rt = {"blez": (0x06, 0), "bgtz": (0x07, 0), "bltz": (0x01, 0), "bgez": (0x01, 1)}[mnem]
        return [i_type(op, reg(a[0]), rt, off)]
    if mnem in ("j", "jal"):
        target = num(a[0], labels)
        return [((0x02 if mnem == "j" else 0x03) << 26) | ((target >> 2) & 0x3FFFFFF)]
    raise AsmError(f"unknown instruction {mnem!r}")


def main():
    if len(sys.argv) != 3:
        print(__doc__)
        sys.exit(1)
    with open(sys.argv[1]) as f:
        words = assemble(f.read())
    with open(sys.argv[2], "w") as f:
        for w in words:
            f.write(f"{w:08x}\n")
    print(f"{sys.argv[1]}: {len(words)} words -> {sys.argv[2]}")


if __name__ == "__main__":
    main()
