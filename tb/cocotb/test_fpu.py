"""cocotb tests for rv32f_fpu. Expected values come from fpu_ref.py, never from the RTL."""
import os
import random
from collections import Counter, deque

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, ReadOnly

from fpu_ref import NV, OP, OPS, latency_bounds, ref

SPECIALS = [0x00000000, 0x80000000, 0x7F800000, 0xFF800000, 0x7FC00000, 0x7FA00000, 0xFFC00001,
            0x00000001, 0x007FFFFF, 0x00800000, 0x7F7FFFFF, 0x3F800000, 0xBF800000, 0x4F000000,
            0x4F800000, 0xCF000000, 0x3F000000, 0x3FC00000, 0xBF400000]
INTS = [0, 1, 0xFFFFFFFF, 1 << 24, (1 << 24) + 1, 0x7FFFFFFF, 0x80000000, 0x80000001, 0x01000003]
ROUNDED = {"ADD", "SUB", "MUL", "DIV", "SQRT", "F2I", "F2U", "I2F", "U2F", "MADD", "MSUB", "NMSUB", "NMADD"}
FMA = {"MADD", "MSUB", "NMSUB", "NMADD"}
SEED = int(os.environ.get("SEED", "1"))


def u(sig):
    v = sig.value
    return v.to_unsigned() if hasattr(v, "to_unsigned") else int(v)


async def reset(dut):
    Clock(dut.clk_i, 10, unit="ns").start()
    dut.rst_ni.value, dut.valid_i.value, dut.ready_i.value = 0, 0, 0
    for _ in range(3):
        await FallingEdge(dut.clk_i)
    dut.rst_ni.value = 1


async def run_ops(dut, items, p_in=0.7, p_out=0.7, one_at_a_time=False, seed=SEED):
    """Drive items (op, rm, a, b, c) through the handshakes and check every result.

    Inputs change on the falling edge, both handshakes are sampled before the next rising edge.
    """
    rng = random.Random(seed)
    todo, exp = deque(items), deque()
    cur, stall, cycle, tag = None, None, 0, 0
    errors, lat_err, cover = [], [], Counter()
    while todo or cur or exp:
        await FallingEdge(dut.clk_i)
        if cur is None and todo and not (one_at_a_time and exp):
            cur = todo.popleft() + (tag,)
            tag = (tag + 1) % 32
            cur_valid = False
        if cur is not None:
            cur_valid = cur_valid or rng.random() < p_in  # once raised, valid_i stays up until taken
            op, rm, a, b, c, t = cur
            dut.op_i.value, dut.rm_i.value, dut.a_i.value, dut.b_i.value, dut.c_i.value, dut.tag_i.value = op, rm, a, b, c, t
        dut.valid_i.value = int(cur is not None and cur_valid)
        dut.ready_i.value = int(rng.random() < p_out)
        await ReadOnly()
        cycle += 1
        vo, ri = u(dut.valid_o), u(dut.ready_i)
        out = (u(dut.result_o), u(dut.flags_o), u(dut.tag_o)) if vo else None
        if stall is not None and out != stall:
            errors.append(f"cycle {cycle}: stalled output changed from {stall} to {out}")
        stall = out if vo and not ri else None
        if vo and exp and exp[0][-1] is None:
            exp[0][-1] = cycle  # first cycle this result is visible
        if vo and ri:
            if not exp:
                errors.append(f"cycle {cycle}: result {out} with no request outstanding")
            else:
                op, rm, a, b, c, t, want, t_in, t_out = exp.popleft()
                got = out
                if got != (want[0], want[1], t):
                    errors.append(f"{OPS[op]} rm={rm} a={a:08x} b={b:08x} c={c:08x} tag={t}: "
                                  f"got {got[0]:08x}/{got[1]:05b}/tag {got[2]}, want {want[0]:08x}/{want[1]:05b}")
                if OPS[op] in FMA and {a & 0x7FFFFFFF, b & 0x7FFFFFFF} == {0, 0x7F800000} and not got[1] & NV:
                    errors.append(f"{OPS[op]} inf*0 + {c:08x}: NV not set (RISC-V 20.6)")
                lo, hi = latency_bounds(op, a, b)
                if one_at_a_time and not lo <= t_out - t_in <= hi:
                    lat_err.append(f"{OPS[op]} a={a:08x} b={b:08x}: {t_out - t_in} cycles, want {lo}..{hi}")
                cover[(OPS[op], rm)] += 1
                for bit, name in enumerate("XUODV"):  # NX UF OF DZ NV
                    if want[1] >> bit & 1:
                        cover[(OPS[op], "flag_" + name)] += 1
        if cur is not None and cur_valid and u(dut.ready_o):
            op, rm, a, b, c, t = cur
            exp.append([op, rm, a, b, c, t, ref(op, rm, a, b, c), cycle, None])
            cur = None
        if cycle > 200 * (len(items) + 10):
            errors.append("timeout: results stopped coming")
            break
    for e in (errors + lat_err)[:15]:
        dut._log.error(e)
    return errors + lat_err, cover


