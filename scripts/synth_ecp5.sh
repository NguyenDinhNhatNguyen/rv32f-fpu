#!/usr/bin/env bash
# Place and route for a Lattice ECP5-25F (speed grade 6) with Yosys and nextpnr, three seeds.
# The design is out of context: every port is registered in fabric and has no pin constraint.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/synth
yosys -q -l build/synth/yosys.log -p "read_verilog -sv rtl/fpu_pkg.sv rtl/fpu_classify.sv rtl/fpu_direct.sv rtl/fpu_fma_special.sv \
  rtl/fpu_norm_ctrl.sv rtl/fpu_norm_shift.sv rtl/fpu_divsqrt.sv rtl/rv32f_fpu.sv scripts/synth_wrap.sv; \
  synth_ecp5 -top synth_wrap -json build/synth/fpu.json"
for s in 1 2 3; do
  nextpnr-ecp5 --25k --package CABGA381 --speed 6 --freq 100 --timing-allow-fail --seed $s \
    --json build/synth/fpu.json --lpf-allow-unconstrained > build/synth/pnr_$s.log 2>&1 &
done
wait
for s in 1 2 3; do
  echo "seed $s: $(grep 'Max frequency' build/synth/pnr_$s.log | tail -1 | sed 's/.*: //')"
done
grep -A40 'Device utilisation' build/synth/pnr_1.log | grep -E 'TRELLIS_(FF|COMB)|MULT18X18D|DP16KD' | sed 's/^Info: *//'
