# Formal test plan: rv32f_fpu

## 1. Summary

- Design: `rv32f_fpu` (top `rtl/rv32f_fpu.sv`), repository `rv32f-fpu`, commit `bc3625f`.
- Specification: `README.md` at the same commit, with `rtl/fpu_pkg.sv` for the type encodings only (SR-002).
- Standard: RISC-V Unprivileged ISA 20250508, chapter 20, "F" extension version 2.2 (`formal/standards/`).
- Tools: Q3AFORMAL source build of commit `57f6bdd` (r18.3) with the development profiles, and SymbiYosys from OSS CAD Suite 20261226 (Yosys 0.72, no Verific).
- Profile: `Q3A-FREE-EVENT-MASK-SYNTHESIS-DEVELOPMENT` (opt-in, R-019). For SymbiYosys, the subset that the probes of section 5 confirmed.
- Properties: 13 assertions, 2 assumptions and 14 covers in `formal/rv32f_fpu_formal.sv`. Both tools check the same `ok_*` signals.
- What it proves: reset, output stability, in-order and exactly-once delivery with tags, latency, and every result that the specification and the RISC-V standard fix without rounding. That covers sign injection, classify, compare, min/max, NaN propagation, invalid operations, division by zero, saturating conversions, and exact integer-to-float conversions.
- What it does not prove: the rounded value of ordinary arithmetic results (fadd, fsub, fmul, fdiv, fsqrt, the fused operations, inexact conversions), and the OF, UF and NX flags of those results. The IEEE 754 document is not available and the specification gives no reference model (SR-005). TestFloat covers these in simulation.

## 2. Specification facts

### 2.1 Interfaces and ports

`vlsit_formal_spec.py extract` found no port table with widths (`formal/spec_facts.json`, PORTS: 0). The rows below come from the README port table (lines 56 to 66) and the types of `rtl/fpu_pkg.sv`, as accepted in SR-002.

| Port | Direction, width | Meaning | Locator |
|---|---|---|---|
| `clk_i` | in, 1 | clock | README line 58 |
| `rst_ni` | in, 1 | asynchronous active-low reset | README line 58 |
| `valid_i`, `ready_o` | in 1, out 1 | request taken on an edge where both are 1 | README line 59 |
| `op_i` | in, `fpu_pkg::op_e` (5 bits, 22 values) | operation | README line 60, `fpu_pkg.sv` lines 4 to 27 |
| `rm_i` | in, 3 | rounding mode, instruction encoding | README line 61, `fpu_pkg.sv` lines 31 to 35 |
| `a_i`, `b_i`, `c_i` | in, 32 each | rs1, rs2, rs3 | README line 62 |
| `tag_i`, `tag_o` | in, out, `TAG_W` | returned with the result | README line 63 |
| `valid_o`, `ready_i` | out 1, in 1 | result taken on an edge where both are 1 | README line 64 |
| `result_o`, `flags_o` | out 32, out `fpu_pkg::flags_t` (NV DZ OF UF NX) | result and fflags | README line 65 |

### 2.2 Clocks, resets, parameters

One clock `clk_i`, rising edge. Reset `rst_ni`, asynchronous, active low. Parameter `TAG_W`, default 5, proved with 5.

### 2.3 Requirements

The README has no requirement IDs. The plan gives each checked sentence an ID.

| ID | Behavior | Locator |
|---|---|---|
| REQ-RST-01 | No result while in reset or at the first edge after it (SR-003) | README line 58 |
| REQ-IF-01 | A result that is not taken stays valid and unchanged | README lines 21, 59, 64, 80 |
| REQ-IF-02 | Results in order, each request answered once, with its tag | README line 21 |
| REQ-LAT-01 | Latency 6, or up to 58 for fdiv.s and fsqrt.s | README lines 23 to 28 |
| REQ-ISA-SGNJ | fsgnj.s, fsgnjn.s, fsgnjx.s | README line 16; RISC-V 20.7 |
| REQ-ISA-CLASS | fclass.s | README line 16; RISC-V 20.9 |
| REQ-ISA-CMP | feq.s, flt.s, fle.s | README line 15; RISC-V 20.8 |
| REQ-ISA-MINMAX | fmin.s, fmax.s | README line 15; RISC-V 20.6 |
| REQ-NAN | canonical NaN `0x7fc00000` | README line 20; RISC-V 20.3 |
| REQ-FLAGS | fflags bits for the cases above | README line 19; RISC-V 20.2 |
| REQ-CVT | saturating conversions, exact integer conversions | README lines 14, 20; RISC-V 20.7, Table 28 |
| REQ-ARITH | correctly rounded arithmetic in five rounding modes | README lines 13, 19 |
| REQ-UF | underflow detected after rounding | README line 20; RISC-V 20.4 |

