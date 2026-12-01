#!/usr/bin/env python3
"""Run selected ISA/CPU/architectural/FI/SPI cases with isolated XSim work directories."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
import fnmatch
import json
import os
from pathlib import Path
import shutil
import signal
import subprocess
import threading

ROOT = Path(__file__).resolve().parents[2]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--groups', nargs='+', choices=['isa', 'cpu', 'arch', 'fi', 'spi', 'safety'], default=['cpu', 'arch'])
    parser.add_argument('--jobs', type=int, default=1)
    parser.add_argument('--dump', choices=['none', 'probes', 'all'], default='none')
    parser.add_argument('--only', default='*')
    parser.add_argument('--images', type=Path, default=ROOT / 'build/isa/images')
    parser.add_argument('--work', type=Path, default=ROOT / 'build/cpu-arch-regression')
    parser.add_argument('--profile', choices=['tmro','e203'], default='tmro')
    parser.add_argument('--core', choices=['tmr','single'], default='tmr')
    args = parser.parse_args()
    if args.jobs < 1:
        parser.error('--jobs must be positive')
    if not shutil.which('vivado') or not os.environ.get('XILINX_VIVADO'):
        parser.error('source Vivado settings64.sh first')
    cases = [line.split('|') for line in (ROOT / 'sim/cases.txt').read_text().splitlines()
             if line and line.split('|')[0] in args.groups and fnmatch.fnmatchcase(line.split('|')[1], args.only)]
    excluded = [row for row in cases if (args.profile=='tmro' and row[2].startswith('rv32ua-p-'))
                or (args.profile=='e203' and row[2]=='cpu-tmro-profile')]
    cases = [row for row in cases if row not in excluded]
    if not cases:
        parser.error('no matching cases')
    images = args.images.resolve()
    for group, tag, name, extra in cases:
        # Legacy FI/SPI images may intentionally use the testbench default completion PC.
        required = ['riscv.verilog'] + (['tohost'] if group in ('isa', 'cpu', 'arch') else [])
        required += ['signature', 'reference'] if group == 'arch' else []
        if group == 'spi' and not (images / 'spi-loader.verilog').is_file():
            parser.error('missing spi-loader.verilog in selected image directory')
        for suffix in required:
            if not (images / (name + '.' + suffix)).is_file():
                parser.error(f'missing {name}.{suffix}; build the selected group first')
    work = args.work.resolve() / datetime.now().strftime('%Y%m%d_%H%M%S_%f')
    work.mkdir(parents=True)
    jobs = min(args.jobs, len(cases))
    print(f'Run {len(cases)} cases in {jobs} isolated shards: {work}', flush=True)
    processes = []
    lock = threading.Lock()

    def run(index):
        selected = cases[index::jobs]
        directory = work / f'shard-{index}'
        directory.mkdir()
        command = ['vivado', '-mode', 'batch', '-nojournal', '-nolog', '-source',
                   'scripts/sim/run_sim.tcl', '-tclargs', '-group', 'all', '-only',
                   *[row[1] for row in selected], '-images', str(images), '-work', str(directory),
                   '-dump', args.dump, '-profile', args.profile, '-core', args.core]
        with (directory / 'runner.log').open('w') as log:
            process = subprocess.Popen(command, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT,
                                       start_new_session=True)
            with lock:
                processes.append(process)
            status = process.wait()
        print(f'shard-{index}: exit={status}, cases={len(selected)}', flush=True)
        return status

    pool = ThreadPoolExecutor(max_workers=jobs)
    try:
        statuses = list(pool.map(run, range(jobs)))
    except KeyboardInterrupt:
        with lock:
            for process in processes:
                if process.poll() is None:
                    os.killpg(process.pid, signal.SIGTERM)
        raise
    finally:
        pool.shutdown(wait=True)
    results = {}
    for index in range(jobs):
        directory = work / f'shard-{index}'
        for summary in directory.glob('summary_*.txt'):
            for line in summary.read_text().splitlines():
                fields = line.split()
                if fields and fields[0] in args.groups:
                    group, tag, image, verdict = fields[:4]
                    log = ROOT / line.split(' | ', 1)[1]
                    content = log.read_text()
                    passed = verdict == 'PASS' and 'TEST_PASS' in content and 'TEST_FAIL' not in content
                    if group == 'arch':
                        passed = passed and '[SIGNATURE] PASS' in content
                    results[tag] = {'group': group, 'tag': tag, 'image': image,
                                    'result': 'PASS' if passed else 'FAIL', 'log': str(log),
                                    'host_signature': '[SIGNATURE] PASS' in content}
    for group, tag, image, extra in cases:
        results.setdefault(tag, {'group': group, 'tag': tag, 'image': image, 'result': 'NOT_RUN'})
    rows = [results[row[1]] for row in cases]
    passed = sum(row['result'] == 'PASS' for row in rows)
    report = {'profile':args.profile, 'core':args.core, 'excluded_profile_cases':excluded, 'images': str(images), 'groups': args.groups, 'dump': args.dump,
              'statuses': statuses, 'total': len(rows), 'passed': passed,
              'failed_or_not_run': len(rows) - passed, 'tests': rows}
    (work / 'validation.json').write_text(json.dumps(report, indent=2) + '\n')
    (work / 'validation-summary.txt').write_text('\n'.join(f"{r['tag']}: {r['result']}" for r in rows) +
                                                f'\nTOTAL: {passed} PASS / {len(rows)} cases\n')
    print(f'TOTAL: {passed} PASS / {len(rows)} cases; report: {work / "validation.json"}', flush=True)
    return 0 if passed == len(rows) and all(s == 0 for s in statuses) else 1


if __name__ == '__main__':
    raise SystemExit(main())
