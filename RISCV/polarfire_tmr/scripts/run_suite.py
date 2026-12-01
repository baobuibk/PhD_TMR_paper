#!/usr/bin/env python3
"""Serial Questa migration suites; compatible with a single-seat license."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import sys
from common import PORT, SOURCE

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--suite',choices=['qualification','regression','benchmarks','stored-state','control-fi','all'],default='qualification')
    p.add_argument('--images',type=Path,required=True,help='build_images.py output root')
    p.add_argument('--work',type=Path,required=True)
    p.add_argument('--timeout',type=int,default=900)
    a=p.parse_args();work=a.work.resolve();images=a.images.resolve()
    if work.exists():p.error('Use fresh --work')
    work.mkdir(parents=True);jobs=[]
    fw=images/'firmware/images';bench=images/'benchmarks'
    def add(name,opts):jobs.append((name,[sys.executable,PORT/'scripts/run_questa.py','--work',work/name,'--timeout',str(a.timeout),*opts]))
    if a.suite=='qualification':
        add('qualification',['--cases',PORT/'sim/qualification.txt','--images',fw,'--dump','probes'])
        add('fpga-branches',['--images',fw,'--fpga-model','--only','f2-control-rf-single,f2-rf-double-gap8'])
    if a.suite in {'regression','all'}:
        add('tmr',['--images',fw])
        add('single',['--core','single','--groups','isa','cpu','arch','--images',fw])
        legacy=work/'legacy-images';shutil.copytree(fw,legacy)
        for f in (images/'firmware/legacy-atomic/images').iterdir():
            if f.is_file():shutil.copy2(f,legacy/f.name)
        add('legacy-controls',['--profile','e203','--images',legacy,'--only','rv32ua-p-*,f2-control-clean,f2-control-rf-single'])
    if a.suite in {'benchmarks','stored-state','control-fi','all'}:
        subprocess.run([sys.executable,PORT/'scripts/generate_cases.py','--benchmarks',bench,'--out',work/'plans'],check=True)
        if a.suite in {'benchmarks','all'}:
            for profile in ['tmro','e203']:
                for core in ['single','tmr']:
                    add(profile+'-bench-'+core,['--profile',profile,'--core',core,'--cases',work/'plans'/('matched-'+core+'.txt'),'--images',bench/'images'])
        for suite in ['stored-state','control-fi']:
            if a.suite in {suite,'all'}:add(suite,['--cases',work/'plans'/(suite+'.txt'),'--images',bench/'images'])
    if a.suite in {'qualification','regression','all'}:
        jobs.append(('supervisor',[sys.executable,PORT/'scripts/run_supervisor.py','--work',work/'supervisor']))
    rows=[]
    for name,cmd in jobs:
        print('RUN',name,flush=True)
        with (work/(name+'-driver.log')).open('w') as log:
            rc=subprocess.run(list(map(str,cmd)),cwd=PORT,stdout=log,stderr=subprocess.STDOUT).returncode
        rows.append(dict(name=name,exit_code=rc,command=list(map(str,cmd))))
        (work/'suite-results.json').write_text(json.dumps(dict(suite=a.suite,jobs=rows),indent=2)+'\n')
        print(name,'exit',rc,flush=True)
    return int(any(r['exit_code'] for r in rows))
if __name__=='__main__':raise SystemExit(main())