### 2.4 Stated limitations

| Limitation | Locator | Effect on the plan |
|---|---|---|
| Loads, stores, `fmv`, the register file and `fcsr` are not in the unit | README line 7 | not checked |
| No input to cancel an operation in flight | README line 67 | no cancel property |
| rm = 111 and reserved values are resolved by the core before issuing | README line 67 | assumption `am_fpu_rm_legal` (SR-001) |

## 3. Specification review

Report: `formal/rv32f_fpu_spec_review.md`. It has no Blocker, 6 Major findings and 1 Minor finding, all marked `ASSUMPTION ACCEPTED` by the user on 2026-12-26.

| Finding | Interim assumption | Used in |
|---|---|---|
| SR-001 | `rm_i` <= 3'b100 when `valid_i` is 1 | `am_fpu_rm_legal` |
| SR-002 | `fpu_pkg.sv` gives the encodings; `TAG_W` = 5 | all |
| SR-003 | `valid_o` = 0 in reset and at the first edge after it; no claim on `ready_o` | `as_fpu_reset` |
| SR-004 | at most 8 requests open; the exact capacity is not claimed | `as_fpu_order` |
| SR-005 | arithmetic rounding not checked; special values only | section 1, REQ-ARITH, REQ-UF |
| SR-006 | no request-stability assumption | none |
| SR-007 | latency counted from the taking edge to the first edge with `valid_o` = 1, `ready_i` held at 1, unit empty | `as_fpu_latency` |

## 4. Standards and compliance matrix

| Standard | Revision | Claim | Document | Rule or clause | Property | Verdict plan |
|---|---|---|---|---|---|---|
| RISC-V Unprivileged ISA | 20250508, F 2.2 | README line 5 | `riscv-unprivileged-20250508.pdf`, `f-st-ext-20250508.adoc` (CC-BY-4.0, approved download) | 20.3 canonical NaN for NaN results | `as_fpu_nan`, `as_fpu_invalid`, `as_fpu_minmax` | prove |
| | | | | 20.6 fmin/fmax: -0 < +0, NaN rules, sNaN raises NV | `as_fpu_minmax` | prove |
| | | | | 20.6 FMA sets NV for 0 x inf even with a quiet-NaN addend | `as_fpu_nan` | prove |
| | | | | 20.7 sign injection: bits 30:0 of rs1, no flags, no canonicalisation | `as_fpu_sgnj` | prove |
| | | | | 20.7 Table 28 conversion limits and NV | `as_fpu_cvt_f2i` | prove |
| | | | | 20.7 integer to float exact below 2^24, no flags | `as_fpu_cvt_i2f` | prove |
| | | | | 20.8 compare: result 0 on NaN, FEQ quiet, FLT/FLE signaling | `as_fpu_compare` | prove |
| | | | | 20.9 Table 29 fclass mask, no flags | `as_fpu_class` | prove |
| | | | | 20.2 reserved rounding modes are reserved | `am_fpu_rm_legal` | assumption |
| | | | | 20.4 tininess after rounding | none | Not verified: no reference model (SR-005) |
| | | | | 20.6 correctly rounded results | none | Not verified: no reference model (SR-005) |
| IEEE 754 | 2008, as RISC-V cites | through RISC-V 20.4, 20.6 | not provided (paid) | invalid operations, division by zero | `as_fpu_invalid`, `as_fpu_divzero` | prove; the rules are taken from RISC-V 20.6 and the standard's default results as the ISA states them |

## 5. Formal configuration

| Config | Parameter values | Reset policy | Why this size |
|---|---|---|---|
| C1 | `TAG_W` = 5, checker queue depth 8 | Q3AFORMAL: manifest `reset rst_ni ... cycles 1`. SymbiYosys: `assume (!rst_ni)` in the first cycle, `async2sync` | default tag width; 8 is more than the 6 stages, so a capacity overflow is visible |

