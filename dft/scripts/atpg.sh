#!/usr/bin/env bash
# Stuck-at ATPG, full-scan view (runs inside ghcr.io/aucohl/fault, which also ships nl2bench and quaigh).
#   1. fault cut: every scan flop becomes a pseudo input (Q) and a pseudo output (D).
#   2. nl2bench: cut netlist -> .bench (AND/NOT network), scan_enable_0 tied to 0.
#   3. quaigh atpg: random patterns, then SAT for the rest, then compression. Prints the coverage.
# `fault atpg` is optional (FAULT_ATPG=1): with its defaults (-v 100 -r 50 -m 80, no ceiling) it ran over
# 2 hours on this netlist without finishing. Do not pass -m 0: fault 0.11.1 stops with SIGILL (exit 132).
set -uo pipefail
cd /work
B=build/atpg
mkdir -p $B reports
fault --version > reports/atpg_tools.txt
quaigh --version >> reports/atpg_tools.txt

fault cut -s scripts/sky130_fault.yml --clock clk_i --reset rst_ni --reset-active-low \
  --bypassing scan_enable_0=0 -o $B/fpu_cut.v build/fpu_scan.v > $B/cut.log 2>&1 || { cat $B/cut.log; exit 1; }
nl2bench -l build/synth.lib -b scan_enable_0=0 -o $B/fpu_cut.bench $B/fpu_cut.v > $B/nl2bench.log 2>&1 \
  || { cat $B/nl2bench.log; exit 1; }
quaigh show $B/fpu_cut.bench > reports/atpg_network.txt
# Progress bars use \r; keep only the summary lines in the report.
quaigh atpg $B/fpu_cut.bench -o $B/fpu_cut.test > $B/quaigh.log 2>&1 || { tail -5 $B/quaigh.log; exit 1; }
# The last summary line shares a line with a progress bar, so extract the summaries by pattern.
tr '\r' '\n' < $B/quaigh.log | grep -a -o -E '(Analyzing|Generated|Kept) [^|]*(faults|coverage\))' | tee reports/atpg_quaigh.log

if [ "${FAULT_ATPG:-0}" = 1 ]; then
  { echo '`define FUNCTIONAL'; echo '`define UNIT_DELAY #1'; cat build/cells/primitives.v build/cells/sky130_fd_sc_hd.v; } > $B/cells.v
  fault atpg -c $B/cells.v --clock clk_i --reset rst_ni --reset-active-low --bypassing scan_enable_0=0 \
    -o $B/fpu.tv.json $B/fpu_cut.v > $B/fault_atpg.log 2>&1
  echo "fault atpg exit code: $?" | tee reports/atpg_fault.log
fi
