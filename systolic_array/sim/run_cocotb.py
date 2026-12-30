import argparse
import os
import shutil
from pathlib import Path
from cocotb_tools.runner import get_runner, get_results

sim_dir = Path(__file__).resolve().parent
rtl = sim_dir.parent / "rtl"
parser = argparse.ArgumentParser(description="Run the controller NumPy regression")
parser.add_argument("--sim", choices=["verilator", "icarus"], default="verilator")
args = parser.parse_args()
if args.sim == "verilator" and not shutil.which("verilator"):
    # The PyPI package installs its native executable inside the package.
    import verilator
    native_bin = Path(verilator.__file__).parent / "bin"
    os.environ["PATH"] = str(native_bin) + os.pathsep + os.environ["PATH"]
runner = get_runner(args.sim)
build_dir = sim_dir / "sim_build" / f"cocotb_{args.sim}"
runner.build(
    sources=[rtl / name for name in ("processing_element.sv", "systolic_array_4x4.sv",
                                     "input_scheduler.sv", "systolic_controller.sv")],
    hdl_toplevel="systolic_controller",
    build_dir=build_dir,
    timescale=("1ns", "1ps"),
    build_args=["-Wno-fatal"] if args.sim == "verilator" else [],
)
results = runner.test(hdl_toplevel="systolic_controller", test_module="test_controller",
                      test_dir=sim_dir, build_dir=build_dir)
tests, failed = get_results(results)
if not tests or failed:
    raise SystemExit(f"cocotb regression failed: {failed}/{tests}")
