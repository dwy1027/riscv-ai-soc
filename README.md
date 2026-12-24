# RISC-V AI SoC

A small RV32IM system-on-chip with an int8 neural-network accelerator. The core is a 5-stage pipeline with hazard detection, forwarding, and branch handling. The accelerator has an 8-lane MAC array, scratchpads, and DMA, and it is controlled from memory-mapped registers or custom RISC-V instructions.

This repository is a learning and engineering project. It is meant to be simulated with Verilator. An FPGA flow is optional. No board is required.

## Motivation

Integer inference on a microcontroller-class hart is dominated by multiply-accumulate loops. A tightly coupled int8 engine can take those loops off the core while the rest of the program still runs as ordinary RISC-V code. This project builds that stack from the ISA up: pipeline, bus, runtime, quantized model, and measurement.

## Architecture

```
                 +------------------+
  reset, clk --> |   RV32IM core    |
                 | IF ID EX MEM WB  |
                 +--+-----+------+--+
                    |     |      |
           instr    |     | AXI4-Lite master
                    |     v
                    |  +------------------+
                    |  | AXI4-Lite xbar   |
                    |  +--+---+---+---+---+
                    |     |   |   |   |
                    v     v   v   v   v
                 +--------+ +----+ +-----+ +------+ +-----+
                 |  SRAM  | |UART| |timer| |tohost| | NNA |
                 |128 KiB | +----+ +-----+ +------+ |MAC  |
                 +--------+                          |DMA  |
                       ^                             +--+--+
                       |  DMA port                      |
                       +--------------------------------+
```

Memory map:

| Address | Block |
| --- | --- |
| `0x0000_0000` | On-chip SRAM, 128 KiB |
| `0x1000_0000` | UART TX |
| `0x1000_1000` | Machine timer |
| `0x1000_2000` | Simulation tohost |
| `0x2000_0000` | NN accelerator registers |

The core implements RV32IM, Zicsr, and a minimal machine mode (`mstatus`, `mie`, `mtvec`, `mepc`, `mcause`, `mtval`, `mip`, `mcycle`, `minstret`, `misa`). Custom instructions live in the custom-0 and custom-1 opcode spaces. Encodings and GNU `as` `.insn` macros are in [docs/custom_isa.md](docs/custom_isa.md).

### Accelerator

- 8 parallel int8 MACs, int32 accumulation
- Scratchpads for A, B, and C
- DMA between SRAM and the scratchpads
- Commands: GEMM, requantize, ReLU, DMA in, DMA out
- K is tiled so a 784-wide MNIST layer fits in the scratchpads

GEMM computes `C[M,N] = A[M,K] * B[K,N]` with `A` and `B` int8 and `C` int32. Requantize applies bias, a fixed-point scale and shift, zero point, saturation, and optional ReLU.

## Repository layout

```
rtl/core/     RV32IM pipeline
rtl/soc/      SRAM, UART, timer, AXI4-Lite fabric, SoC top
rtl/accel/    int8 accelerator
sw/runtime/   crt0, linker script, UART printf
sw/lib/       accelerator driver and software GEMM
sw/apps/      hello, MNIST inference, cycle benchmark
sw/tests/     ISA tests
python/       golden model, MNIST training, ISS
tb/           Verilator testbench
scripts/      download, synthesis, measurement
results/      raw logs from the commands that were run
```

Datasets and generated model headers are not committed. `make mnist-train` recreates them.

## Build, run, and test

Required tools: `riscv64-unknown-elf-gcc`, Verilator, Yosys, Python 3. MNIST training also needs PyTorch and NumPy.

```bash
make test          # ISA tests, accelerator smoke test, hello, ISS co-sim
make isa
make nna
make dhry
make mnist-train   # downloads MNIST, trains, exports int8 arrays
make mnist         # RTL inference, accelerator vs software
make synth         # generic Yosys estimate
make synth-fpga    # optional iCE40 / ECP5 estimate
```

`scripts/run_measurements.sh` reruns the measured flows and writes `results/`.

## Results

Every number below comes from a command run in this environment. Raw output is in `results/`.

