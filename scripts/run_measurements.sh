#!/usr/bin/env bash
# Run every measurement that this environment can execute and save raw logs.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
mkdir -p results
{
  echo "date_utc $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "verilator $(verilator --version)"
  echo "yosys $(yosys -V)"
  echo "gcc $(riscv64-unknown-elf-gcc --version | head -1)"
} > results/toolchain.txt

make -s sim
make -s isa > results/isa_tests.txt 2>&1
make -s nna > results/nna_smoke.txt 2>&1
make -s hello > results/hello.txt 2>&1
make -s dhry > results/dhry_lite.txt 2>&1
python3 python/iss.py build/hello.bin > results/iss_hello.txt 2>&1
cat results/isa_tests.txt results/nna_smoke.txt results/hello.txt results/dhry_lite.txt results/iss_hello.txt

if [[ -f sw/generated/mnist_model.h ]]; then
  make -s mnist > results/mnist_rtl.txt 2>&1
  cat results/mnist_rtl.txt
  cp sw/generated/quant_meta.txt results/mnist_quant_meta.txt
else
  echo "MNIST model not generated; run make mnist-train" | tee results/mnist_rtl.txt
fi

bash scripts/synth_yosys.sh results/yosys_generic.txt
bash scripts/synth_fpga.sh ecp5 || true
bash scripts/synth_fpga.sh ice40 || true

echo "board_timing_power not measured" > results/board_not_measured.txt
echo "measurements complete"
