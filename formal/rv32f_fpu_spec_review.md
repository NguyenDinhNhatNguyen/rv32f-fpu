# Specification review for formal verification: rv32f_fpu

Specification: `README.md (commit dbd3581)`. Review date: 2026-12-26. Findings are numbered SR-nnn; every finding states why it matters for the SVA and the risk of leaving the specification as it is (R-036).

## Summary

The README is precise about the interface handshake, the in-order rule, the latencies and the RISC-V special values, so the control properties can be written now. It has no Blocker. Six Major findings need an answer or an accepted assumption: the rounding-mode inputs that may not be issued (SR-001), the port widths and operation encoding that live only in `rtl/fpu_pkg.sv` (SR-002), the output values during and right after reset (SR-003), the capacity and the rule for `ready_o` (SR-004), the reference for the arithmetic results (SR-005) and the request stability rule (SR-006). One Minor finding (SR-007) covers the latency wording. The user should answer the Major findings or accept the interim handling, and provide or approve the standard documents of step 6.

## Findings

### SR-001 [Major] Behavior for rm = 101, 110, 111 is not specified

- Category: Relative timing without a bound / unspecified input values
- Locator: line 67 of the specification (section Interface, paragraph after the port table)
- Finding: "There is no input to cancel an operation in flight. The core must resolve the dynamic rounding mode (`rm` = 111) from `frm`, and trap on the reserved values, before issuing." The README says the core must not issue these values but does not say what the FPU does if it receives them.
- Why it matters for the SVA: Every result property (`as_fpu_result_*`) needs to know whether `rm_i` in {101, 110, 111} is an illegal input (an assumption) or a defined behavior (an assertion).
- Risk if the specification is not updated: Without an assumption the solver drives rm = 111 and reports a counterexample on a value the core never issues. With an unsourced assumption, a real decode bug in the core that leaks rm = 111 is never seen.
- Information requested: Is rm_i in {101, 110, 111} forbidden at the FPU input (environment rule), or must the FPU produce a defined result for it?
- Suggested specification text: "`rm_i` is 000 to 100 whenever `valid_i` is 1. Values 101 to 111 are not allowed at this interface; the result is undefined."
- Interim handling: The plan assumes `am_fpu_rm_legal`: when `valid_i` is 1, `rm_i` is at most 3'b100, sourced to line 67. Recorded in the plan's open questions.
- Resolution: ASSUMPTION ACCEPTED (user, 2026-12-26: interim handling accepted as written)

### SR-002 [Major] Port widths and the operation encoding are not in the specification

- Category: Port list incomplete
- Locator: lines 55 to 66 of the specification (section Interface, port table)
- Finding: The port table names every port but gives no direction column, no width and no encoding of `op_i` (it points to `fpu_pkg::op_e`). `TAG_W` has a default (5) but no range. The flag order is given (NV DZ OF UF NX) but not the bit positions.
- Why it matters for the SVA: Properties must refer to operations by name (`FADD`, `FDIV`) and to flag bits by position. Under R-003 those come from the specification, not the RTL.
- Risk if the specification is not updated: The SVA takes the encoding from `rtl/fpu_pkg.sv`; if the package changes, the properties silently check the wrong operation.
- Information requested: Confirm that `rtl/fpu_pkg.sv` (`op_e`, `flags_t`, `RNE` to `RMM`) is part of the specification, and give the allowed range of `TAG_W`.
- Suggested specification text: Add a column "Direction, width" to the port table and state "The encodings of `op_e`, `flags_t` and the rounding modes are those of `rtl/fpu_pkg.sv`, which is part of this specification."
- Interim handling: The plan treats `rtl/fpu_pkg.sv` as part of the specification (types only, not behavior) and proves with `TAG_W` = 5.
- Resolution: ASSUMPTION ACCEPTED (user, 2026-12-26: interim handling accepted as written)

### SR-003 [Major] Output values during and after reset are not specified

- Category: Reset values
- Locator: line 58 of the specification (section Interface, row `clk_i`, `rst_ni`)
- Finding: The README gives the reset type (asynchronous, active low) but not the value of `valid_o` and `ready_o` while `rst_ni` is 0 and in the first cycle after it rises.
- Why it matters for the SVA: `as_fpu_reset` and every handshake property need a start state; the in-order and exactly-once properties count requests from reset.
- Risk if the specification is not updated: If `valid_o` can be 1 during reset, a result with no request is accepted by the core; if the plan guesses `ready_o` = 1 during reset and the RTL holds it at 0, a correct design fails.
- Information requested: Values of `valid_o` and `ready_o` while in reset and in the first cycle after reset.
- Suggested specification text: "While `rst_ni` is 0, `valid_o` is 0. `ready_o` may be 0 or 1 during reset; no request is taken while `rst_ni` is 0."
- Interim handling: The plan asserts `valid_o` = 0 while in reset and at the first clock edge after it, and makes no claim on `ready_o` during reset.
- Resolution: ASSUMPTION ACCEPTED (user, 2026-12-26: interim handling accepted as written)

