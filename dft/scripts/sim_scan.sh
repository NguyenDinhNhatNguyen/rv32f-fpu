#!/usr/bin/env bash
# Scan-chain test with Icarus Verilog on the host: post-scan netlist + sky130 functional cell models.
# CELLS defaults to the ciel PDK that pd/ fetches (cd ../pd && ./run.sh pdk); override with CELLS=<dir>.
set -euo pipefail
cd "$(dirname "$0")/.."
CELLS=${CELLS:-../pd/build/pdk/sky130A/libs.ref/sky130_fd_sc_hd/verilog}
mkdir -p build/cells reports
# The ciel PDK files are symlinks that native Windows iverilog cannot open: copy their contents.
for f in primitives.v sky130_fd_sc_hd.v; do cat "$CELLS/$f" > build/cells/$f; done
CELLS=build/cells
iverilog -g2012 -DFUNCTIONAL -DUNIT_DELAY=#1 -o build/tb_scan.vvp \
  "$CELLS/primitives.v" "$CELLS/sky130_fd_sc_hd.v" build/fpu_scan.v tb/tb_scan_chain.sv
vvp -n build/tb_scan.vvp | tee reports/sim_scan_chain.log
vvp -n build/tb_scan.vvp +inject_error | tee reports/sim_scan_chain_inject.log
grep -q "SCAN CHAIN TEST PASS" reports/sim_scan_chain.log
grep -q "SCAN CHAIN TEST FAIL" reports/sim_scan_chain_inject.log  # the checker must catch the flipped bit
echo "sim_scan: PASS, and the injected error was caught"
