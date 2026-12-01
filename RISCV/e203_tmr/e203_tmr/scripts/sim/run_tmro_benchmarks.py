#!/usr/bin/env python3
"""Matched six-kernel single/TMR and selected recovery comparisons.

Uses identical RV32IMC images for both V1 and legacy E203 profiles. No CoreMark
score or mission WCET is inferred from these small, fixed-input workloads.
"""
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import subprocess
import time
from run_tmro_validation import snapshot

ROOT=Path(__file__).resolve().parents[2]


def main():
    os.chdir(ROOT)
    work=ROOT/'build/tmro-v1/benchmarks'
    if work.exists():raise SystemExit('Use a fresh benchmarks directory')
    work.mkdir(parents=True)
    rows=[line.split('|') for line in (ROOT/'build/tmro-v1/bench-images/cases.txt').read_text().splitlines()]
    jobs=[]
    extras={'crc-immediate-c0-t64','crc-irq-c1-t128','crc-watchdog-c2-t256','periodic-irq-c0-t4000'}
    for profile in ['e203','tmro']:
        for mode in ['single','tmr']:
            selected=[r for r in rows if r[2]!='bench-coremark' and
                      (r[1].endswith('-'+mode) or (mode=='tmr' and r[1] in extras))]
            directory=work/(profile+'-'+mode);directory.mkdir()
            cf=directory/'cases.txt';cf.write_text('\n'.join('|'.join(r) for r in selected)+'\n')
            jobs.append(dict(profile=profile,core=mode,directory=str(directory),cases=selected))
    (work/'provenance.json').write_text(json.dumps(dict(captured='before benchmark simulations',
        source_sha256=snapshot(),jobs=jobs),indent=2)+'\n')
    # Let the 127-case single-core regression finish before adding more snapshots.
    singles=ROOT/'build/tmro-v1/validation/single'
    while sum('# total:' in p.read_text() for p in singles.glob('shard-*/summary_*.txt'))<3:time.sleep(5)
    env=dict(os.environ,LIBRARY_PATH='/usr/lib/x86_64-linux-gnu')
    vivado=Path(env['XILINX_VIVADO'])/'bin/vivado'
    def run(job):
        d=Path(job['directory'])
        with (d/'driver.log').open('w') as log:
            rc=subprocess.run([str(vivado),'-mode','batch','-nojournal','-nolog','-source','scripts/sim/run_sim.tcl',
                '-tclargs','-cases',str(d/'cases.txt'),'-images','build/tmro-v1/bench-images/images',
                '-profile',job['profile'],'-core',job['core'],'-work',str(d),'-dump','probes'],env=env,
                stdout=log,stderr=subprocess.STDOUT).returncode
        print(job['profile'],job['core'],rc,flush=True)
        return dict(profile=job['profile'],core=job['core'],exit_code=rc)
    with ThreadPoolExecutor(max_workers=2) as pool:status=list(pool.map(run,jobs))
    (work/'driver-result.json').write_text(json.dumps(status,indent=2)+'\n')
    return int(any(r['exit_code'] for r in status))


if __name__=='__main__':raise SystemExit(main())
