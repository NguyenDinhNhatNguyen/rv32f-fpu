# Formal verification report: rv32f_fpu

## 1. Summary

- Design: `rv32f_fpu`, commit `bc3625f`. Plan: `rv32f_fpu_formal_test_plan.md`, approved by Nguyễn Đình Nhật Nguyên on 2026-12-31 (`approval.json`).
- Tool that ran: SymbiYosys, OSS CAD Suite 20261226 (Yosys 0.72), engine `smtbmc bitwuzla`, `async2sync`, `multiclock off`. Runs on 2026-12-31.
- Q3AFORMAL (source build `57f6bdd`, Event Mask profile): not run on the properties. The tool rejects the RTL, see section 7.
- Counts over 13 assertions: 2 PROVEN, 9 BOUNDED at the planned depth, 2 BOUNDED below the planned depth, 0 FAILED. 14 of 14 covers reached.

## 2. Results per property

| Plan ID | Property | Kind | Status | Depth reached | Run | Evidence |
|---|---|---|---|---|---|---|
| F-RST-001 | `as_fpu_reset` | assert | PROVEN | k-induction, k = 20 | `rv32f_fpu_prove.sby a_reset` | `sby/run_p_reset.log` |
| F-HS-001 | `as_fpu_stable` | assert | PROVEN | k-induction, k = 20 | `rv32f_fpu_prove.sby a_stable` | `sby/run_p_stable.log` |
| F-ORD-001 | `as_fpu_order` | assert | BOUNDED_PASS | 20; induction failed at k = 20 (UNKNOWN) | `a_order`, both files | `sby/run_a_order.log`, `sby/run_p_order.log` |
| F-LAT-001 | `as_fpu_latency` | assert | BOUNDED_PASS | 64 | `rv32f_fpu_each.sby a_latency` | `sby/run_a_latency.log` |
| F-SGN-001 | `as_fpu_sgnj` | assert | BOUNDED_PASS | 20 | `a_sgnj` | `sby/run_a_sgnj.log` |
| F-CLS-001 | `as_fpu_class` | assert | BOUNDED_PASS | 20 | `a_class` | `sby/run_a_class.log` |
| F-CMP-001 | `as_fpu_compare` | assert | BOUNDED_PASS | 20 | `a_compare` | `sby/run_a_compare.log` |
| F-MNX-001 | `as_fpu_minmax` | assert | BOUNDED_PASS | 20 | `a_minmax` | `sby/run_a_minmax.log` |
| F-NAN-001 | `as_fpu_nan` | assert | BOUNDED_PASS | 20 | `a_nan` | `sby/run_a_nan.log` |
| F-INV-001 | `as_fpu_invalid` | assert | BOUNDED_PASS | 20 | `a_invalid` | `sby/run_a_invalid.log` |
| F-CVT-001 | `as_fpu_cvt_f2i` | assert | BOUNDED_PASS | 20 | `a_cvt_f2i` | `sby/run_a_cvt_f2i.log` |
| F-DZ-001 | `as_fpu_divzero` | assert | TIMEOUT | passed steps 0 to 24 of 64 | `a_divzero`, 3600 s | `sby/run_a_divzero.log` |
| F-CVT-002 | `as_fpu_cvt_i2f` | assert | TIMEOUT | passed steps 0 to 18 of 20 | `a_cvt_i2f`, 3600 s | `sby/run_a_cvt_i2f.log` |
| all | 14 covers `c_fpu_*` | cover | REACHED | 14 of 14 within 20 steps | `rv32f_fpu.sby cover` | `sby/run_cover.log` |

A depth of N means steps 0 to N-1 were checked. Each assertion ran alone, with every other assertion removed by `chformal` and all assumptions kept.

## 3. Verdict per requirement

| Requirement | Verdict |
|---|---|
| REQ-RST-01 | PROVEN |
| REQ-IF-01 | PROVEN |
| REQ-IF-02 | BOUNDED (not proven), depth 20 |
| REQ-LAT-01 | BOUNDED (not proven), depth 64 |
| REQ-ISA-SGNJ, REQ-ISA-CLASS, REQ-ISA-CMP, REQ-ISA-MINMAX | BOUNDED (not proven), depth 20 |
| REQ-NAN | BOUNDED (not proven), depth 20 |
| REQ-FLAGS | BOUNDED (not proven): depth 20 for NaN and invalid cases, depth 25 of 64 for division by zero |
| REQ-CVT | BOUNDED (not proven): depth 20 for fcvt.w/wu.s, depth 19 of 20 for fcvt.s.w/wu |
| REQ-ARITH, REQ-UF | NOT_RUN: excluded by SR-005, accepted by the user |

