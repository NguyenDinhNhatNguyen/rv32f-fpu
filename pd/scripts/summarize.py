#!/usr/bin/env python3
"""Build summary.md for one run from tool outputs only. Missing data prints as 'not run'.
Usage: summarize.py <report dir> <ORFS logs dir> <ORFS results dir> <clock period ns>"""
import re
import sys
from pathlib import Path

out, logs, res, period = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3]), float(sys.argv[4])
NR = "not run"


def read(p):
    return p.read_text(errors="replace") if p.is_file() else None


def find(pat, text, grp=1):
    m = re.search(pat, text or "", re.M)
    return m.group(grp) if m else None


lines = [f"# rv32f_fpu on sky130hd, clock period {period} ns ({1000 / period:.1f} MHz)", ""]

# Signoff STA (scripts/sta_corners.tcl)
lines += ["## Signoff STA (OpenSTA, routed netlist + OpenRCX SPEF)", "",
          "| Corner | Setup WNS (ns) | Setup TNS (ns) | Hold WNS (ns) | Hold TNS (ns) | Slew/cap/fanout violations | Power (mW) |",
          "|---|---|---|---|---|---|---|"]
for c in ("ss", "tt", "ff"):
    sta = read(out / f"sta_{c}.rpt")
    pw = read(out / f"power_{c}.rpt")
    row = [c]
    for mm in ("max", "min"):
        m = re.search(rf"^{c} {mm} wns (\S+) tns (\S+)", sta or "", re.M)
        row += [m.group(1), m.group(2)] if m else [NR, NR]
    row.append(str(sta.count("VIOLATED")) if sta is not None else NR)
    tot = find(r"^Total\s+\S+\s+\S+\s+\S+\s+(\S+)", pw)
    row.append(f"{float(tot) * 1e3:.2f}" if tot else NR)
    lines.append("| " + " | ".join(row) + " |")
lines += ["", "WNS is reported as the worst slack (positive means met). Power: default ORFS/OpenSTA activity, no VCD.", ""]

# Physical results
rep = read(logs / "6_report.log")
route = read(logs / "5_2_route.log")
die = find(r"^DIEAREA \( (\d+) (\d+) \) \( (\d+) (\d+) \)", read(res / "6_final.def"), 0)
dbu = find(r"^UNITS DISTANCE MICRONS (\d+)", read(res / "6_final.def"))
if die and dbu:
    x0, y0, x1, y1 = map(int, re.findall(r"\d+", die))
    die = f"{(x1 - x0) / int(dbu):.1f} x {(y1 - y0) / int(dbu):.1f} um"
drc = read(out / "6_drc_count.rpt")
lvs = read(logs / "6_lvs.log")
lvs_res = NR
if lvs is not None:
    lvs_res = "match" if re.search(r"(?i)netlists match|congratulations", lvs) else "see 6_lvs.log (no match line)"
irv = re.findall(r"Worstcase IR drop: (\S+) V", rep or "")
seq = find(r"^\s+Sequential cell\s+(\d+)", rep)
comb = find(r"^\s+Multi-Input combinational cell\s+(\d+)", rep)
lines += ["## Physical", "", "| Item | Value | Source |", "|---|---|---|",
          f"| Die size | {die or NR} | 6_final.def |",
          f"| Std-cell area, utilization | {find(r'^Design area (.+)$', rep) or NR} | 6_report.log |",
          f"| Sequential / multi-input comb. cells | {seq or NR} / {comb or NR} | 6_report.log |",
          f"| Router DRC violations after detailed route | {(re.findall(r'Number of violations = (\d+)', route or '') or [NR])[-1]} (last iteration) | 5_2_route.log |",
          f"| KLayout DRC markers | {drc.strip() if drc else NR} | 6_drc_count.rpt |",
          f"| KLayout LVS | {lvs_res} | 6_lvs.log |",
          f"| Worst static IR drop VDD / VSS | {' / '.join(f'{float(v) * 1e3:.3f} mV' for v in irv) if irv else NR} | 6_report.log |",
          ""]
print("\n".join(lines))
