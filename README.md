# rv32f-fpu

Single-precision floating-point unit for RISC-V, in SystemVerilog. It is checked against Berkeley SoftFloat and TestFloat with open-source tools only.

Divide, square root and fused multiply-add are **not implemented yet**, so this is not a complete F extension.

## What it does

| Group | Instructions |
|---|---|
| Arithmetic | `fadd.s` `fsub.s` `fmul.s` |
| Conversion | `fcvt.w.s` `fcvt.wu.s` `fcvt.s.w` `fcvt.s.wu` |
| Compare | `feq.s` `flt.s` `fle.s` `fmin.s` `fmax.s` |
| Other | `fsgnj.s` `fsgnjn.s` `fsgnjx.s` `fclass.s` |

- All five rounding modes, subnormal inputs and outputs in hardware, and the `fflags` bits.
- RISC-V rules: canonical NaN `0x7fc00000`, underflow detected after rounding, saturating conversions.
- One operation per cycle, 5 cycles latency, results in order, valid/ready on both sides, and a tag that travels with each operation.

## Pipeline

```text
S1  classify operands, align the smaller addend, resolve NaN / infinity / compare / sign cases
S2  add, multiply, or shift for float-to-integer
S3  count leading zeros, choose the shift
S4  shift
S5  round and pack
```

Subnormal operands go through the multiplier without normalising first. S3 and S4 handle every leading zero in one place, for products, sums and integers.

| File | Contents |
|---|---|
| `rtl/rv32f_fpu.sv` | top level and pipeline |
| `rtl/fpu_direct.sv` | results that need no rounding |
| `rtl/fpu_norm_ctrl.sv`, `rtl/fpu_norm_shift.sv` | normalisation |
| `rtl/fpu_classify.sv`, `rtl/fpu_pkg.sv` | operand fields, shared types |

The core must resolve the dynamic rounding mode (`rm` = 111) from `frm`, and trap on the reserved values, before issuing.

## Verification

| Test | Command | Result |
|---|---|---|
| TestFloat level 1 | `make testfloat` | 50 of 50 runs pass, 1,403,640 vectors |
| TestFloat level 2 | `make testfloat-full` | 50 of 50 runs pass, 225,128,760 vectors |
| Random mix of all operations | `make rand SEED=1` to `SEED=4` | 4 x 20,000,000 operations pass |
| Bug injection | `make bugs` | 20 of 20 bugs caught |

- The 50 TestFloat runs are 10 operations in 5 rounding modes. TestFloat has no vectors for min/max, sign injection and `fclass`. The random test checks those against a small model in `tb/tb_fpu.cpp`.
- Every test stalls input and output at random and checks result, flags, tag, order, and that a stalled output stays stable.
- The random test fails if it misses any operation and rounding mode pair, or any pair of operand classes for the 14 operations that read a float.
- `scripts/bug_injection.py` puts one bug at a time into a copy of the RTL and expects the random test to fail.

Not done: formal proof, exhaustive single-operand tests, gate-level simulation, and a run on a real board.

## Size and speed

Lattice ECP5-25F, speed grade 6, Yosys 0.33 and nextpnr 0.6, ports registered (`make synth`):

| | |
|---|---|
| Fmax after place and route, 3 seeds | 60.1 to 62.5 MHz |
| Logic cells (`TRELLIS_COMB`) | 3,169 |
| Flip-flops | 459 |
| 18x18 multipliers | 4 |

Cells and flip-flops include the wrapper that registers the ports. These are place-and-route estimates, not board measurements. The first version had 4 stages and reached 32 MHz, because leading-zero count, exponent compare and shift were in one cycle. The slowest path is now operand alignment in S1.

## Running

Ubuntu 24.04:

```bash
sudo apt install verilator g++ make git python3 yosys nextpnr-ecp5
make          # lint, TestFloat level 1, random test
```

The first run downloads SoftFloat and TestFloat at pinned commits into `build/`.

## Plan

1. `fdiv.s` and `fsqrt.s`, iterative, next to the pipeline
2. `fmadd.s` family
3. Connect to an RV32IM core and run the riscv-tests `rv32uf` programs

## References

- RISC-V Unprivileged ISA, F extension
- [Berkeley SoftFloat](https://github.com/ucb-bar/berkeley-softfloat-3) and [TestFloat](https://github.com/ucb-bar/berkeley-testfloat-3) by John R. Hauser
- [IRIS SPARC V8 FPU](https://github.com/jirgais/iris-sparc-fpu) by Jiri Gaisler gave the idea for the project and for testing with TestFloat. IRIS is GPL-2.0 and no code was taken from it.

## License

MIT, see [LICENSE](LICENSE).
