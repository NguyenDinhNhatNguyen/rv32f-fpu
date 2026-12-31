"""Build rv32f_fpu with Verilator and run the cocotb tests. Usage: python run.py [test names]."""
import os
import sys
from pathlib import Path

from cocotb_tools.check_results import get_results
from cocotb_tools.runner import get_runner

here = Path(__file__).resolve().parent
root = here.parents[1]
rtl = Path(os.environ.get("RTL_DIR", root / "rtl"))
build = Path(os.environ.get("COCOTB_BUILD", root / "build/cocotb"))
files = ["fpu_pkg.sv", "fpu_classify.sv", "fpu_direct.sv", "fpu_fma_special.sv", "fpu_norm_ctrl.sv",
         "fpu_norm_shift.sv", "fpu_divsqrt.sv", "rv32f_fpu.sv"]

runner = get_runner("verilator")
runner.build(sources=[rtl / f for f in files], hdl_toplevel="rv32f_fpu", build_dir=build,
             build_args=["-Wno-fatal", "-Wno-lint"], always=True)
xml = runner.test(hdl_toplevel="rv32f_fpu", test_module="test_fpu", test_dir=here, build_dir=build,
                  testcase=sys.argv[1:] or None, results_xml=str(build / "results.xml"))
total, failed = get_results(xml)
sys.exit(1 if failed or not total else 0)