Tool profile (R-038): `vlsit_formal_rtl_profile.py rtl` (2026-12-26) names `Q3A-FREE-EVENT-MASK-SYNTHESIS-DEVELOPMENT`. The also-possible profile is four-state. The constructs that limit the choice are T-20 (unpacked arrays, `fpu_classify.sv:4` and 15 more) and T-28 (asynchronous reset, `fpu_divsqrt.sv:47`, `rv32f_fpu.sv:51`).

Q3AFORMAL build check: probes of `vlsit_tool_probes_q3aformal.json` gave 119 probes with 3 mismatches. The build accepts `until`, `and` and named sequences in Event Mask, but the profile says reject. The SVA uses none of the three, so the profile stays as it is.

SymbiYosys profile (R-021), from probes on a sample design (2026-12-30):

| Construct | Accepted |
|---|---|
| `assert`, `assume`, `cover` in `always @(posedge clk)`, with labels | yes |
| `$past`, initial values on checker registers | yes |
| `bind` | no: a wrapper `rv32f_fpu_fv_top` instantiates the design and the checker |
| `assert property (@(posedge ...))`, `|->`, `|=>`, `##N` | no |
| `import` inside a module, `return` in a function, `inside` | no: the checker uses `fpu_pkg::` names, assigns to the function name and uses explicit comparisons |

The checker parses with Yosys (`-DFV_SBY`) and lints with Verilator with the package only, no design RTL.

## 6. Environment assumptions

| Assumption | Source | Why it is legal | Constrains |
|---|---|---|---|
| `am_fpu_rm_legal`: `valid_i` implies `rm_i` <= 3'b100 | README line 67; RISC-V 20.2 | the core resolves DYN and traps on reserved modes before issuing | `rm_i` |
| `am_fpu_op_legal`: `valid_i` implies `op_i` <= `OP_NMADD` | README line 60 (`op_i` is an `op_e` value) | values 22 to 31 are not operations | `op_i` |
| SymbiYosys only: `!rst_ni` in the first cycle | reset policy, section 5 | gives the start state that Q3AFORMAL gets from the manifest | `rst_ni` |

No assumption reads an output. `ready_i`, the operands and the tags are free.

## 7. Property plan

Every assertion checks one `ok_*` signal of `rv32f_fpu_formal.sv`. Each signal combines the trigger, the timing and every checked effect of one behavior, as R-023 asks. Split reason (R-024): the behavior is written once as a combinational signal so both tools check identical logic. That is why the lint reports `SMALL` on all 13 assertions.

| Plan ID | Requirement | Finding | Behavior | Property | Clause | Engine | Bound | Claim |
|---|---|---|---|---|---|---|---|---|
| F-RST-001 | REQ-RST-01 | SR-003 | `valid_o` is 0 in reset and at the first edge after it | `as_fpu_reset` | - | PDR / k-induction | unbounded | proof |
| F-HS-001 | REQ-IF-01 | - | a stalled result keeps `valid_o`, `result_o`, `flags_o`, `tag_o` | `as_fpu_stable` | - | PDR / k-induction | unbounded | proof |
| F-ORD-001 | REQ-IF-02 | SR-004 | each result answers the oldest open request with its tag; at most 8 open | `as_fpu_order` | - | BMC, then PDR | 20, then unbounded | bounded at least |
| F-LAT-001 | REQ-LAT-01 | SR-007 | into an empty unit with `ready_i` held 1: result after exactly 6 edges, 6 to 58 for fdiv/fsqrt | `as_fpu_latency` | - | BMC | 64 | bounded |
| F-SGN-001 | REQ-ISA-SGNJ | - | sign injection result and no flag | `as_fpu_sgnj` | RISC-V 20.7 | BMC, then PDR | 20 | bounded at least |
| F-CLS-001 | REQ-ISA-CLASS | - | one-hot class mask, no flag | `as_fpu_class` | RISC-V 20.9, Table 29 | BMC, then PDR | 20 | bounded at least |
| F-CMP-001 | REQ-ISA-CMP | - | compare result and NV rule | `as_fpu_compare` | RISC-V 20.8 | BMC, then PDR | 20 | bounded at least |
| F-MNX-001 | REQ-ISA-MINMAX, REQ-NAN | - | min/max result, NaN cases, NV | `as_fpu_minmax` | RISC-V 20.6 | BMC, then PDR | 20 | bounded at least |
| F-NAN-001 | REQ-NAN, REQ-FLAGS | - | NaN operand gives canonical NaN; NV rule incl. FMA 0 x inf | `as_fpu_nan` | RISC-V 20.3, 20.6 | BMC, then PDR | 20 | bounded at least |
| F-INV-001 | REQ-NAN, REQ-FLAGS | SR-005 | invalid operations give canonical NaN and only NV | `as_fpu_invalid` | RISC-V 20.6 | BMC, then PDR | 20 | bounded at least |
| F-DZ-001 | REQ-FLAGS | SR-005 | finite nonzero / zero gives signed infinity and only DZ | `as_fpu_divzero` | RISC-V 20.6 | BMC | 64 | bounded |
| F-CVT-001 | REQ-CVT | - | Table 28 limits with NV; -0 gives 0 | `as_fpu_cvt_f2i` | RISC-V 20.7, Table 28 | BMC, then PDR | 20 | bounded at least |
| F-CVT-002 | REQ-CVT | - | integers up to 2^24 convert exactly, no flag | `as_fpu_cvt_i2f` | RISC-V 20.7 | BMC, then PDR | 20 | bounded at least |

