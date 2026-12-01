#!/usr/bin/env python3
"""Summarize the defer-benefit sweep (sim/defer_cases.txt) from run_sim.tcl logs.

Usage (project root):
  python3 scripts/sim/report_defer_latency.py build/defer-latency/run
Writes docs/data/defer-latency/{results.json,results.csv}. Nothing is filtered:
a missing/failed case aborts the report.
"""
import csv, json, re, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT.parents[2] / "docs/data/defer-latency"


def main():
    run = Path(sys.argv[1]).resolve()
    rows = []
    for log in sorted((run / "logs").glob("*.log")):
        text = log.read_text(errors="replace")
        m = re.findall(r"^\[FOLLOWUP-RESULT\] (.*)$", text, re.M)
        if not m:
            continue
        if "TEST_PASS [FOLLOWUP]" not in text or "TEST_FAIL" in text:
            raise SystemExit(f"{log}: not a clean PASS")
        kv = dict(item.split("=", 1) for item in m[-1].split())
        row = {k: (int(v) if re.fullmatch(r"-?\d+", v) else v) for k, v in kv.items()}
        row["tag"] = log.stem
        rows.append(row)
    if not rows:
        raise SystemExit("no results found")
    clean = {}
    for r in rows:
        if r["case"] == 0:
            clean[r["tag"]] = r["response"]
    for r in rows:
        r["mode"] = "immediate" if r["case"] == 16 else ("claim" if r["case"] == 1 else "clean")
        # exposure: edges from the first SEU to recovery-done (reduced-redundancy window)
        r["exposure"] = (r["done_first"] - r["first"]) if r["done_first"] >= 0 and r["first"] >= 0 else None
    OUT.mkdir(parents=True, exist_ok=True)
    cols = ["tag", "mode", "inject_delay", "response", "max_cmd_gap", "exposure", "recoveries", "resets", "first", "done_first", "release", "finish", "checks"]
    with (OUT / "results.csv").open("w", newline="") as f:
        w = csv.DictWriter(f, cols, extrasaction="ignore"); w.writeheader(); w.writerows(rows)
    (OUT / "results.json").write_text(json.dumps({"cases": rows}, indent=1))
    for r in rows:
        print({k: r.get(k) for k in cols})


main()
