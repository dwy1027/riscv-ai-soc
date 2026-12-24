#!/usr/bin/env python3
"""Minimal RV32IM instruction-set simulator for co-simulation of bare-metal images."""
from __future__ import annotations

import argparse
import struct
from pathlib import Path


class ISS:
    def __init__(self, image: bytes, mem_size: int = 128 * 1024) -> None:
        self.mem = bytearray(mem_size)
        self.mem[: len(image)] = image
        self.x = [0] * 32
        self.pc = 0
        self.uart = []
        self.tohost = 0
        self.cycles = 0

    def r(self, i: int) -> int:
        return 0 if i == 0 else self.x[i] & 0xFFFFFFFF

    def w(self, i: int, v: int) -> None:
        if i:
            self.x[i] = v & 0xFFFFFFFF

    def load(self, addr: int, size: int, signed: bool) -> int:
        if addr == 0x10000004:
            return 1
        if addr == 0x10002000:
            return self.tohost
        if 0x20000000 <= addr < 0x20000100:
            return 0
        raw = int.from_bytes(self.mem[addr : addr + size], "little")
        if signed and raw & (1 << (size * 8 - 1)):
            raw -= 1 << (size * 8)
        return raw & 0xFFFFFFFF

    def store(self, addr: int, size: int, val: int) -> None:
        if addr == 0x10000000:
            self.uart.append(val & 0xFF)
            return
        if addr == 0x10002000:
            self.tohost = val & 0xFFFFFFFF
            return
        self.mem[addr : addr + size] = (val & ((1 << (size * 8)) - 1)).to_bytes(size, "little")

    def step(self) -> None:
        instr = int.from_bytes(self.mem[self.pc : self.pc + 4], "little")
        op = instr & 0x7F
        rd = (instr >> 7) & 0x1F
        f3 = (instr >> 12) & 7
        rs1 = (instr >> 15) & 0x1F
        rs2 = (instr >> 20) & 0x1F
        f7 = (instr >> 25) & 0x7F
        imm_i = instr >> 20
        if imm_i & 0x800:
            imm_i -= 0x1000
        imm_s = ((instr >> 25) << 5) | ((instr >> 7) & 0x1F)
        if imm_s & 0x800:
            imm_s -= 0x1000
        imm_b = ((instr >> 31) << 12) | (((instr >> 7) & 1) << 11) | (((instr >> 25) & 0x3F) << 5) | (((instr >> 8) & 0xF) << 1)
        if imm_b & 0x1000:
            imm_b -= 0x2000
        imm_u = instr & 0xFFFFF000
        imm_j = ((instr >> 31) << 20) | (((instr >> 12) & 0xFF) << 12) | (((instr >> 20) & 1) << 11) | (((instr >> 21) & 0x3FF) << 1)
        if imm_j & 0x100000:
            imm_j -= 0x200000

        pc_next = (self.pc + 4) & 0xFFFFFFFF
        a = self.r(rs1)
        b = self.r(rs2)

        def s32(x: int) -> int:
            x &= 0xFFFFFFFF
            return x - 0x100000000 if x & 0x80000000 else x

        if op == 0x37:
            self.w(rd, imm_u)
        elif op == 0x17:
            self.w(rd, self.pc + imm_u)
        elif op == 0x6F:
            self.w(rd, self.pc + 4)
            pc_next = (self.pc + imm_j) & 0xFFFFFFFF
        elif op == 0x67:
            self.w(rd, self.pc + 4)
            pc_next = (a + imm_i) & 0xFFFFFFFE
        elif op == 0x63:
            take = False
            if f3 == 0:
                take = a == b
            elif f3 == 1:
                take = a != b
            elif f3 == 4:
                take = s32(a) < s32(b)
            elif f3 == 5:
                take = s32(a) >= s32(b)
            elif f3 == 6:
                take = a < b
            elif f3 == 7:
                take = a >= b
            if take:
                pc_next = (self.pc + imm_b) & 0xFFFFFFFF
        elif op == 0x03:
            addr = (a + imm_i) & 0xFFFFFFFF
            size = 1 << (f3 & 3)
            signed = f3 in (0, 1)
            self.w(rd, self.load(addr, size if f3 != 2 else 4, signed if f3 != 2 else False))
            if f3 == 2:
                self.w(rd, self.load(addr, 4, False))
            elif f3 == 4:
                self.w(rd, self.load(addr, 1, False))
            elif f3 == 5:
                self.w(rd, self.load(addr, 2, False))
            elif f3 == 0:
                self.w(rd, self.load(addr, 1, True))
            elif f3 == 1:
                self.w(rd, self.load(addr, 2, True))
        elif op == 0x23:
            addr = (a + imm_s) & 0xFFFFFFFF
            if f3 == 0:
                self.store(addr, 1, b)
            elif f3 == 1:
                self.store(addr, 2, b)
            else:
                self.store(addr, 4, b)
        elif op == 0x13:
            if f3 == 0:
                self.w(rd, a + imm_i)
            elif f3 == 2:
                self.w(rd, 1 if s32(a) < imm_i else 0)
            elif f3 == 3:
                self.w(rd, 1 if a < (imm_i & 0xFFFFFFFF) else 0)
            elif f3 == 4:
                self.w(rd, a ^ imm_i)
            elif f3 == 6:
                self.w(rd, a | imm_i)
            elif f3 == 7:
                self.w(rd, a & imm_i)
            elif f3 == 1:
                self.w(rd, a << (imm_i & 31))
            elif f3 == 5:
                sh = imm_i & 31
                self.w(rd, (s32(a) >> sh) if f7 == 0x20 else (a >> sh))
        elif op == 0x33:
            if f7 == 1:
                sa, sb = s32(a), s32(b)
                if f3 == 0:
                    self.w(rd, sa * sb)
                elif f3 == 1:
                    self.w(rd, (sa * sb) >> 32)
                elif f3 == 2:
                    self.w(rd, (sa * b) >> 32)
                elif f3 == 3:
                    self.w(rd, (a * b) >> 32)
                elif f3 == 4:
                    if b == 0:
                        self.w(rd, 0xFFFFFFFF)
                    elif sa == -0x80000000 and sb == -1:
                        self.w(rd, 0x80000000)
                    else:
                        self.w(rd, int(sa / sb) if (sa < 0) == (sb < 0) or sa % sb == 0 else int(sa / sb))
                        # Python trunc toward -inf for //; RISC-V trunc toward 0
                        q = abs(sa) // abs(sb)
                        if (sa < 0) ^ (sb < 0):
                            q = -q
                        self.w(rd, q)
                elif f3 == 5:
                    self.w(rd, 0xFFFFFFFF if b == 0 else a // b)
                elif f3 == 6:
                    if b == 0:
                        self.w(rd, a)
                    elif sa == -0x80000000 and sb == -1:
                        self.w(rd, 0)
                    else:
                        q = abs(sa) // abs(sb)
                        if (sa < 0) ^ (sb < 0):
                            q = -q
                        self.w(rd, sa - q * sb)
                elif f3 == 7:
                    self.w(rd, a if b == 0 else a % b)
            else:
                if f3 == 0:
                    self.w(rd, a - b if f7 == 0x20 else a + b)
                elif f3 == 1:
                    self.w(rd, a << (b & 31))
                elif f3 == 2:
                    self.w(rd, 1 if s32(a) < s32(b) else 0)
                elif f3 == 3:
                    self.w(rd, 1 if a < b else 0)
                elif f3 == 4:
                    self.w(rd, a ^ b)
                elif f3 == 5:
                    self.w(rd, (s32(a) >> (b & 31)) if f7 == 0x20 else (a >> (b & 31)))
                elif f3 == 6:
                    self.w(rd, a | b)
                elif f3 == 7:
                    self.w(rd, a & b)
        elif op == 0x0F:
            pass
        elif op == 0x73:
            # CSR / ecall ignored for co-sim of user programs that poll MMIO
            if f3 != 0:
                self.w(rd, self.cycles)
        else:
            raise RuntimeError(f"illegal instruction {instr:08x} at {self.pc:08x}")

        self.pc = pc_next
        self.cycles += 1
        self.x[0] = 0

    def run(self, max_steps: int = 5_000_000) -> None:
        for _ in range(max_steps):
            if self.tohost:
                return
            self.step()
        raise TimeoutError("ISS timeout")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("bin")
    ap.add_argument("--max-steps", type=int, default=5_000_000)
    args = ap.parse_args()
    iss = ISS(Path(args.bin).read_bytes())
    iss.run(args.max_steps)
    text = bytes(iss.uart).decode("latin1")
    print(text, end="")
    print(f"ISS_STEPS {iss.cycles} TOHOST 0x{iss.tohost:08x}")


if __name__ == "__main__":
    main()
