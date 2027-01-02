# rv32f-fpu: design for test on sky130hd

Full-scan DFT for this FPU (`../rtl`, unchanged since commit `47aab65`, which the results below were
produced from), using only open tools: a testability lint of the RTL, scan insertion,
test-mode SDC and STA, a functional equivalence check, a scan-chain test in simulation and stuck-at
ATPG. Every number below comes from a file in `reports/`. Anything not run says so.

## DFT status

| Item | Result | Source |
|---|---|---|
| Testability lint (RTL) | 8 of 8 rules pass: 88 flop cells (688 bits), one clock `clk_i`, posedge only, async reset only from pin `rst_ni`, no latches, no loops, no tri-states, no memories | `reports/lint_dft.rpt` |
| Synthesis (sky130_fd_sc_hd, tt) | 9632 cells, 68226.7 um^2; 678 `dfxtp_1`, 9 `dfrtp_1`, 1 `dfstp_2` | `reports/synth_stat.rpt` |
| Scan insertion | 688 of 688 flops replaced by scan cells, 2 chains of 344 bits, ports `scan_enable_0`, `scan_in_0/1`, `scan_out_0/1` | `reports/scan.rpt` |
| Functional equivalence, pre-scan vs post-scan (`scan_enable_0 = 0`) | proven: 35821 `$equiv` cells, 0 unproven | `reports/lec.rpt` |
| Scan-chain test (shift) | PASS: 2064 bits on 2 chains, 0 mismatches | `reports/sim_scan_chain.log` |
| Capture, then shift out | 0 X/Z of 688 bits | `reports/sim_scan_chain.log` |
| Checker self-test (one expected bit flipped) | FAIL as intended, 1 mismatch reported | `reports/sim_scan_chain_inject.log` |
| STA shift mode, 100 ns | setup WNS +79.996 ns, hold WNS +0.093 ns | `reports/sta_shift.rpt` |
| STA capture mode, 20 ns | setup WNS **-0.004 ns** (TNS -0.008 ns), hold WNS +0.093 ns | `reports/sta_capture.rpt` |
| Stuck-at ATPG (full scan) | **97.54 %** (54331 of 55702 faults), 2057 patterns after compression | `reports/atpg_quaigh.log` |
| Transition (at-speed) ATPG | not run | |
| Pattern simulation of the ATPG patterns on the netlist | not run | |
| Compression, OCC | not run (no open tool) | |
| MBIST | not applicable: the design has no memories | `reports/lint_dft.rpt` |
| JTAG / boundary scan | not run | |
| Post-layout (scan reorder, CTS, SDF) | not run | |

## What the numbers mean, and their limits

- **Lint.** `scripts/dft_rules.py` reads the Yosys netlist after `proc` and `flatten` and checks the
  pre-scan rules: every flop has a scan version in the library, every clock pin is the top pin
  `clk_i`, every async set/reset is the top pin `rst_ni`, plus latches, loops, tri-states and
  memories. The 88 flop cells are multi-bit RTL registers (688 bits), which matches the 688 mapped
  flops.
- **Synthesis.** Plain Yosys (`synth`, `dfflibmap`, `abc`), not the ORFS flow. Scan flops are marked
  `dont_use` for synthesis and so are the enable flops (`edfxtp`), so each flop maps to a cell whose
  scan version (`sdfxtp`, `sdfrtp`, `sdfstp`) OpenROAD can swap in.
- **Scan insertion.** OpenROAD `scan_replace` + `execute_dft_plan`, 2 chains. Two chains is my
  choice for a demo, not a tester pin budget. OpenROAD needs a clock in the SDC first, or every flop
  gets `DFT-0005 ... doesn't have a valid clock`. The 10 reset flops sit in the same chains as the
  others; `rst_ni` must stay high during shift (it is a case-analysis constant in `shift.sdc`).
- **Test-mode SDC.** `constraints/shift.sdc` (`scan_enable_0 = 1`, `rst_ni = 1`, 100 ns clock) and
  `constraints/capture.sdc` (`scan_enable_0 = 0`, `rst_ni = 1`, 20 ns). Both periods are assumptions:
  100 ns is a slow tester shift rate, 20 ns is the demo functional period of `constraints/func.sdc`.
  STA is pre-layout: tt corner, ideal clocks, no wires, input and output delays 0.
  - The sky130 Liberty arcs of `sdfxtp` are not conditioned on `SCE`, so `set_case_analysis` does
    not remove the functional D paths in shift mode. The shift setup number therefore also covers
    the functional logic; it passes by a wide margin at 100 ns.
  - Capture at 20 ns misses by 4 ps. The same pre-scan netlist meets 20 ns by +0.063 ns
    (`reports/sta_func_prescan.rpt`), so the scan mux on the critical path costs about 0.067 ns.
    For slow stuck-at capture this does not matter. For at-speed test at 20 ns it would.
  - The hold numbers come from input ports with a 0 input delay and an ideal clock. They say nothing
    about the real hold risk on scan paths, which needs the clock tree (after CTS).