| Measurement | Result | Log |
| --- | --- | --- |
| ISA test program | passed | `results/isa_tests.txt` |
| Accelerator smoke test | passed, last GEMM 48 accelerator cycles | `results/nna_smoke.txt` |
| Hello program | `hello from rv32im soc`, 831 SoC cycles | `results/hello.txt` |
| Python ISS co-sim of hello | same UART text, tohost 1 | `results/iss_hello.txt` |
| Dhrystone-style kernel | 2000 iterations, 29029 cycles | `results/dhry_lite.txt` |
| MNIST float test accuracy | 0.9612 | `results/mnist_quant_meta.txt` |
| MNIST int8 golden accuracy | 0.9612 (9612 / 10000) | `results/mnist_quant_meta.txt` |
| RTL subset, 20 test images | 19 / 20 correct, predictions match the golden model | `results/mnist_rtl.txt` |
| RTL cycles, 20 images, software | 15419987 | `results/mnist_rtl.txt` |
| RTL cycles, 20 images, accelerator | 1197974 | `results/mnist_rtl.txt` |
| Yosys generic, RV32IM core | 28355 cells | `results/yosys_core.txt` |
| Yosys generic, SoC | 296134 cells | `results/yosys_generic.txt` |
| ECP5-25k nextpnr | does not fit: TRELLIS_COMB 91896/24288 | `results/fpga_ecp5/nextpnr_summary.txt` |

The SoC synthesis used reduced memories (`SRAM_BYTES=4096`, scratchpads 256 / 256 / 64) because Yosys 0.33 maps these arrays to flip-flops. The simulation build keeps the full 128 KiB SRAM and the full scratchpads.

ECP5-25k place-and-route of the reduced SoC did not fit. Yosys `synth_ecp5` reported 73994 `LUT4`, 9594 `TRELLIS_FF`, and 31 `MULT18X18D`. nextpnr-ecp5 reported `TRELLIS_COMB` 91896 / 24288 (378%) and `MULT18X18D` 31 / 28 (110%), then failed placement. Logs: `results/fpga_ecp5/yosys.txt`, `results/fpga_ecp5/nextpnr_summary.txt`.

iCE40 synthesis was started and stopped before Yosys finished; no completed iCE40 cell count is reported. See `results/fpga_ice40/status.txt`. Board-level timing and power were not measured (`results/board_not_measured.txt`). The FPGA scripts remain available for the owner to rerun.

## Limitations

- No caches, MMU, compressed instructions, or atomics.
- Instruction fetch uses a combinational SRAM read. That is convenient in simulation and is not a board-ready BRAM wrapper.
- The Python ISS covers the integer programs used for co-simulation. It is not a full privileged model and it does not execute the custom accelerator instructions.
- Official `riscv-tests` images expect a different reset and tohost environment. The ISA checks here are a self-written suite run on this SoC.
- CoreMark was not run. The cycle benchmark is a small Dhrystone-style integer kernel.
- MNIST RTL simulation runs 20 test images, not the full 10000. Full-set accuracy is the golden int8 model.
- Board-level timing and power were not measured.

## Tech Stack

- SystemVerilog RTL, Verilator
- RV32IM bare-metal C and GNU assembler
- AXI4-Lite interconnect
- PyTorch training and int8 export
- Yosys, with optional nextpnr for iCE40 or ECP5
- GitHub Actions on Ubuntu

## References

- RISC-V International, *The RISC-V Instruction Set Manual, Volume I: Unprivileged Architecture*. https://docs.riscv.org/reference/isa/_attachments/riscv-unprivileged.pdf
- RISC-V International, *The RISC-V Instruction Set Manual, Volume II: Privileged Architecture*. https://docs.riscv.org/reference/isa/_attachments/riscv-privileged.pdf
- David A. Patterson and John L. Hennessy, *Computer Organization and Design RISC-V Edition: The Hardware/Software Interface*, Morgan Kaufmann.
- Clifford Wolf, PicoRV32. https://github.com/YosysHQ/picorv32
- SpinalHDL, VexRiscv. https://github.com/SpinalHDL/VexRiscv
- lowRISC, Ibex. https://github.com/lowRISC/ibex
- Hasan Genc, Seah Kim, Alon Amid, Ameer Haj-Ali, Vighnesh Iyer, Pranav Prakash, Jerry Zhao, Daniel Grubb, Harrison Liew, Howard Mao, Albert Ou, Colin Schmidt, Samuel Steffl, John Wright, Ion Stoica, Jonathan Ragan-Kelley, Krste Asanovic, Borivoje Nikolic, Yakun Sophia Shao, "Gemmini: Enabling Systematic Deep-Learning Architecture Evaluation via Full-Stack Integration," DAC 2021. https://doi.org/10.1109/DAC18074.2021.9586216
- RISC-V Software, riscv-tests. https://github.com/riscv-software-src/riscv-tests
- Benoit Jacob, Skirmantas Kligys, Bo Chen, Menglong Zhu, Matthew Tang, Andrew Howard, Hartwig Adam, Dmitry Kalenichenko, "Quantization and Training of Neural Networks for Efficient Integer-Arithmetic-Only Inference," CVPR 2018. https://arxiv.org/abs/1712.05877

PicoRV32, VexRiscv, and Ibex are references only. This RTL was written for this repository.

## License

MIT. See [LICENSE](LICENSE).
