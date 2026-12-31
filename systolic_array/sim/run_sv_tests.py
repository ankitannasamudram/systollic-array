import argparse
import os
import shutil
from pathlib import Path
import subprocess

sim_dir = Path(__file__).resolve().parent
rtl_dir = sim_dir.parent / "rtl"
tests = {
    "pe": ("tb_processing_element", ["processing_element.sv"]),
    "array": ("tb_systolic_array", ["processing_element.sv", "systolic_array_4x4.sv"]),
    "controller": ("tb_systolic_controller", ["processing_element.sv", "systolic_array_4x4.sv", "input_scheduler.sv", "systolic_controller.sv"]),
    "ethernet": ("tb_ethernet_matrix_bridge", ["processing_element.sv", "systolic_array_4x4.sv", "input_scheduler.sv", "systolic_controller.sv", "ethernet_matrix_bridge.sv"]),
    "rmii": ("tb_systolic_rmii_top", ["processing_element.sv", "systolic_array_4x4.sv", "input_scheduler.sv", "systolic_controller.sv", "ethernet_matrix_bridge.sv", "rmii_matrix_mac.sv", "systolic_rmii_top.sv"]),
    "phy_reset": ("tb_phy_reset_sequencer", ["phy_reset_sequencer.sv"]),
    "scheduler": ("tb_input_scheduler", ["processing_element.sv", "systolic_array_4x4.sv", "input_scheduler.sv"]),
}

parser = argparse.ArgumentParser(description="Run self-checking SystemVerilog tests")
parser.add_argument("--sim", choices=["iverilog", "verilator"], default="iverilog")
parser.add_argument("--test", choices=["all", *tests], default="all")
args = parser.parse_args()

for name in tests if args.test == "all" else [args.test]:
    top, rtl_sources = tests[name]
    build_dir = sim_dir / "sim_build" / name
    build_dir.mkdir(parents=True, exist_ok=True)
    sources = [str(rtl_dir / source) for source in rtl_sources]
    sources.append(str(sim_dir / f"{top}.sv"))

    if args.sim == "iverilog":
        output = build_dir / f"{top}.vvp"
        subprocess.run(["iverilog", "-g2012", "-s", top,
                        "-o", str(output), *sources], cwd=build_dir, check=True)
        subprocess.run(["vvp", str(output)], cwd=build_dir, check=True)
    else:
        verilator = shutil.which("verilator") or shutil.which("verilator-cli")
        if verilator is None:
            raise SystemExit("Verilator is not installed or not on PATH")
        verilator = str(Path(verilator).resolve())
        subprocess.run([verilator, "--binary", "--timing", "--assert", "--trace",
                        "--top-module", top, "-Wno-fatal", "-CFLAGS", "-std=c++20",
                        "-j", "4", "--Mdir", str(build_dir / "obj_dir"),
                        *sources], cwd=build_dir, check=True)
        exe = f"V{top}.exe" if os.name == "nt" else f"V{top}"
        subprocess.run([str(build_dir / "obj_dir" / exe)], cwd=build_dir, check=True)