## 8. Cover plan

| Cover | Pairs with | What it shows |
|---|---|---|
| `c_fpu_reset` | `as_fpu_reset` | the first edge after reset is reached |
| `c_fpu_stable` | `as_fpu_stable` | a result is held while `ready_i` is 0 |
| `c_fpu_order` | `as_fpu_order` | a result is taken with two or more requests open |
| `c_fpu_latency` | `as_fpu_latency` | a 6-cycle operation completes on the checked path |
| `c_fpu_lat_div` | `as_fpu_latency` | an fdiv/fsqrt completes on the checked path |
| `c_fpu_sgnj` | `as_fpu_sgnj` | fsgnjx with a NaN rs1 |
| `c_fpu_class` | `as_fpu_class` | fclass of a subnormal |
| `c_fpu_compare` | `as_fpu_compare` | feq with a signaling NaN |
| `c_fpu_minmax` | `as_fpu_minmax` | fmin of -0 and +0 |
| `c_fpu_nan` | `as_fpu_nan` | FMA with 0 x inf and a NaN addend |
| `c_fpu_invalid` | `as_fpu_invalid` | fsqrt of a negative value |
| `c_fpu_divzero` | `as_fpu_divzero` | fdiv by zero |
| `c_fpu_cvt_f2i` | `as_fpu_cvt_f2i` | fcvt.w.s below -2^31 |
| `c_fpu_cvt_i2f` | `as_fpu_cvt_i2f` | fcvt.s.w of -2^24 |

## 9. Proof strategy

1. Covers first, BMC depth 20 (`c_fpu_lat_div` at depth 64). A cover that is not reached marks its assertion as possibly vacuous. It is reported before any assertion result.
2. Q3AFORMAL, Event Mask: `dev-check-events` (BMC) for each assertion at depth 20 (64 for `as_fpu_latency` and `as_fpu_divzero`), then `dev-prove-events` (PDR). Timeout 600 s per property.
3. SymbiYosys: task `bmc` depth 20 with bitwuzla, task `bmc64` for latency and divzero, task `prove` (k-induction) depth 20. Timeout 3600 s per task.
4. A bounded pass is reported as `BOUNDED_PASS` at its depth, never as proven (R-030). A timeout is reported as such. The 24 x 24 multiplier and the 77-bit datapath make unbounded proofs of the result properties unlikely [Likely].
5. A failure on one tool is replayed on the other, and its trace is read before anything is changed (R-032).

## 10. Acceptance criteria

- Every cover reached.
- Every control assertion (F-RST, F-HS, F-ORD) proven, or bounded at 20 with the reason stated.
- Every result assertion bounded at 20 (64 for division) with no failure, on both tools.
- Every failure explained with its trace and a cause class in the report.

## 11. Open questions

| ID | Question | Options offered | User's answer | Decision |
|---|---|---|---|---|
| OQ-1 | Use the Event Mask development profile (opt-in, R-019)? | Event Mask, four-state | "Duyệt" to the plan with Event Mask (2026-12-31) | Event Mask confirmed |
| OQ-2 | IEEE 754 document for the rounding group? | provide it, or leave REQ-ARITH and REQ-UF not verified | SR-005 interim accepted (2026-12-26) | not verified, covered by TestFloat |

## 12. Approval record

Approved by Nguyễn Đình Nhật Nguyên on 2026-12-31 ("Duyệt"), including the Event Mask profile. The plan SHA-256 is recorded in `formal/approval.json`; any later edit to this plan needs a new approval (R-028).
