# Custom neural-network instructions

The accelerator register file is reachable from the RV32IM core through the
custom-0 opcode (`0001011`) and the custom-1 opcode (`0101011`). Both windows
use the same R-type encoding so software can be assembled with the stock GNU
assembler `.insn` directive. No toolchain fork is required.

## Encodings

| Instruction | Opcode | funct3 | funct7 | Operands | Effect |
| --- | --- | --- | --- | --- | --- |
| `nn.wr` | custom-0 / custom-1 | 0 | 0 | `rs1`, `rs2` | Write `rs1` to accelerator register `rs2[7:0]` |
| `nn.rd` | custom-0 / custom-1 | 1 | 0 | `rd`, `rs1` | Read accelerator register `rs1[7:0]` into `rd` |
| `nn.go` | custom-0 / custom-1 | 2 | 0 | none | Set `CTRL.GO` |
| `nn.wait` | custom-0 / custom-1 | 3 | 0 | `rd` | Stall until `STATUS.BUSY` is clear, then write `STATUS` to `rd` |

Register offsets match the memory-mapped map at `0x2000_0000` (see the README).

## Assembler macros

```asm
.macro nn_wr rs1, rs2
    .insn r 0x0B, 0, 0, x0, \rs1, \rs2
.endm
.macro nn_rd rd, rs1
    .insn r 0x0B, 1, 0, \rd, \rs1, x0
.endm
.macro nn_go
    .insn r 0x0B, 2, 0, x0, x0, x0
.endm
.macro nn_wait rd
    .insn r 0x0B, 3, 0, \rd, x0, x0
.endm
```

The C driver in `sw/lib/nna.h` emits the same encodings with inline `.insn`
statements.
