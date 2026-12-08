#!/usr/bin/env python3
"""Instruction-at-a-time reference model (golden model) for the processor.

Instruction set: the class list in "MIPS Commands 10-29-17.xlsx".
Same semantics as the pipeline: no branch delay slot, add/sub don't trap,
jump target is instr[25:0] << 2 sign-extended, little-endian byte memory.
"""
M32 = 0xFFFFFFFF


def s32(x):
    x &= M32
    return x - (1 << 32) if x & 0x80000000 else x


def sext16(x):
    x &= 0xFFFF
    return x - 0x10000 if x & 0x8000 else x


def run(words, max_steps=100000, mem_words=1024):
    imem = list(words) + [0] * (1024 - len(words))
    r = [0] * 32
    hi = lo = 0
    mem = [0] * mem_words
    pc = 0
    steps = 0

    def load(addr, size, signed):
        w = mem[(addr >> 2) % mem_words] >> (8 * (addr & 3))
        if size == 4:
            return w & M32
        v = w & ((1 << (8 * size)) - 1)
        if signed and v >> (8 * size - 1):
            v -= 1 << (8 * size)
        return v & M32

    def store(addr, size, val):
        i = (addr >> 2) % mem_words
        if size == 4:
            mem[i] = val & M32
            return
        sh = 8 * (addr & 3) if size == 1 else (16 if addr & 2 else 0)
        mask = ((1 << (8 * size)) - 1) << sh
        mem[i] = (mem[i] & ~mask & M32) | ((val << sh) & mask)

    while steps < max_steps:
        ins = imem[(pc >> 2) % 1024]
        steps += 1
        op, rs, rt, rd = ins >> 26, (ins >> 21) & 31, (ins >> 16) & 31, (ins >> 11) & 31
        sh, fn, imm = (ins >> 6) & 31, ins & 63, ins & 0xFFFF
        A, B = r[rs], r[rt]
        npc = (pc + 4) & M32
        wr = None  # (reg, value)
        if op == 0:
            if fn == 0x0D:
                break
            elif fn == 0x00 and rs == 0: wr = (rd, B << sh)
            elif fn == 0x02 and rs == 1: wr = (rd, ((B >> sh) | (B << (32 - sh))) if sh else B)
            elif fn == 0x02 and rs == 0: wr = (rd, B >> sh)
            elif fn == 0x03: wr = (rd, s32(B) >> sh)
            elif fn == 0x04: wr = (rd, B << (A & 31))
            elif fn == 0x06 and sh == 1:
                n = A & 31
                wr = (rd, ((B >> n) | (B << (32 - n))) if n else B)
            elif fn == 0x06 and sh == 0: wr = (rd, B >> (A & 31))
            elif fn == 0x07: wr = (rd, s32(B) >> (A & 31))
            elif fn == 0x08: npc = A
            elif fn == 0x0A:
                if B == 0: wr = (rd, A)
            elif fn == 0x0B:
                if B != 0: wr = (rd, A)
            elif fn == 0x10: wr = (rd, hi)
            elif fn == 0x11: hi = A
            elif fn == 0x12: wr = (rd, lo)
            elif fn == 0x13: lo = A
            elif fn in (0x18, 0x19):
                p = (s32(A) * s32(B)) if fn == 0x18 else (A * B)
                hi, lo = (p >> 32) & M32, p & M32
            elif fn in (0x20, 0x21): wr = (rd, A + B)
            elif fn == 0x22: wr = (rd, A - B)
            elif fn == 0x24: wr = (rd, A & B)
            elif fn == 0x25: wr = (rd, A | B)
            elif fn == 0x26: wr = (rd, A ^ B)
            elif fn == 0x27: wr = (rd, ~(A | B))
            elif fn == 0x2A: wr = (rd, int(s32(A) < s32(B)))
            elif fn == 0x2B: wr = (rd, int(A < B))
            else: raise ValueError(f"illegal funct {fn:#x} at {pc:#x}")
        elif op == 0x1C:
            if fn == 0x02:
                wr = (rd, s32(A) * s32(B))
            elif fn in (0x00, 0x04):
                acc = (hi << 32) | lo
                p = s32(A) * s32(B)
                acc = acc + p if fn == 0 else acc - p
                hi, lo = (acc >> 32) & M32, acc & M32
            else:
                raise ValueError(f"illegal SPECIAL2 funct {fn:#x} at {pc:#x}")
        elif op == 0x1F and fn == 0x20 and sh in (0x10, 0x18):
            if sh == 0x10:
                wr = (rd, (B & 0xFF) - ((B & 0x80) << 1))
            else:
                wr = (rd, sext16(B))
        elif op == 0x01:
            taken = (s32(A) >= 0) if rt == 1 else (s32(A) < 0)
            if taken: npc = (pc + 4 + (sext16(imm) << 2)) & M32
        elif op in (0x02, 0x03):
            t = (ins & 0x3FFFFFF) << 2
            if t & 0x8000000: t |= 0xF0000000
            if op == 0x03: wr = (31, pc + 4)
            npc = t
        elif op in (0x04, 0x05, 0x06, 0x07):
            taken = {4: A == B, 5: A != B, 6: s32(A) <= 0, 7: s32(A) > 0}[op]
            if taken: npc = (pc + 4 + (sext16(imm) << 2)) & M32
        elif op in (0x08, 0x09): wr = (rt, A + sext16(imm))
        elif op == 0x0A: wr = (rt, int(s32(A) < sext16(imm)))
        elif op == 0x0B: wr = (rt, int(A < (sext16(imm) & M32)))
        elif op == 0x0C: wr = (rt, A & imm)
        elif op == 0x0D: wr = (rt, A | imm)
        elif op == 0x0E: wr = (rt, A ^ imm)
        elif op == 0x0F: wr = (rt, imm << 16)
        elif op in (0x20, 0x21, 0x23):
            addr = (A + sext16(imm)) & M32
            size = {0x20: 1, 0x21: 2, 0x23: 4}[op]
            wr = (rt, load(addr, size, True))
        elif op in (0x28, 0x29, 0x2B):
            addr = (A + sext16(imm)) & M32
            store(addr, {0x28: 1, 0x29: 2, 0x2B: 4}[op], B)
        else:
            raise ValueError(f"illegal opcode {op:#x} at {pc:#x}")
        if wr and wr[0] != 0:
            r[wr[0]] = wr[1] & M32
        pc = npc
    else:
        raise RuntimeError("reference model did not reach halt")
    return {"regs": r, "hi": hi, "lo": lo, "mem": mem, "instructions": steps}
