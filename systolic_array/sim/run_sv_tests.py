import argparse
import os
import shutil
from pathlib import Path
import subprocess

sim_dir = Path(__file__).resolve().parent
rtl_dir = sim_dir.parent / "rtl"
build_dir = sim_dir / "sim_build" / "pe"

parser = argparse.ArgumentParser(description="Run the processing element SV testbench")
parser.add_argument("--sim", choices=["iverilog", "verilator"], default="iverilog")
args = parser.parse_args()

build_dir.mkdir(parents=True, exist_ok=True)
sources = [str(rtl_dir / "processing_element.sv"), str(sim_dir / "tb_processing_element.sv")]

if args.sim == "iverilog":
    output = build_dir / "pe_test.vvp"
    subprocess.run(["iverilog", "-g2012", "-s", "tb_processing_element",
                    "-o", str(output), *sources], cwd=build_dir, check=True)
    subprocess.run(["vvp", str(output)], cwd=build_dir, check=True)
else:
    verilator = shutil.which("verilator") or shutil.which("verilator-cli")
    if verilator is None:
        raise SystemExit("Verilator is not installed or not on PATH")
    subprocess.run([verilator, "--binary", "--timing", "--assert", "--trace",
                    "--top-module", "tb_processing_element",
                    "-Wno-fatal", "-CFLAGS", "-std=c++20", "--Mdir", str(build_dir / "obj_dir"),
                    *sources], cwd=build_dir, check=True)
    exe = "Vtb_processing_element.exe" if os.name == "nt" else "Vtb_processing_element"
    subprocess.run([str(build_dir / "obj_dir" / exe)], cwd=build_dir, check=True)

