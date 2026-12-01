#!/usr/bin/env python3
"""Measure frame-0 cost of claim-handler variants on the periodic benchmark.

Builds sw/benchmarks start.S/kernels.c (KIND=5) with experimental trap-handler
macros, runs the three claim-miss fault tuples of the Monte Carlo pilot on xsim,
and writes docs/data/defer-latency/claim-fix.{json,csv}. Run from the project root
with XILINX_VIVADO set; one Vivado session at a time (shared xsim snapshot name).
"""
import csv, json, os, re, subprocess, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT.parents[2] / "docs/data/defer-latency"
WORK = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else ROOT / "build/claim-fix"
vivado = Path(os.environ["XILINX_VIVADO"])
prefix = os.environ.get("RISCV_PREFIX", str(vivado / "gnu/riscv/lin/bin/riscv64-unknown-elf-"))
SRC = ROOT / "sw/benchmarks"
VARIANTS = {  # name -> (BENCH_MODE, gcc defines)
    "imm": (1, []),
    "claim-base": (2, []),
    "claim-clearpend": (2, ["-DTRAP_CLEAR_PEND"]),
    "claim-holdcomplete": (2, ["-DTRAP_HOLD_COMPLETE"]),
    "claim-min": (2, ["-DTRAP_MINIMAL"]),
    "claim-min-clearpend": (2, ["-DTRAP_MINIMAL", "-DTRAP_CLEAR_PEND"]),
}
FAULTS = {  # Monte Carlo trials that missed under claim
    "rf0003": (2, 14, 24, 389),
    "rf0005": (2, 15, 26, 434),
    "rf0007": (0, 14, 14, 298),
}
flags = ["-march=rv32imac_zicsr_zifencei", "-mabi=ilp32", "-O2", "-ffreestanding", "-fno-builtin",
         "-msmall-data-limit=0", "-nostdlib", "-nostartfiles", "-mno-relax", "-Wl,--build-id=none",
         "-T" + str(SRC / "link.ld")]
img = WORK / "images"
img.mkdir(parents=True, exist_ok=True)
cases = []
for name, (mode, defs) in VARIANTS.items():
    elf = WORK / f"{name}.elf"
    subprocess.run([prefix + "gcc", *flags, "-DKIND=5", *defs, str(SRC / "start.S"), str(SRC / "kernels.c"), "-o", str(elf)],
                   check=True, env=dict(os.environ, LIBRARY_PATH="/usr/lib/x86_64-linux-gnu"))
    sym = {l.split()[2]: int(l.split()[0], 16) for l in subprocess.check_output([prefix + "nm", "--defined-only", str(elf)], text=True).splitlines() if len(l.split()) == 3}
    subprocess.run([prefix + "objcopy", "-O", "verilog", "--change-addresses=-0x80000000", str(elf), str(img / f"cf-{name}.riscv.verilog")], check=True)
    (img / f"cf-{name}.tohost").write_text(f"{sym['write_tohost']:08x}\n")
    base = (f"+BENCH +BENCH_START={sym['bench_begin']:08x} +BENCH_END={sym['bench_end']:08x} "
            f"+FRAME_START={sym['frame_begin']:08x} +FRAME_END={sym['frame_end']:08x} +BENCH_EXPECT=0 "
            f"+TB_TIMEOUT_NS=1000000 +BENCH_FRAME_CRC=a9f48115 +BENCH_MODE={mode}")
    for fname, (core, reg, bit, off) in FAULTS.items():
        cases.append(f"bench|cf-{name}-{fname}|cf-{name}|{base} +FI_TARGET=rf +FI_CORE={core} +FI_REG={reg} +FI_BIT={bit} +FI_ARM=bench +FI_TIME={off} +FI_EXPECT=any")
    cases.append(f"bench|cf-{name}-clean|cf-{name}|{base}")
(WORK / "cases.txt").write_text("\n".join(cases) + "\n")
run = WORK / "run"
subprocess.run(["rm", "-rf", str(run)])
env = dict(os.environ, PATH=str(vivado / "bin") + os.pathsep + os.environ["PATH"], LIBRARY_PATH="/usr/lib/x86_64-linux-gnu")
with (WORK / "driver.log").open("w") as log:
    subprocess.run([str(vivado / "bin/vivado"), "-mode", "batch", "-nojournal", "-nolog", "-source", "scripts/sim/run_sim.tcl",
                    "-tclargs", "-group", "all", "-cases", str(WORK / "cases.txt"), "-images", str(img), "-work", str(run)],
                   cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT)
rows = []
for logf in sorted((run / "logs").glob("cf-*.log")):
    text = logf.read_text(errors="replace")
    if "TEST_PASS" not in text or "TEST_FAIL" in text:
        raise SystemExit(f"{logf.name}: not a clean PASS")
    tag = logf.name.split("_")[0]
    variant, fault = tag[3:].rsplit("-", 1)
    frames = [dict(re.findall(r"(\w+)=(\d+)", m)) for m in re.findall(r"^\[BENCH-FRAME\] (.*)$", text, re.M)]
    traps = len(re.findall(r"TRAP #", text))
    fi = re.search(r"rcv_count=(\d+)", text)
    rows.append(dict(variant=variant, fault=fault, frame0_cycles=int(frames[0]["cycles"]), frame0_response=int(frames[0]["response"]),
                     frame0_miss=int(frames[0]["miss"]), misses=sum(int(f["miss"]) for f in frames), traps=traps,
                     recoveries=int(fi.group(1)) if fi else 0))
OUT.mkdir(parents=True, exist_ok=True)
with (OUT / "claim-fix.csv").open("w", newline="") as f:
    w = csv.DictWriter(f, list(rows[0])); w.writeheader(); w.writerows(rows)
(OUT / "claim-fix.json").write_text(json.dumps(rows, indent=1))
for r in rows:
    print(r)
