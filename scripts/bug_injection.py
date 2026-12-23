#!/usr/bin/env python3
"""Checks that the testbench can fail: puts one bug at a time into a copy of the RTL, builds it,
and expects the random test to report a mismatch."""
import concurrent.futures as cf
import os
import pathlib
import shutil
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "build" / "bugs"
TOP, DIR, CTRL, SHIFT = "rv32f_fpu.sv", "fpu_direct.sv", "fpu_norm_ctrl.sv", "fpu_norm_shift.sv"
ITER, SPEC = "fpu_divsqrt.sv", "fpu_fma_special.sv"

# name, file, original text (must occur exactly once), replacement
BUGS = [
    ("align_no_sticky", TOP, "s_shifted[0] | (|s_lost)", "s_shifted[0]"),
    ("align_limit", TOP, "align_sh = 7'd77", "align_sh = 7'd70"),
    ("addend_on_top_exp", TOP, "exp2_q <= exp1_q - gap1_q", "exp2_q <= exp1_q"),
    ("exact_zero_sign", TOP, "rm2_q == fpu_pkg::RDN : sign2_q", "1'b0 : sign2_q"),
    ("negative_sum_sign", TOP, "sign3_q <= !sign2_q", "sign3_q <= sign2_q"),
    ("product_truncated", TOP, "x1_q * y1_q;", "(x1_q * y1_q) & ~48'd1;"),
    ("nmsub_product_sign", TOP, "m_sign ^ (op_i == fpu_pkg::OP_NMSUB || ", "m_sign ^ ("),
    ("msub_addend_sign", TOP, "c_sign ^ (op_i == fpu_pkg::OP_MSUB || ", "c_sign ^ ("),
    ("mul_zero_sign", TOP, "s_sign = p_sign;", "s_sign = 1'b0;"),
    ("mul_bias", TOP, "signed'({3'd0, m_exp}) - 11'sd127;", "signed'({3'd0, m_exp}) - 11'sd126;"),
    ("zero_product_exp", TOP, "(p_zero || s_zero) ? 11'sd0 : gap", "s_zero ? 11'sd0 : gap"),
    ("rne_ties_up", TOP, "round_up = guard && (lsb || sticky)", "round_up = guard"),
    ("rup_ignores_sticky", TOP, "round_up = !sign && (guard || sticky)", "round_up = !sign && guard"),
    ("tiny_before_round", TOP, "assign tiny = sub5_q && !(", "assign tiny = sub5_q && !(1'b0 && "),
    ("overflow_always_inf", TOP, "result_d   = to_inf ?", "result_d   = 1'b1 ?"),
    ("f2u_neg_fraction", TOP, "sign5_q ? rounded != 33'd0", "sign5_q ? 1'b1"),
    ("f2i_int_min", TOP, "rounded > 33'h0_8000_0000", "rounded >= 33'h0_8000_0000"),
    ("f2x_no_nx", TOP, "flags_d.nx = inexact;\n        result_d", "flags_d.nx = 1'b0;\n        result_d"),
    ("u2f_as_signed", TOP, "op_i == fpu_pkg::OP_I2F && a_i[31]", "is_x2f && a_i[31]"),
    ("stall_overwrite", TOP, "if (en6 && v5_q) begin", "if (v5_q) begin"),
    ("norm_no_sticky", SHIFT, "rest_o[0] | (|lost)", "rest_o[0]"),
    ("norm_subnormal_shift", CTRL, "amount_o = exp_i[6:0]", "amount_o = lz"),
    ("min_max_zero", DIR, "result_o = (lt_total ==", "result_o = (lt =="),
    ("eq_signaling", DIR, "result_o = {31'd0, eq};\n        nv_o     = any_snan", "result_o = {31'd0, eq};\n        nv_o     = any_nan"),
    ("inf_minus_inf", SPEC, "p_inf && s_inf_i && p_sign_i != s_sign_i", "1'b0"),
    ("inf_times_zero_qnan", SPEC, "inf_times_zero || inf_minus_inf;", "(inf_times_zero && !s_nan_i) || inf_minus_inf;"),
    ("div_no_sticky", ITER, "{1'b0, res_q, 19'd0, rem_q != 27'd0}", "{1'b0, res_q, 20'd0}"),
    ("sqrt_no_sticky", ITER, "{1'b0, res_q[25:0], 20'd0, rem_q != 27'd0}", "{1'b0, res_q[25:0], 21'd0}"),
    ("div_one_bit_short", ITER, "count_q <= 5'd26;", "count_q <= 5'd25;"),
    ("sqrt_parity", ITER, "exp_q[0] ?", "!exp_q[0] ?"),
    ("div_subnormal_divisor", ITER, "exp_q <= exp_q + 11'sd1", "exp_q <= exp_q"),
    ("div_not_waited", TOP, "v2_q <= v1_q && s1_done", "v2_q <= v1_q"),
    ("div_by_zero_flag", DIR, "dz_o     = !a_inf_i", "dz_o     = 1'b1"),
    ("sqrt_minus_zero", DIR, "result_o = a_i;  // sqrt(-0) = -0", "result_o = 32'd0;"),
    ("class_snan_qnan", DIR, "result_o[8] = a_snan_i", "result_o[8] = a_nan_i"),
]


def run(bug):
    name, file, old, new = bug
    work = OUT / name
    shutil.rmtree(work, ignore_errors=True)
    shutil.copytree(ROOT / "rtl", work / "rtl")
    src = (work / "rtl" / file).read_text()
    if src.count(old) != 1:
        return name, "ERROR", f"pattern occurs {src.count(old)} times"
    (work / "rtl" / file).write_text(src.replace(old, new))
    build = subprocess.run(["make", "-s", "WARN=-Wno-lint", f"RTL_DIR={work}/rtl", f"OBJ={work}/obj", f"TB={work}/tb_fpu", f"{work}/tb_fpu"],
                           cwd=ROOT, capture_output=True, text=True)
    if build.returncode:
        return name, "ERROR", "build failed: " + build.stderr[-300:]
    sim = subprocess.run([f"{work}/tb_fpu", "rand", "3000000"], capture_output=True, text=True)
    first = next((l for l in sim.stdout.splitlines() if l.startswith("FAIL")), "")
    if sim.returncode == 1 and first:
        return name, "CAUGHT", first
    return name, "MISSED", sim.stdout.strip()[-100:]


# The unmodified RTL must pass the same test, otherwise "caught" means nothing.
clean = subprocess.run([ROOT / "build/tb_fpu", "rand", "3000000"], capture_output=True, text=True)
if clean.returncode:
    sys.exit("the unmodified RTL fails:\n" + clean.stdout)
with cf.ThreadPoolExecutor(os.cpu_count()) as pool:
    results = list(pool.map(run, BUGS))
for r in results:
    print("%-22s %-7s %s" % r)
caught = sum(r[1] == "CAUGHT" for r in results)
print(f"{caught} of {len(BUGS)} bugs caught")
sys.exit(caught != len(BUGS))
