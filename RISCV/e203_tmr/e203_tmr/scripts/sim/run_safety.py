#!/usr/bin/env python3
"""Build/run the integrated safety suite and publish measured waveforms.

Run from the nested hardware project root. Only CSV/JSON, selected logs and
generated SVGs are published; simulator binaries, VCD and WDB stay in build/.
"""
import argparse
import csv
import hashlib
import html
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import gzip

PROJECT = Path(__file__).resolve().parents[2]
ARCHIVE = PROJECT.parents[2]
DOCS = ARCHIVE / "docs"


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def waveform(rows, path, title, start, end):
    """Step traces from actual sampled CSV values; no resampling/interpolation."""
    signals = ["fi0", "fi1", "fi2", "pair", "suspect", "critical", "irq",
               "claim", "recover", "safe", "isolate", "reset", "domain_reset_n",
               "gpio", "cmd", "ack", "state"]
    buses = {"pair", "suspect", "state"}
    width, left, right, top, pitch = 1250, 180, 30, 100, 35
    height = top + pitch * len(signals) + 55
    scale = (width-left-right) / max(1, end-start)
    x = lambda cycle: left + (cycle-start)*scale
    escape = html.escape

    svg = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}" role="img">',
           f'<title>{escape(title)}</title>', '<rect width="100%" height="100%" fill="white"/>',
           '<g font-family="Arial,Helvetica,sans-serif" font-size="14" fill="#172b4d">',
           f'<text x="25" y="30" font-size="21" font-weight="bold">{escape(title)}</text>',
           '<text x="25" y="55">Full e203_soc_top RTL; sampled internal hfclk edges. Clock switching during reset is retained in the CSV.</text>']
    for i in range(9):
        cycle = round(start+(end-start)*i/8)
        svg += [f'<path d="M{x(cycle):.2f} 80 V{height-40}" stroke="#d9e2ec"/>',
                f'<text x="{x(cycle):.2f}" y="78" text-anchor="middle">{cycle}</text>']
    for index, signal in enumerate(signals):
        y = top+index*pitch
        svg.append(f'<text x="15" y="{y+17}">{signal}</text>')
        if index % 2 == 0:
            svg.append(f'<rect x="{left}" y="{y-3}" width="{width-left-right}" height="32" fill="#f5f8fc"/>')
        # Carry the preceding sample into the left boundary.
        selected = [row for row in rows if start <= int(row["cycle"]) <= end]
        before = [row for row in rows if int(row["cycle"]) < start]
        if before:
            selected.insert(0, dict(before[-1], cycle=str(start)))
        runs = []
        for row in selected:
            value = row[signal]
            cycle = max(start, int(row["cycle"]))
            if not runs or runs[-1][1] != value:
                runs.append((cycle, value))
        for j, (cycle, value) in enumerate(runs):
            stop = runs[j+1][0] if j+1 < len(runs) else end
            a, b = x(cycle), x(stop)
            if signal in buses or value not in {"0", "1"}:
                color = "#365c9b" if value.isdecimal() else "#b33b32"
                svg.append(f'<rect x="{a:.2f}" y="{y+2}" width="{max(0.1,b-a):.2f}" height="22" fill="none" stroke="{color}"/>')
                if b-a > 16:
                    label = format(int(value), "03b") if signal in {"pair", "suspect"} and value.isdecimal() else value
                    svg.append(f'<text x="{(a+b)/2:.2f}" y="{y+18}" text-anchor="middle">{escape(label)}</text>')
            else:
                level = y+4 if value == "1" else y+23
                svg.append(f'<path d="M{a:.2f} {level} H{b:.2f}" fill="none" stroke="#226748" stroke-width="2"/>')
                if j:
                    svg.append(f'<path d="M{a:.2f} {y+4} V{y+23}" stroke="#226748" stroke-width="2"/>')
    svg += [f'<text x="{left}" y="{height-10}">Simulation cycle; state: 0 RUN, 1 ISOLATE, 2 RESET, 3 BOOT, 4 LOCKED</text>', '</g></svg>']
    path.write_text("\n".join(svg)+"\n")