- **Equivalence.** Yosys `equiv_make` / `equiv_simple -seq 2` / `equiv_induct` on both netlists with the
  cells flattened from their Liberty functions. In the post-scan netlist `scan_enable_0` and
  `scan_in_*` are tied to 0 and the scan outputs are left open. Run time was about 13 minutes.
- **Scan-chain test.** `tb/tb_scan_chain.sv` on the post-scan netlist with the sky130 functional cell
  models (`-DFUNCTIONAL -DUNIT_DELAY=#1`), Icarus Verilog. Three patterns per chain (0011 repeating,
  a single 1, seeded random) are shifted through; each bit must come out exactly 344 cycles later.
  Then one capture cycle with the functional inputs at 0, and the shift-out must contain no X.
  The same run with `+inject_error` must fail, which shows the checker is not empty.
- **ATPG.** Full-scan, combinational stuck-at: `fault cut` turns each scan flop into a pseudo input
  and output, `nl2bench` writes the cut netlist as an AND/NOT `.bench` network, `quaigh atpg` runs
  random patterns, then SAT, then compression. The fault list is Quaigh's own on that AND/NOT network
  (218398 possible faults collapsed to 55702), not faults on sky130 cell pins, so the percentage is
  not comparable with a commercial ATPG cell-pin fault coverage. 1371 faults stay undetected; Quaigh
  prints no split between untestable and aborted faults. The 2057 patterns were not simulated on the
  gate netlist.
- **`fault atpg` (Fault 0.11.1).** Not used for the numbers above. With `-m 0` (run only the first
  batch) it stops with "Illegal instruction" (exit code 132); on a 12-bit sky130 test register the
  same command passes with no option, with `-v 10` and with `--ceiling 2000`, and fails with `-m 0`
  and with `-v 10 -m 0`. With its defaults (`-v 100 -r 50 -m 80`, no ceiling) it ran on this netlist
  for more than 2 hours without finishing, and I stopped it. So Fault's own cell-level coverage is
  **not run**. `FAULT_ATPG=1 ./run.sh atpg` starts that run again.

## Reproduce

Needs Docker and, for the chain test, Icarus Verilog on the host. The sky130 Verilog cell models come
from the ciel PDK that `pd/` fetches (`cd ../pd && ./run.sh pdk`); `CELLS=<dir> ./run.sh sim` points
elsewhere. Run from `dft/`: `run.sh` mounts the repository root read-only for `rtl/`.

```bash
./run.sh src lint synth scan sta lec   # ORFS container (about 15 min, LEC is most of it)
./run.sh sim                           # scan-chain test, host Icarus (about 5 min)
./run.sh atpg                          # Fault container: cut, nl2bench, quaigh (about 1 h here, most of it writing the pattern file)
```

| Tool | Version |
|---|---|
| ORFS image | `openroad/orfs@sha256:45734616483ffb8e606bbc278b4597935f4bbca6017db6b3757aa26eb2903935` |
| Yosys | 0.68 |
| OpenROAD | 26Q4-4490-g51b519df38 |
| Fault image | `ghcr.io/aucohl/fault@sha256:8fa2d2b4206cb560d9266bff6512e623c15ebbfe361cc559a8e080ffdb6a1bef` |
| Fault / Quaigh | 0.11.1 / 0.0.6 |
| Icarus Verilog | 12.0 (devel) s20150603-1539-g2693dd32b |

## Files

| Path | Purpose |
|---|---|
| `Makefile`, `run.sh` | flow targets; `run.sh` picks the container |
| `scripts/lint_dft.tcl`, `scripts/dft_rules.py` | RTL testability lint |
| `scripts/dont_use.py`, `scripts/synth.tcl` | synthesis to sky130hd |
| `scripts/scan.tcl` | OpenROAD scan insertion |
| `constraints/{func,shift,capture}.sdc`, `scripts/sta.tcl` | test-mode SDC and STA |
| `scripts/lec.tcl` | functional equivalence, pre-scan vs post-scan |
| `tb/tb_scan_chain.sv`, `scripts/sim_scan.sh` | scan-chain test |
| `scripts/atpg.sh`, `scripts/sky130_fault.yml` | ATPG |
