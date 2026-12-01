#!/usr/bin/env python3
"""Run both standalone retained-supervisor fault campaigns using Questa."""
import argparse
import json
import subprocess
from common import SOURCE, environment, hashes, inventory, tool_home

def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--work',required=True,type=__import__('pathlib').Path);a=p.parse_args()
    work=a.work.resolve()
    if work.exists():p.error('Use fresh --work')
    work.mkdir(parents=True);bins=tool_home()/'QuestaSim_Pro/bin';env=environment()
    _,files=inventory('supervisor_unit.f');results=[]
    def run(cmd,log):
        with log.open('w') as f:return subprocess.run(list(map(str,cmd)),cwd=work,env=env,stdout=f,stderr=subprocess.STDOUT,timeout=180).returncode
    if run([bins/'vlib',work/'work'],work/'vlib.log'):return 1
    if run([bins/'vlog','-sv','-work',work/'work',*files],work/'compile.log'):return 1
    for top in ['tb_supervisor_fault','tb_supervisor_sweep']:
        log=work/(top+'.log')
        rc=run([bins/'vsim','-c','-suppress','7061','-onfinish','exit','-lib',work/'work',top,f'+CSV={work/(top+".csv")}', '-do','onerror {quit -code 2 -f}; run -all; quit -f'],log)
        text=log.read_text();ok=rc==0 and 'TEST_PASS' in text and 'TEST_FAIL' not in text
        results.append(dict(top=top,passed=ok,exit_code=rc,log=str(log)))
        print(top,'PASS' if ok else 'FAIL',flush=True)
    (work/'results.json').write_text(json.dumps(dict(tests=results,source_sha256=hashes(files)),indent=2)+'\n')
    return int(any(not r['passed'] for r in results))
if __name__=='__main__':raise SystemExit(main())
