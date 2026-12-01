#!/usr/bin/env python3
"""Publish F-2H ISA/FI/SPI/safety regression without overwriting pre-fix evidence."""
import argparse
import gzip
import hashlib
import json
from pathlib import Path
import re
import shutil

ROOT = Path(__file__).resolve().parents[2]
DOCS = ROOT.parents[2] / 'docs/data/f2-hardened'


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--work', type=Path, default=Path('build/f2-hardening-compat'))
    parser.add_argument('--images', type=Path, default=Path('build/f2-hardening-compat/images'))
    args = parser.parse_args()
    work, images = ROOT/args.work, ROOT/args.images
    expected = {row[1]: row for line in (ROOT/'sim/cases.txt').read_text().splitlines()
                if (row := line.split('|'))[0] in {'isa', 'fi', 'spi', 'safety'}}
    found = {}
    DOCS.mkdir(parents=True, exist_ok=True)
    for summary in sorted(work.glob('shard-*/summary_*.txt')):
        text = summary.read_text()
        if '# total:' not in text:
            raise RuntimeError(f'Incomplete summary: {summary}')
        for line in text.splitlines():
            fields = line.split()
            if not fields or fields[0] not in {'isa', 'fi', 'spi', 'safety'}:
                continue
            group, tag, image, verdict = fields[:4]
            if tag in found or tag not in expected:
                raise RuntimeError(f'Duplicate/unexpected case: {tag}')
            assert [group, tag, image] == expected[tag][:3]
            log = ROOT/line.split(' | ', 1)[1]
            content = log.read_text()
            passed = verdict == 'PASS' and 'TEST_PASS' in content and 'TEST_FAIL' not in content
            row = dict(group=group, tag=tag, image=image, plusargs=expected[tag][3],
                       passed=passed, log=str(log.relative_to(ROOT)), log_sha256=sha(log),
                       image_sha256=sha(images/(image+'.riscv.verilog')),
                       fi_results=re.findall(r'^\[FI-RESULT\].*$', content, re.M))
            shutil.copy2(log, DOCS/(tag+'.log'))
            if group == 'safety':
                matches = re.findall(r'^\[SAFETY-RESULT\] (.*)$', content, re.M)
                assert len(matches) == 1, tag
                row['metrics'] = {k: int(v) for k, v in re.findall(r'(\w+)=(-?\d+)', matches[0])}
                trace = log.parent.parent/'safety'/(tag+'.csv')
                row['trace_sha256'] = sha(trace)
                (DOCS/(tag+'.csv.gz')).write_bytes(gzip.compress(trace.read_bytes(), mtime=0))
            found[tag] = row
    if set(found) != set(expected):
        raise RuntimeError(f'Missing cases: {sorted(set(expected)-set(found))}')
    paths = [ROOT/name for name in ('filelist/rtl.f', 'sim/cases.txt', 'tb/tb_top.v',
        'tb/tb_safety.svh', 'tb/tb_fault_inject.svh', 'scripts/sim/run_sim.tcl',
        'scripts/sim/run_cpu_arch.py', 'scripts/sim/report_supervisor_compat.py',
        'rtl/core/config.v', 'rtl/core/e203_defines.v')]
    paths += [ROOT/line for line in (ROOT/'filelist/rtl.f').read_text().splitlines()
              if line and not line.startswith(('+', '#'))]
    result = dict(scope='F-2H compatibility and original safety scenarios; separate group denominators',
                  work=str(args.work), images=str(args.images), total=len(found),
                  passed=sum(r['passed'] for r in found.values()),
                  failed=sum(not r['passed'] for r in found.values()),
                  groups={g: dict(total=sum(r['group']==g for r in found.values()),
                                  passed=sum(r['group']==g and r['passed'] for r in found.values()))
                          for g in ('isa','fi','spi','safety')},
                  spi_loader_sha256=sha(images/'spi-loader.verilog'),
                  source_snapshot_timing='Captured after execution; production RTL frozen throughout runs',
                  source_sha256={str(p.relative_to(ROOT)): sha(p) for p in sorted(set(paths))},
                  tests=[found[tag] for tag in expected])
    (DOCS/'compatibility.json').write_text(json.dumps(result, indent=2)+'\n')
    print(json.dumps({k: result[k] for k in ('total','passed','failed','groups')}, indent=2))
    return int(result['failed'] != 0)


if __name__ == '__main__':
    raise SystemExit(main())