def publish(work):
    data_dir = DOCS / "data/safety"
    image_dir = DOCS / "img/safety"
    data_dir.mkdir(parents=True, exist_ok=True)
    image_dir.mkdir(parents=True, exist_ok=True)
    cases = []
    for line in (PROJECT / "sim/cases.txt").read_text().splitlines():
        if not line.startswith("safety|"):
            continue
        _, tag, image, args = line.split("|")
        logs = list((work / "logs").glob(tag+"_*.log"))
        if len(logs) != 1:
            raise RuntimeError(f"Expected exactly one log for {tag}; use a fresh work directory")
        log = logs[0]
        text = log.read_text()
        matches = re.findall(r"^\[SAFETY-RESULT\] (.*)$", text, re.M)
        passed = "TEST_PASS [SAFETY]" in text and "TEST_FAIL" not in text and len(matches) == 1
        values = {key: int(value) for key, value in re.findall(r"(\w+)=(-?\d+)", matches[0])} if matches else {}
        trace = work / "safety" / (tag+".csv")
        if not trace.exists():
            raise RuntimeError(f"No trace for {tag}")
        (data_dir / (trace.name+".gz")).write_bytes(gzip.compress(trace.read_bytes(), mtime=0))
        shutil.copy2(log, data_dir / (tag+".log"))
        cases.append(dict(tag=tag, image=image, plusargs=args, passed=passed,
                          metrics=values, log_sha256=sha(log), trace_sha256=sha(trace)))
    if not all(case["passed"] for case in cases):
        raise RuntimeError("Safety suite has failures; refusing to publish a passing summary")
    traces = {case["tag"]: list(csv.DictReader((work / "safety" / (case["tag"]+".csv")).open())) for case in cases}
    double = next(case for case in cases if case["tag"] == "safety-double-c0-c1")
    metrics = double["metrics"]
    waveform(traces[double["tag"]], image_dir / "double-fault.svg",
             "Second replica disagreement during critical service: isolate and reset",
             metrics["first"]-12, metrics["boot"]+25)
    rows = traces[double["tag"]]
    released = next(int(row["cycle"]) for row in rows if int(row["cycle"]) > metrics["boot"] and row["state"] == "0")
    waveform(rows, image_dir / "boot-release.svg", "Operational reboot: GPIO held safe until firmware ACK",
             max(metrics["boot"], released-45), released+15)
    single = traces["safety-single-c0"]
    recovery = next(int(row["cycle"]) for row in single if row["recover"] == "1")
    waveform(single, image_dir / "single-recovery.svg", "Single replica fault: critical handler completes before PLIC recovery",
             recovery-25, recovery+90)
    locked = traces["safety-boot-noack"]
    locked_cycle = next(int(row["cycle"]) for row in locked if row["state"] == "4")
    waveform(locked, image_dir / "boot-timeout.svg", "Missing boot ACK: timeout locks the system in fail-safe",
             locked_cycle-20, locked_cycle+2)
    same_wrong = next(case for case in cases if case["tag"] == "safety-same-wrong-majority")
    waveform(traces[same_wrong["tag"]], image_dir / "false-majority.svg",
             "Two replicas agree on a wrong value: retained suspect still triggers fail-safe",
             same_wrong["metrics"]["first"]-12, same_wrong["metrics"]["boot"]+5)
    sources = []
    for name in ("filelist/rtl.f", "sim/cases.txt", "tb/tb_top.v", "tb/tb_safety.svh",
                 "sw/fi_tests/safety_control.S", "sw/fi_tests/build_safety_tests.sh",
                 "scripts/sim/run_sim.tcl", "scripts/sim/run_safety.py",
                 "scripts/sim/draw_safety_architecture.py"):
        sources.append(PROJECT/name)
    for line in (PROJECT / "filelist/rtl.f").read_text().splitlines():
        if line and not line.startswith(("+", "#")):
            sources.append(PROJECT / line)
    for name in ("rtl/core/e203_defines.v", "rtl/core/config.v"):
        sources.append(PROJECT/name)
    summary = dict(scope="Integrated e203_soc_top; output-net fault injection; retained ITCM boot",
                   simulator="Vivado/XSim 2026.1", input_clock_ns=4, internal_clock="hfclk switches with clock-generation reset; metrics count its rising edges", work=str(work.relative_to(PROJECT)),
                   total=len(cases), passed=len(cases), failed=0, cases=cases,
                   source_sha256={str(path.relative_to(PROJECT)): sha(path) for path in sorted(set(sources))},
                   image_sha256={case["image"]: sha(PROJECT/"sw/images"/(case["image"]+".riscv.verilog")) for case in cases})
    (data_dir / "results.json").write_text(json.dumps(summary, indent=2)+"\n")
    print(f"Published {len(cases)} passing SoC scenarios and five measured waveform SVGs.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--work", default="build/safety-final")
    parser.add_argument("--analyze-only", action="store_true")
    args = parser.parse_args()
    os.chdir(PROJECT)
    work = Path(args.work).resolve()
    if not args.analyze_only:
        if work.exists():
            raise SystemExit("Use a fresh --work directory to preserve run provenance")
        env = os.environ.copy()
        vivado_root = Path(env["XILINX_VIVADO"])
        env.setdefault("RISCV_PREFIX", str(vivado_root.parent / "gnu/riscv/lin/bin/riscv64-unknown-elf-"))
        # Bundled GCC on Debian needs the distro startup-object directory.
        if Path("/usr/lib/x86_64-linux-gnu/crti.o").exists():
            env.setdefault("LIBRARY_PATH", "/usr/lib/x86_64-linux-gnu")
        subprocess.run(["bash", "sw/fi_tests/build_safety_tests.sh"], env=env, check=True)
        work.mkdir(parents=True)
        with (work / "driver.log").open("w") as log:
            subprocess.run([str(vivado_root / "bin/vivado"), "-mode", "batch", "-nojournal", "-nolog",
                            "-source", "scripts/sim/run_sim.tcl", "-tclargs", "-group", "safety",
                            "-work", str(work), "-dump", "probes"], env=env, stdout=log, stderr=subprocess.STDOUT, check=True)
    publish(work)


if __name__ == "__main__":
    main()
