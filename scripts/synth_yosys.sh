#!/usr/bin/env bash
# Generic Yosys synthesis of the SoC. SRAM is reduced so the memory array
# does not dominate the generic cell count; the core and accelerator stay intact.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$ROOT/results/yosys_generic.txt}"
mkdir -p "$(dirname "$OUT")"
cd "$ROOT"
YS="$(mktemp)"
cat > "$YS" <<'EOF'
read_verilog -sv -DSYNTHESIS -Irtl/include rtl/core/regfile.sv rtl/core/alu.sv rtl/core/muldiv.sv rtl/core/csr_file.sv rtl/core/rv32im_core.sv rtl/soc/sram.sv rtl/soc/uart.sv rtl/soc/timer.sv rtl/soc/tohost.sv rtl/soc/axil_interconnect.sv rtl/soc/axil_cpu_adapter.sv rtl/soc/axil_periph_slave.sv rtl/accel/nna_top.sv rtl/soc/soc_top.sv
chparam -set SRAM_BYTES 4096 -set SPAD_A_BYTES 256 -set SPAD_B_BYTES 256 -set SPAD_C_WORDS 64 soc_top
hierarchy -top soc_top
synth -top soc_top
stat
EOF
yosys -s "$YS" > "$OUT" 2>&1
rm -f "$YS"
echo "wrote $OUT"
tail -n 30 "$OUT"