### SR-004 [Major] Capacity and the rule for ready_o are not specified

- Category: Back-pressure rule
- Locator: lines 18 to 22 and 25 to 32 of the specification (sections What it does, Pipeline)
- Finding: The README says "Accepts a new operation every cycle" for most operations and "after the iteration ends" for divide and square root, but not how many operations can be in flight, nor whether `ready_o` drops when `ready_i` is 0 and the pipeline is full.
- Why it matters for the SVA: The exactly-once and no-loss properties need the maximum number of operations in flight to size the tracking counter; the liveness property (`ready_o` comes back) needs the rule that frees a slot.
- Risk if the specification is not updated: A counter sized too small makes the proof vacuous; a stalled pipeline that drops a result or overwrites one is not found if the capacity is guessed too large.
- Information requested: The maximum number of accepted operations whose result is not yet taken, and the condition under which `ready_o` is 0.
- Suggested specification text: "At most N operations are in flight. `ready_o` is 0 while N operations are in flight, while a divide or square root iterates, and while an operation waits behind one."
- Interim handling: The plan sizes the tracking counter for 8 operations (larger than the 6 stages) and asserts that the count never exceeds it; no assertion fixes the exact value of N.
- Resolution: ASSUMPTION ACCEPTED (user, 2026-12-26: interim handling accepted as written)

### SR-005 [Major] Reference for the arithmetic results

- Category: Standard compliance without a reference
- Locator: lines 5, 20 and 117 of the specification (sections intro, What it does, References)
- Finding: The README claims results per the RISC-V F extension, which defers to IEEE 754-2008 (now 754-2019), and checks them against Berkeley SoftFloat in simulation. There is no formal reference model; the IEEE document is a paid standard.
- Why it matters for the SVA: The arithmetic group (fadd, fsub, fmul, fma, fdiv, fsqrt, fcvt) needs a reference to compare against. Without one, only the special-value rules (NaN, infinity, zero, sign) can be written from the text.
- Risk if the specification is not updated: The proof covers only special values and reports nothing about the rounding of ordinary numbers; or, with a reference copied from the RTL, it proves the RTL equals itself.
- Information requested: Which documents the user has (RISC-V Unprivileged ISA version, IEEE 754 edition), and whether a reference model written in SVA from the standard is acceptable for the arithmetic group with a bounded result.
- Suggested specification text: "Results follow the RISC-V Unprivileged ISA, version 20240411, chapter F, and IEEE 754-2019 for binary32."
- Interim handling: Special-value and exact operations (sign injection, classify, compare, min/max, canonical NaN) are proved from the README text. The arithmetic group waits for the answer to step 6.
- Resolution: ASSUMPTION ACCEPTED (user, 2026-12-26: interim handling accepted as written)

### SR-006 [Major] Request stability while valid_i is 1 and ready_o is 0

- Category: Handshake rule incomplete
- Locator: line 59 of the specification (section Interface, row `valid_i`, `ready_o`)
- Finding: "A request is taken on a clock edge where both are 1." The README does not say whether the core may drop `valid_i` or change `op_i`, `a_i` to `tag_i` while `ready_o` is 0.
- Why it matters for the SVA: If the request may change, the properties track only the request that is taken; if it must hold, it is an environment assumption that hides a core that changes it.
- Risk if the specification is not updated: An unneeded assumption narrows the proof; a missing one is harmless because the FPU samples only on the taking edge.
- Information requested: May the core withdraw or change a request that was not yet taken?
- Suggested specification text: "A request may change or be withdrawn while `ready_o` is 0; only the values on the taking edge are used."
- Interim handling: No assumption on request stability. Properties track the values on the taking edge only.
- Resolution: ASSUMPTION ACCEPTED (user, 2026-12-26: interim handling accepted as written)

### SR-007 [Minor] Latency is stated in cycles without the reference points

- Category: Relative timing without a bound
- Locator: lines 18 to 22 of the specification (section What it does, latency table)
- Finding: "6 cycles" does not say whether it is counted from the taking edge of the request to the first edge where `valid_o` is 1, nor that it holds only when `ready_i` stays 1.
- Why it matters for the SVA: `as_fpu_latency` needs the exact start edge and end edge to write a fixed `##6` delay.
- Risk if the specification is not updated: An off-by-one in the property fails a correct design or passes a design one cycle slower.
- Information requested: Confirm "latency = number of clock edges from the edge that takes the request to the first edge where `valid_o` is 1, with `ready_i` held at 1 and no divide in front".
- Suggested specification text: The sentence above.
- Interim handling: The plan uses the reading above and records it as an assumption of the latency property.
- Resolution: ASSUMPTION ACCEPTED (user, 2026-12-26: interim handling accepted as written)
