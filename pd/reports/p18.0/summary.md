# rv32f_fpu on sky130hd, clock period 18.0 ns (55.6 MHz)

## Signoff STA (OpenSTA, routed netlist + OpenRCX SPEF)

| Corner | Setup WNS (ns) | Setup TNS (ns) | Hold WNS (ns) | Hold TNS (ns) | Slew/cap/fanout violations | Power (mW) |
|---|---|---|---|---|---|---|
| ss | 0.886 | 0.000 | 0.681 | 0.000 | 0 | 5.83 |
| tt | 9.412 | 0.000 | 0.216 | 0.000 | 0 | 7.38 |
| ff | 9.914 | 0.000 | 0.045 | 0.000 | 0 | 8.52 |

WNS is reported as the worst slack (positive means met). Power: default ORFS/OpenSTA activity, no VCD.

## Physical

| Item | Value | Source |
|---|---|---|
| Die size | 458.9 x 458.9 um | 6_final.def |
| Std-cell area, utilization | 90870 um^2 44% utilization. | 6_report.log |
| Sequential / multi-input comb. cells | 690 / 7598 | 6_report.log |
| Router DRC violations after detailed route | 0 (last iteration) | 5_2_route.log |
| KLayout DRC markers | 0 | 6_drc_count.rpt |
| KLayout LVS | match | 6_lvs.log |
| Worst static IR drop VDD / VSS | 0.072 mV / 0.075 mV | 6_report.log |

