# rv32f-fpu

[![ci](https://github.com/NguyenDinhNhatNguyen/rv32f-fpu/actions/workflows/ci.yml/badge.svg)](https://github.com/NguyenDinhNhatNguyen/rv32f-fpu/actions/workflows/ci.yml)

Single-precision floating-point unit for RISC-V, in SystemVerilog. It is checked against Berkeley SoftFloat and TestFloat with open-source tools only.

It covers every computational instruction of the F extension. Loads, stores, `fmv`, the register file and the `fcsr` register belong to the core and are not here.

## What it does

| Group | Instructions |
|---|---|
| Arithmetic | `fadd.s` `fsub.s` `fmul.s` `fdiv.s` `fsqrt.s` |
| Fused | `fmadd.s` `fmsub.s` `fnmsub.s` `fnmadd.s` |
| Conversion | `fcvt.w.s` `fcvt.wu.s` `fcvt.s.w` `fcvt.s.wu` |
| Compare | `feq.s` `flt.s` `fle.s` `fmin.s` `fmax.s` |
| Other | `fsgnj.s` `fsgnjn.s` `fsgnjx.s` `fclass.s` |

- All five rounding modes, subnormal inputs and outputs in hardware, and the `fflags` bits.
- RISC-V rules: canonical NaN `0x7fc00000`, underflow detected after rounding, saturating conversions.
- Results in order, valid/ready on both sides, and a tag that travels with each operation.

| Operation | Latency (cycles, `make latency`) | Accepts a new operation |
|---|---|---|
| `fdiv.s` | 35, up to 58 with subnormal operands | after the iteration ends |
| `fsqrt.s` | 34, up to 57 with a subnormal operand | after the iteration ends |
| everything else | 6 | every cycle |

Divide and square root take 6 cycles when an operand is zero, infinite or NaN, or when the square root operand is negative.

## Pipeline

```mermaid
flowchart LR
  IN["valid_i, op_i, rm_i,<br/>a_i, b_i, c_i, tag_i"] --> S1
  S1["S1<br/>fpu_classify x3,<br/>fpu_direct, fpu_fma_special,<br/>alignment distance"] --> S2["S2<br/>24x24 multiply,<br/>addend shift"]
  S1 <-->|"div, sqrt"| DS["fpu_divsqrt<br/>one result bit per cycle"]
  S2 --> S3["S3<br/>77-bit add"] --> S4["S4<br/>fpu_norm_ctrl<br/>leading zeros"] --> S5["S5<br/>fpu_norm_shift"] --> S6["S6<br/>round, pack, flags"] --> OUT["valid_o, result_o,<br/>flags_o, tag_o"]
  S1 -.->|"results that need no rounding"| S6
  OUT -.->|"ready_i low holds every full stage"| S1
```

```text
S1  classify operands, compute the alignment, resolve NaN / infinity / compare / sign cases
S2  multiply, and shift the addend into place
S3  add
S4  count leading zeros, choose the shift
S5  shift
S6  round and pack
```

There is one arithmetic path, `a*b + c`, 77 bits wide and rounded once. Add and sub use a factor of 1, mul uses an addend of 0, and conversions reuse the addend shifter. Subnormal operands go through the multiplier without normalising first. S4 and S5 handle every leading zero in one place.

`fdiv.s` and `fsqrt.s` wait in S1 while an iterative unit produces one result bit per cycle, with one subtractor for both. The result then enters S2 like any other, so rounding is shared. Operations behind them wait, which keeps the results in order without a reorder buffer.

| File | Contents |
|---|---|
| `rtl/rv32f_fpu.sv` | top level and pipeline |
| `rtl/fpu_direct.sv`, `rtl/fpu_fma_special.sv` | results that need no rounding, NaN and infinity cases |
| `rtl/fpu_divsqrt.sv` | iterative divide and square root |
| `rtl/fpu_norm_ctrl.sv`, `rtl/fpu_norm_shift.sv` | normalisation |
| `rtl/fpu_classify.sv`, `rtl/fpu_pkg.sv` | operand fields, shared types |

## Interface

| Port | Meaning |
|---|---|
| `clk_i`, `rst_ni` | clock, asynchronous active-low reset |
| `valid_i`, `ready_o` | a request is taken on a clock edge where both are 1 |
| `op_i` | operation, `fpu_pkg::op_e` |
| `rm_i` | rounding mode, same encoding as the instruction field |
| `a_i`, `b_i`, `c_i` | `rs1`, `rs2`, `rs3`. Only the fused operations use `c_i` |
| `tag_i`, `tag_o` | returned with the result, `TAG_W` bits (default 5) |
| `valid_o`, `ready_i` | a result is taken on a clock edge where both are 1 |
| `result_o`, `flags_o` | result, and flags in `fflags` order (NV DZ OF UF NX) |

There is no input to cancel an operation in flight. The core must resolve the dynamic rounding mode (`rm` = 111) from `frm`, and trap on the reserved values, before issuing.

## Verification

| Test | Command | Result |
|---|---|---|
| TestFloat level 1 | `make testfloat` | 65 of 65 runs pass, 32,305,200 vectors |
| TestFloat level 2 | `make testfloat-full` | 65 of 65 runs pass, 293,319,960 vectors |
| Square root, all 2^24 significand and exponent-parity pairs, 5 rounding modes | `make sqrt-all` | 5 x 16,777,216 operations pass |
| Random mix of all operations | `make rand SEED=1` to `SEED=4` | 4 x 50,000,000 operations pass (`COUNT=50000000`) |
| Bug injection | `make bugs` | 35 of 35 bugs caught |
| cocotb testbench: directed, random, latency | `make cocotb` | 3 of 3 tests pass: 20,966 directed and 20,000 random operations, 880 latency checks. It catches the same 35 of 35 bugs |

- The 65 TestFloat runs are 13 operations in 5 rounding modes. `fmadd.s` stays at level 1 in the full run, because level 2 has far too many three-operand vectors. TestFloat has no vectors for min/max, sign injection and `fclass`. The random test checks those against a small model in `tb/tb_fpu.cpp`, and the other three fused operations against SoftFloat.
- `tb/cocotb/` is a second testbench, written apart from `tb/tb_fpu.cpp`. Python drives both handshakes. Expected values come from SoftFloat through `ctypes`, and sign injection, min/max, compare and `fclass` are written from the RISC-V manual. Its latency test checks each operation against the latency table above.
- Every test except `make latency` stalls input and output at random and checks result, flags, tag, order, and that a stalled output stays stable.
- The random test fails if it misses any operation and rounding mode pair, any pair of operand classes, or any triple of classes for the fused operations.
- `scripts/bug_injection.py` puts one bug at a time into a copy of the RTL and expects the random test to fail.

Formal: SymbiYosys and Q3AFORMAL check 13 assertions on reset, handshake, order, latency, and every result that RISC-V fixes without rounding. Two are proven, the rest pass bounded checks, none fail. Rounded arithmetic results are left to TestFloat. Plan, properties and results are in [`formal/`](formal/), see [the report](formal/rv32f_fpu_formal_report.md).

Not done: an unbounded proof of the result properties, exhaustive tests of the conversions, gate-level simulation, and a run on a real board.

## Size and speed

Lattice ECP5-25F, speed grade 6, Yosys 0.33 and nextpnr 0.6, ports registered (`make synth`):

| | |
|---|---|
| Fmax after place and route, 3 seeds | 64.6 to 68.8 MHz |
| Logic cells (`TRELLIS_COMB`) | 5,318 |
| Flip-flops | 845 |
| 18x18 multipliers | 4 |

Cells and flip-flops include the wrapper that registers the ports. These are place-and-route estimates, not board measurements. The first version had 4 stages and reached 32 MHz, because leading-zero count, exponent compare and shift were in one cycle. The slowest path now is the addend shift in S2.

Physical design (sky130): RTL to GDS on sky130hd with OpenROAD-flow-scripts, clean in ss/tt/ff at 16.5 ns (60.6 MHz), DRC and LVS clean. See [`pd/README.md`](pd/README.md).

Design for test (sky130): full scan, 688 of 688 flops on 2 chains of 344, scan-chain test and functional equivalence pass, 97.54 % stuck-at coverage on Quaigh's fault model (2057 patterns). See [`dft/README.md`](dft/README.md).

## Running

Ubuntu 24.04:

```bash
sudo apt install verilator g++ make git python3 yosys nextpnr-ecp5
make          # lint, TestFloat level 1, random test
```

The first run downloads SoftFloat and TestFloat at pinned commits into `build/`.

cocotb, with OSS CAD Suite on the path (its Python includes cocotb):

```bash
make cocotb   # about 15 seconds; N=<count> sets the length of the random test
```

Formal, with [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build) on the path:

```bash
cd formal/sby
sby -f rv32f_fpu.sby cover          # all 14 covers, about 2 minutes
sby -f rv32f_fpu_each.sby a_order   # one assertion; task names are a_<name>
```

## Plan

1. Connect to an RV32IM core and run the riscv-tests `rv32uf` programs
2. Run on an FPGA board

## References

- [RISC-V Unprivileged ISA](https://github.com/riscv/riscv-isa-manual/releases/tag/20250508), F extension
- [Berkeley SoftFloat](https://github.com/ucb-bar/berkeley-softfloat-3) and [TestFloat](https://github.com/ucb-bar/berkeley-testfloat-3) by John R. Hauser
- [IRIS SPARC V8 FPU](https://github.com/jirgais/iris-sparc-fpu) by Jiri Gaisler gave the idea for the project and for testing with TestFloat. IRIS is GPL-2.0 and no code was taken from it.

## License

MIT, see [LICENSE](LICENSE).
