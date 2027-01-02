# Physical design: rv32f-fpu from RTL to GDS on sky130hd

Takes the FPU in [`../rtl`](../rtl) through OpenROAD-flow-scripts on the SkyWater sky130hd library, then signs off timing with OpenSTA in three corners. Open-source tools only. The runs below used the RTL at commit `47aab65`, and `rtl/` has not changed since.

## Result at 16.5 ns (60.6 MHz)

Signoff STA on the routed netlist with OpenRCX parasitics ([reports/p16.5/summary.md](reports/p16.5/summary.md)):

| Corner | Library | Setup WNS | Setup TNS | Hold WNS | Hold TNS | Slew/cap/fanout violations | Power |
|---|---|---|---|---|---|---|---|
| ss | ss_100C_1v60 | +0.192 ns | 0 | +0.677 ns | 0 | 0 | 6.30 mW |
| tt | tt_025C_1v80 | +8.178 ns | 0 | +0.214 ns | 0 | 0 | 7.99 mW |
| ff | ff_n40C_1v95 | +8.988 ns | 0 | +0.044 ns | 0 | 0 | 9.22 mW |

| Item | Value |
|---|---|
| Die | 458.9 x 458.9 um |
| Standard-cell area | 91,062 um², 44% utilization |
| Cells | 690 sequential, 7,598 multi-input combinational |
| Router DRC after detailed route | 0 |
| KLayout DRC (ORFS sky130hd deck) | 0 markers |
| KLayout LVS | netlists match |
| Antenna (global route check) | 0 violations |
| Netlist equivalence (Kepler Formal, run by ORFS) | no difference: synthesis netlist vs final netlist, and before vs after CTS resizing. Sequential check covers 44/44 outputs |
| Worst static IR drop, VDD / VSS | 0.076 mV / 0.080 mV |

16.5 ns is the tightest period that was run and closes in all three corners. 16 ns fails ss setup by 0.016 ns. ss is the limiting corner. The worst ss setup path goes from an S1 operand register (`x1_q` or `y1_q`) to the S2 product register `prod2_q`, so the multiplier in S2 sets the clock. On the ECP5 FPGA the slowest path was the addend shift in S2.

## Period sweep

Full table in [reports/trials.md](reports/trials.md). Setup WNS at ss:

| Period | 20 ns | 18 ns | 17 ns | 16.5 ns | 16 ns | 14 ns | 12 ns |
|---|---|---|---|---|---|---|---|
| ss setup WNS | +2.815 | +0.886 | +0.408 | +0.192 | −0.016 | −0.248 | −1.905 |
| DRC / LVS | 0 / match | 0 / match | 0 / match | 0 / match | not run | not run | not run |

The first 20 ns run failed hold at ff (−0.001 ns) and had two ss max-slew violations (1.53 ns against a 1.50 ns limit). Both were fixed with ORFS repair margins (`HOLD_SLACK_MARGIN 0.05`, `SLEW_MARGIN 20`) and stayed clean at every period after that. No RTL was changed.

## Constraints ([design/constraint.sdc](design/constraint.sdc))

All numbers are assumptions, because the FPU is a block and the core around it does not exist yet:

- One clock `clk` on `clk_i`, uncertainty 0.25 ns.
- Input and output delay = 20% of the period, against a virtual clock. This is the same split as the ORFS riscv32i example.
- Inputs are driven by `sky130_fd_sc_hd__buf_2`. Each output drives 0.001727 pF, which is the pin A capacitance of buf_2 in the tt lib.
- `rst_ni` is timed like a normal input, so recovery and removal are checked.

## How to run

Needs Docker and bash (Git Bash on Windows works). Run from `pd/`:

```bash
./run.sh all FPU_CLK_PERIOD=16.5     # fetch libs, synth..GDS, STA, DRC, LVS, summary
./run.sh sta FPU_CLK_PERIOD=16.5     # a single target
```

| File | Purpose |
|---|---|
| `orfs.image` | ORFS Docker image pinned by digest |
| `Makefile` | targets `src pdk pnr sta drc lvs report` (runs inside the container) |
| `design/config.mk` | ORFS design config, corners, repair margins |
| `scripts/sta_corners.tcl` | signoff STA per corner (OpenSTA scenes) |
| `scripts/summarize.py` | builds `reports/<variant>/summary.md` from the tool outputs only |

Versions: OpenROAD 26Q4-4490-g51b519df38, Yosys 0.68, ciel sky130 PDK `354ca965b3ea7bc881dc849e27f00d1e1d7a2376`. One run takes about 20-30 minutes on a 16-thread machine.

## Limits

- ss and ff libraries come from the ciel sky130A build. tt is the ORFS platform library, and its file differs from the ciel tt file.
- Parasitics are extracted once with the ORFS OpenRCX rules and used for all three corners. There are no corner-specific RC.
- The IR drop is ORFS's static analysis at 1.8 V with the ss scene's power. It is not a per-corner or dynamic analysis.
- Power uses the default switching activity with no simulation VCD. It is an estimate.
- At 16.5 ns, 240 drivers have no SPEF ([reports/p16.5/sta_spef_annotation.rpt](reports/p16.5/sta_spef_annotation.rpt)). A script checked all of them against `6_final.v`: 174 drive a net with no load and 66 have the pin left open, so no wire exists. 3 more drivers are partially unannotated: one load pin each (`_10761_/B`, `s2_q[36]` D, `_16374_/A`) has no SPEF entry. The same pattern (3 partial) appears at 17 ns. Not investigated.
- The equivalence checks compare netlists after synthesis. Equivalence between the RTL and the synthesis netlist was not checked.
- Not run: gate-level simulation, power from a simulation VCD, DRC/LVS at 16 ns and below, periods between 16 and 16.5 ns.