def rand_operand(rng, op):
    if OPS[op] in ("I2F", "U2F"):
        k = rng.random()
        return rng.choice(INTS) if k < 0.2 else rng.getrandbits(25) if k < 0.5 else rng.getrandbits(32)
    k = rng.random()
    if k < 0.2:
        return rng.choice(SPECIALS)
    if k < 0.4:
        return rng.getrandbits(32)
    if k < 0.5:
        return rng.getrandbits(1) << 31 | rng.getrandbits(23)  # subnormal or zero
    return rng.getrandbits(1) << 31 | rng.randint(100, 160) << 23 | rng.getrandbits(23)


@cocotb.test()
async def test_directed(dut):
    """Every pair of special operands for each operation, all rounding modes where rounding applies."""
    await reset(dut)
    items = []
    for n, op in OP.items():
        rms = range(5) if n in ROUNDED else [0]
        if n in ("I2F", "U2F"):
            items += [(op, rm, a, 0, 0) for a in INTS for rm in rms]
        elif n in ("SQRT", "CLASS", "F2I", "F2U"):
            items += [(op, rm, a, 0, 0) for a in SPECIALS for rm in rms]
        elif n in FMA:
            items += [(op, 0, a, b, c) for a in SPECIALS for b in SPECIALS
                      for c in (0, 0x80000000, 0x7F800000, 0x7FC00000, 0x7FA00000, 0x3F800000)]
        else:
            items += [(op, rm, a, b, 0) for a in SPECIALS for b in SPECIALS for rm in rms]
    # Addend far below the product: it only reaches the result through the sticky bit.
    items += [(OP[n], rm, 0x3F800001, 0x3F800001, s << 31 | (127 - gap) << 23 | 1)
              for n in ("MADD", "MSUB") for gap in range(20, 110) for s in (0, 1) for rm in range(5)]
    errors, _ = await run_ops(dut, items)
    dut._log.info(f"directed: {len(items)} operations, {len(errors)} errors")
    assert not errors


@cocotb.test()
async def test_random(dut):
    """Random mix of all 22 operations and 5 rounding modes with random stalls on both sides."""
    await reset(dut)
    rng = random.Random(SEED)
    n = int(os.environ.get("N", "20000"))
    items = []
    for _ in range(n):
        op = rng.randrange(len(OPS))
        items.append((op, rng.randrange(5), rand_operand(rng, op), rand_operand(rng, op), rand_operand(rng, op)))
    errors, cover = await run_ops(dut, items, p_in=rng.uniform(0.5, 1), p_out=rng.uniform(0.5, 1))
    missing = [f"{o} rm={r}" for o in OPS for r in (range(5) if o in ROUNDED else [0]) if not cover[(o, r)]]
    flags = {f: sum(v for (o, k), v in cover.items() if k == "flag_" + f) for f in "VDOUX"}
    dut._log.info(f"random: {n} operations, {len(errors)} errors, flags seen {flags}, op/rm bins missing {missing}")
    assert not errors
    assert not missing, f"coverage holes: {missing}"
    assert all(flags.values()), f"a flag was never raised: {flags}"


@cocotb.test()
async def test_latency(dut):
    """One operation at a time, no output stall: cycles from request taken to result visible."""
    await reset(dut)
    rng = random.Random(SEED + 1)
    items = [(op, rng.randrange(5), rand_operand(rng, op), rand_operand(rng, op), rand_operand(rng, op))
             for op in range(len(OPS)) for _ in range(40)]
    errors, _ = await run_ops(dut, items, p_in=1, p_out=1, one_at_a_time=True)
    dut._log.info(f"latency: {len(items)} operations, {len(errors)} errors")
    assert not errors
