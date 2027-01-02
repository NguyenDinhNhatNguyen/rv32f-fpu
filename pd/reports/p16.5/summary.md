# rv32f_fpu on sky130hd, clock period 16.5 ns (60.6 MHz)

## Signoff STA (OpenSTA, routed netlist + OpenRCX SPEF)

| Corner | Setup WNS (ns) | Setup TNS (ns) | Hold WNS (ns) | Hold TNS (ns) | Slew/cap/fanout violations | Power (mW) |
|---|---|---|---|---|---|---|
| ss | 0.192 | 0.000 | 0.677 | 0.000 | 0 | 6.30 |
| tt | 8.178 | 0.000 | 0.214 | 0.000 | 0 | 7.99 |
| ff | 8.988 | 0.000 | 0.044 | 0.000 | 0 | 9.22 |

WNS is reported as the worst slack (positive means met). Power: default ORFS/OpenSTA activity, no VCD.

## Physical

| Item | Value | Source |
|---|---|---|
| Die size | 458.9 x 458.9 um | 6_final.def |
| Std-cell area, utilization | 91062 um^2 44% utilization. | 6_report.log |
| Sequential / multi-input comb. cells | 690 / 7598 | 6_report.log |
| Router DRC violations after detailed route | 0 (last iteration) | 5_2_route.log |
| KLayout DRC markers | 0 | 6_drc_count.rpt |
| KLayout LVS | match | 6_lvs.log |
| Worst static IR drop VDD / VSS | 0.076 mV / 0.080 mV | 6_report.log |

