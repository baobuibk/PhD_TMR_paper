#!/usr/bin/env python3
"""Validate completed ISA/FI/SPI shards and publish a separate F-2 manifest."""
import argparse
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DOCS = ROOT.parents[2] / "docs/data/safety"


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--work", type=Path, default=Path("build/safety-regression-final"))
    parser.add_argument("--images", type=Path, default=Path("build/safety-regression-images-v2"))
    args = parser.parse_args()
    work = ROOT / args.work
    images = ROOT / args.images
    expected = {}
    for line in (ROOT / "sim/cases.txt").read_text().splitlines():
        parts = line.split("|")
        if parts[0] in {"isa", "fi", "spi"}:
            group, tag, image, plusargs = parts
            expected[tag] = (group, image, plusargs)
    found = {}
    summaries = sorted(work.glob("shard-*/summary_*.txt"))
    if not summaries:
        raise SystemExit("No completed summaries found")
    for summary in summaries:
        text = summary.read_text()
        if "# total:" not in text:
            raise SystemExit(f"Incomplete run: {summary}")
        for line in text.splitlines():
            parts = line.split()
            if not parts or parts[0] not in {"isa", "fi", "spi"}:
                continue
            group, tag, image, verdict = parts[:4]
            if tag in found or tag not in expected:
                raise SystemExit(f"Duplicate/unexpected tag: {tag}")
            assert (group, image) == expected[tag][:2]
            log = ROOT / line.split(" | ", 1)[1]
            log_text = log.read_text()
            passed = verdict == "PASS" and "TEST_PASS" in log_text and "TEST_FAIL" not in log_text
            found[tag] = dict(group=group, tag=tag, image=image, plusargs=expected[tag][2],
                              passed=passed, log=str(log.relative_to(ROOT)), log_sha256=sha(log),
                              image_sha256=sha(images/(image+".riscv.verilog")))
    if set(found) != set(expected):
        raise SystemExit(f"Missing cases: {sorted(set(expected)-set(found))}")
    if not all(row["passed"] for row in found.values()):
        raise SystemExit("Regression contains failures; no PASS manifest published")
    paths = [ROOT/"filelist/rtl.f", ROOT/"sim/cases.txt", ROOT/"scripts/sim/run_sim.tcl",
             ROOT/"scripts/sim/summarize_safety_regression.py",
             ROOT/"rtl/core/config.v", ROOT/"rtl/core/e203_defines.v"]
    paths += [ROOT/line for line in (ROOT/"filelist/rtl.f").read_text().splitlines()
              if line and not line.startswith(("#", "+"))]
    paths += list((ROOT/"tb").glob("*.v")) + list((ROOT/"tb").glob("*.svh"))
    result = dict(scope="Post-F-2 integrated SoC compatibility regression; separate from safety injection cases",
                  work=str(args.work), images=str(args.images), simulator="Vivado/XSim 2026.1",
                  total=len(found), passed=len(found), failed=0,
                  groups={group: sum(row["group"]==group for row in found.values()) for group in ("isa", "fi", "spi")},
                  source_sha256={str(path.relative_to(ROOT)): sha(path) for path in sorted(set(paths))},
                  tests=[found[tag] for tag in expected])
    DOCS.mkdir(parents=True, exist_ok=True)
    (DOCS/"compatibility.json").write_text(json.dumps(result, indent=2)+"\n")
    print(f"Published {len(found)} passing compatibility cases")


if __name__ == "__main__":
    main()
