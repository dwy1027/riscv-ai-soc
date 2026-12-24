#!/usr/bin/env bash
# Optional FPGA estimate. Requires nextpnr-ice40 or nextpnr-ecp5.
# Board timing and power are not measured.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET="${1:-ecp5}"
OUTDIR="$ROOT/results/fpga_$TARGET"
mkdir -p "$OUTDIR"
cd "$ROOT"
YS="$OUTDIR/synth.ys"

RTL="rtl/core/regfile.sv rtl/core/alu.sv rtl/core/muldiv.sv rtl/core/csr_file.sv rtl/core/rv32im_core.sv rtl/soc/sram.sv rtl/soc/uart.sv rtl/soc/timer.sv rtl/soc/tohost.sv rtl/soc/axil_interconnect.sv rtl/soc/axil_cpu_adapter.sv rtl/soc/axil_periph_slave.sv rtl/accel/nna_top.sv rtl/soc/soc_top.sv"

if [[ "$TARGET" == "ice40" ]]; then
  cat > "$YS" <<EOF
read_verilog -sv -DSYNTHESIS -Irtl/include $RTL
chparam -set SRAM_BYTES 4096 -set SPAD_A_BYTES 256 -set SPAD_B_BYTES 256 -set SPAD_C_WORDS 64 soc_top
hierarchy -top soc_top
synth_ice40 -top soc_top -json $OUTDIR/soc.json
stat
EOF
  yosys -s "$YS" > "$OUTDIR/yosys.txt" 2>&1 || true
  if command -v nextpnr-ice40 >/dev/null && [[ -f "$OUTDIR/soc.json" ]]; then
    nextpnr-ice40 --hx8k --package ct256 --json "$OUTDIR/soc.json" --asc "$OUTDIR/soc.asc" \
      > "$OUTDIR/nextpnr.txt" 2>&1 || true
  fi
elif [[ "$TARGET" == "ecp5" ]]; then
  cat > "$YS" <<EOF
read_verilog -sv -DSYNTHESIS -Irtl/include $RTL
chparam -set SRAM_BYTES 4096 -set SPAD_A_BYTES 256 -set SPAD_B_BYTES 256 -set SPAD_C_WORDS 64 soc_top
hierarchy -top soc_top
synth_ecp5 -top soc_top -json $OUTDIR/soc.json
stat
EOF
  yosys -s "$YS" > "$OUTDIR/yosys.txt" 2>&1 || true
  if command -v nextpnr-ecp5 >/dev/null && [[ -f "$OUTDIR/soc.json" ]]; then
    nextpnr-ecp5 --25k --package CABGA381 --json "$OUTDIR/soc.json" --textcfg "$OUTDIR/soc.config" \
      > "$OUTDIR/nextpnr.txt" 2>&1 || true
  fi
else
  echo "usage: $0 [ice40|ecp5]" >&2
  exit 2
fi
echo "FPGA flow outputs in $OUTDIR"
echo "Board-level timing/power: not measured"
