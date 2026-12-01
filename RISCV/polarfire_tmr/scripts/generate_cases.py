#!/usr/bin/env python3
"""Export all existing test plans for the common Questa runner.

The main case list is consumed directly. This exporter provides matched
benchmarks, the qualified stored-state campaign and control fault replay.
Some exploratory FI cases intentionally fail; retain their outcome, rather than
turning them into nominal regression passes.
"""
import argparse
from pathlib import Path
import sys
import json
from common import SOURCE

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--benchmarks',type=Path,required=True,help='Directory containing build-manifest.json and cases.txt')
    p.add_argument('--out',type=Path,required=True)
    a=p.parse_args();out=a.out.resolve()
    if out.exists():p.error('Use fresh --out')
    out.mkdir(parents=True)
    # Reuse the existing qualified mutation plan, never invent another workload.
    sys.path.insert(0,str(SOURCE/'scripts/sim'))
    from run_state_faults import make_cases
    manifest=json.loads((a.benchmarks/'build-manifest.json').read_text())
    rows=make_cases(manifest,'qualified',a.benchmarks/'images')
    (out/'stored-state.txt').write_text('\n'.join('|'.join(r) for r in rows)+'\n')
    rows=(a.benchmarks/'cases.txt').read_text().splitlines()
    extras={'crc-immediate-c0-t64','crc-irq-c1-t128','crc-watchdog-c2-t256','periodic-irq-c0-t4000'}
    for mode in ['single','tmr']:
        selected=[r for r in rows if r.split('|')[2]!='bench-coremark' and
                  (r.split('|')[1].endswith('-'+mode) or (mode=='tmr' and r.split('|')[1] in extras))]
        (out/('matched-'+mode+'.txt')).write_text('\n'.join(selected)+'\n')
    (out/'control-fi.txt').write_text((SOURCE/'sim/control_fi_cases.txt').read_text())
    print('Exported plans:',out)
if __name__=='__main__':main()
