# Timing trials (numbers copied from reports/<variant>/sta_<corner>.rpt)

Signoff STA: OpenSTA in openroad 26Q4-4490-g51b519df38, routed netlist + OpenRCX SPEF (tt RC rules for all corners).
Slack in ns, positive = met.

| Trial | Period (ns) | Margins | ss setup WNS / TNS | ss hold | tt setup / hold | ff setup / hold | Verdict |
|---|---|---|---|---|---|---|---|
| t1 | 20.0 | none | 2.741 / 0 | 0.612 | 10.548 / 0.158 | 11.072 / -0.001 | fail: ff hold -0.001, 2 ss max-slew (1.53 > 1.50) |
| t2 | 20.0 | HOLD_SLACK_MARGIN 0.05, SLEW_MARGIN 20 | 2.815 / 0 | 0.684 | 10.547 / 0.219 | 11.072 / 0.040 | clean STA |
| t3 | 16.0 | same | -0.016 / -0.016 | 0.691 | 7.912 / 0.223 | 8.612 / 0.046 | fail: ss setup |
| t4 | 14.0 | same | -0.248 / -1.160 | 0.710 | 6.716 / 0.229 | 7.421 / 0.044 | fail: ss setup |
| t5 | 12.0 | same | -1.905 / -38.447 | 0.679 | 4.922 / 0.216 | 6.188 / 0.045 | fail: ss setup |
| t6 | 18.0 | same | 0.886 / 0 | 0.681 | 9.412 / 0.216 | 9.914 / 0.045 | clean STA; KLayout DRC 0, LVS match |
| t7 | 17.0 | same | 0.408 / 0 | 0.681 | 8.693 / 0.217 | 9.314 / 0.043 | clean STA; KLayout DRC 0, LVS match |
| t8 | 16.5 | same | 0.192 / 0 | 0.677 | 8.178 / 0.214 | 8.988 / 0.044 | clean STA; KLayout DRC 0, LVS match; LEC no difference (tightest clean period run) |

Slew/cap/fanout violators in t2-t8: 0 in every corner (report_check_types -violators).
KLayout DRC 0 and LVS match also at t2 (20 ns).
Worst ss setup path at 16-18 ns: S1 operand register (x1_q / y1_q) to S2 product register prod2_q, i.e. the multiplier in S2.