## 4. Compliance with the standards

| Clause (RISC-V Unprivileged 20250508) | Property | Verdict |
|---|---|---|
| 20.3 canonical NaN | `as_fpu_nan`, `as_fpu_invalid`, `as_fpu_minmax` | no violation within 20 steps |
| 20.6 fmin/fmax, NaN rules, FMA 0 x inf | `as_fpu_minmax`, `as_fpu_nan` | no violation within 20 steps |
| 20.6 division by zero | `as_fpu_divzero` | no violation within 25 steps; target 64 not reached |
| 20.7 sign injection | `as_fpu_sgnj` | no violation within 20 steps |
| 20.7 Table 28 conversion limits | `as_fpu_cvt_f2i` | no violation within 20 steps |
| 20.7 exact integer to float | `as_fpu_cvt_i2f` | no violation within 19 steps; target 20 not reached |
| 20.8 compare | `as_fpu_compare` | no violation within 20 steps |
| 20.9 Table 29 fclass | `as_fpu_class` | no violation within 20 steps |
| 20.4 tininess after rounding, 20.6 correct rounding | none | Not verified (SR-005) |

The pipeline is 6 stages deep, so 20 steps after reset cover operations issued in the first 13 cycles, including back-to-back and stalled ones. A bounded result does not cover states that need more steps to reach, for example a long stall followed by a division.

## 5. Failures and counterexamples

No assertion fails in the final runs. Two failures appeared during the runs. Both were defects of the checker, fixed before the final runs and recorded here (R-032).

| When | Property | Trace | Cause class | Action taken |
|---|---|---|---|---|
| first cover run | 9 result covers unreached | a value written to the checker queue was never read back. A small test design showed that Yosys gives wrong values when an indexed array element is read through `assign` | `TOOL_LIMIT` (Yosys front end) | queue rewritten as eight named slots with `case` write and read. Tested on the small design first |
| first BMC run | `as_fpu_latency`, step 8 | `fle.s` (op 10) taken at step 1, `valid_o` = 1 at count 6, `ready_i` = 0 in that cycle. The checker ended the count at `out_take` instead of the first `valid_o` edge | `PROPERTY_ERROR` | end point moved to the first `valid_o` edge, as SR-007 states. The property is not weaker: it still requires exactly 6 cycles |

## 6. Assumptions used

| Assumption | Effect |
|---|---|
| `am_fpu_rm_legal` | `rm_i` <= 3'b100 when `valid_i` is 1 (SR-001) |
| `am_fpu_op_legal` | `op_i` <= `OP_NMADD` when `valid_i` is 1 |
| first-cycle reset (SymbiYosys only) | `rst_ni` = 0 in step 0 |

## 7. Not run, inconclusive and excluded

| Item | Reason | Possible next step |
|---|---|---|
| `as_fpu_order` unbounded | induction fails at k = 20: the solver may start from states where the checker queue count does not match the operations inside the pipeline | helper assertions that tie the queue count to the pipeline valid bits. New properties, so a plan change and a new approval |
| `as_fpu_divzero` to 64 | timeout after 3600 s at step 25 | longer timeout, or a division-only run with fewer free operand bits |
| `as_fpu_cvt_i2f` to 20 | timeout after 3600 s at step 19 | longer timeout |
| all Q3AFORMAL runs | `Q3A_PROPERTIES_ERROR rv32f_fpu.sv:200:35: unresolved expression name 'signed'`. The RTL uses the cast `signed'(...)` in 8 places | a designer decision: rewrite the casts as `$signed(...)`, or wait for tool support. Not changed here (R-020) |
| REQ-ARITH, REQ-UF | no rounding reference model (SR-005) | covered by TestFloat in simulation |

## 8. Limits of this report

- One configuration: `TAG_W` = 5, checker queue depth 8.
- Bounded results hold only for traces up to the stated depth after reset.
- The proofs use the two assumptions of section 6. A core that issues reserved rounding modes is outside the proof.
- Rounded arithmetic results and the OF, UF and NX flags of rounded results are not checked.
- Only one tool ran. The plan asked for two. The second tool is blocked by the RTL syntax issue in section 7.
