"""Reference model for rv32f_fpu: RISC-V F extension (Unprivileged ISA 20250508, chapter 20).

Rounded arithmetic comes from Berkeley SoftFloat built with SPECIALIZE_TYPE=RISCV, loaded with ctypes.
Sign injection, min/max, compare and classify are written here from the specification text.
"""
import ctypes
import os
from pathlib import Path

OPS = ["ADD", "SUB", "MUL", "SGNJ", "SGNJN", "SGNJX", "MIN", "MAX", "EQ", "LT", "LE", "CLASS",
       "F2I", "F2U", "I2F", "U2F", "DIV", "SQRT", "MADD", "MSUB", "NMSUB", "NMADD"]
OP = {n: i for i, n in enumerate(OPS)}
CANON_NAN = 0x7FC00000
NV, DZ, OF, UF, NX = 16, 8, 4, 2, 1  # fflags bits, the same values as SoftFloat's flags

_lib = os.environ.get("SOFTFLOAT_SO") or str(
    Path(__file__).resolve().parents[2] / "build/berkeley/berkeley-softfloat-3/build/Linux-x86_64-GCC-PIC/libsoftfloat.so")
sf = ctypes.CDLL(_lib)


class F32(ctypes.Structure):
    _fields_ = [("v", ctypes.c_uint32)]


_rm = ctypes.c_uint8.in_dll(sf, "softfloat_roundingMode")
_tiny = ctypes.c_uint8.in_dll(sf, "softfloat_detectTininess")
_exc = ctypes.c_uint8.in_dll(sf, "softfloat_exceptionFlags")
for name in ("f32_add", "f32_sub", "f32_mul", "f32_div"):
    getattr(sf, name).restype, getattr(sf, name).argtypes = F32, [F32, F32]
sf.f32_sqrt.restype, sf.f32_sqrt.argtypes = F32, [F32]
sf.f32_mulAdd.restype, sf.f32_mulAdd.argtypes = F32, [F32, F32, F32]
for name in ("f32_eq", "f32_lt", "f32_le", "f32_lt_quiet"):
    getattr(sf, name).restype, getattr(sf, name).argtypes = ctypes.c_bool, [F32, F32]
sf.f32_to_i32.restype, sf.f32_to_i32.argtypes = ctypes.c_int32, [F32, ctypes.c_uint8, ctypes.c_bool]
sf.f32_to_ui32.restype, sf.f32_to_ui32.argtypes = ctypes.c_uint32, [F32, ctypes.c_uint8, ctypes.c_bool]
sf.i32_to_f32.restype, sf.i32_to_f32.argtypes = F32, [ctypes.c_int32]
sf.ui32_to_f32.restype, sf.ui32_to_f32.argtypes = F32, [ctypes.c_uint32]


def is_nan(x):
    return (x & 0x7F800000) == 0x7F800000 and (x & 0x7FFFFF) != 0


def is_snan(x):
    return is_nan(x) and not (x & 0x400000)


def fclass(x):
    """Section 20.9 table: bit 0 -inf ... bit 9 quiet NaN."""
    s, e, m = x >> 31, (x >> 23) & 0xFF, x & 0x7FFFFF
    if e == 0xFF:
        if m:
            return 1 << (9 if m & 0x400000 else 8)
        return 1 << (7 if not s else 0)
    if e == 0:
        if m == 0:
            return 1 << (4 if not s else 3)
        return 1 << (5 if not s else 2)
    return 1 << (6 if not s else 1)


def ref(op, rm, a, b, c=0):
    """Expected (result, fflags) for one operation."""
    _rm.value, _tiny.value, _exc.value = rm, 1, 0  # RISC-V detects tininess after rounding
    A, B, C = F32(a), F32(b), F32(c)
    n = OPS[op]
    if n in ("ADD", "SUB", "MUL", "DIV"):
        r = getattr(sf, "f32_" + n.lower())(A, B).v
    elif n == "SQRT":
        r = sf.f32_sqrt(A).v
    elif n in ("MADD", "MSUB", "NMSUB", "NMADD"):
        neg_p, neg_c = n in ("NMSUB", "NMADD"), n in ("MSUB", "NMADD")
        r = sf.f32_mulAdd(F32(a ^ (neg_p << 31)), B, F32(c ^ (neg_c << 31))).v
    elif n in ("SGNJ", "SGNJN", "SGNJX"):
        sb = {"SGNJ": b >> 31, "SGNJN": (~b >> 31) & 1, "SGNJX": (a ^ b) >> 31}[n]
        return (a & 0x7FFFFFFF) | (sb << 31), 0
    elif n in ("MIN", "MAX"):
        fl = NV if is_snan(a) or is_snan(b) else 0
        if is_nan(a) and is_nan(b):
            return CANON_NAN, fl
        if is_nan(a) or is_nan(b):
            return (b if is_nan(a) else a), fl
        a_lt = sf.f32_lt_quiet(A, B) or (a == 0x80000000 and b == 0)  # -0 is below +0
        return (a if a_lt == (n == "MIN") else b), fl
    elif n == "EQ":
        r = int(sf.f32_eq(A, B))
    elif n in ("LT", "LE"):
        r = int(getattr(sf, "f32_" + n.lower())(A, B))
    elif n == "CLASS":
        return fclass(a), 0
    elif n == "F2I":
        r = sf.f32_to_i32(A, rm, True) & 0xFFFFFFFF
    elif n == "F2U":
        r = sf.f32_to_ui32(A, rm, True)
    elif n == "I2F":
        r = sf.i32_to_f32(ctypes.c_int32(a).value).v
    elif n == "U2F":
        r = sf.ui32_to_f32(a).v
    return r, _exc.value


def latency_bounds(op, a, b):
    """(min, max) cycles from the README latency table."""
    n = OPS[op]
    if n not in ("DIV", "SQRT"):
        return 6, 6
    ops = (a, b) if n == "DIV" else (a,)
    if any((x & 0x7FFFFFFF) == 0 or (x >> 23) & 0xFF == 0xFF for x in ops) or (n == "SQRT" and a >> 31):
        return 6, 6  # zero, infinite or NaN operand, or negative square root operand
    if any((x >> 23) & 0xFF == 0 for x in ops):
        return 6, 58 if n == "DIV" else 57  # subnormal operand
    return (35, 35) if n == "DIV" else (34, 34)
