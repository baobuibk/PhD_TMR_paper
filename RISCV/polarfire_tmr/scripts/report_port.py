#!/usr/bin/env python3
"""Publish checked port outcomes without overwriting historical Xilinx evidence."""
import argparse
import json
from pathlib import Path
import re
from common import PORT, SOURCE, hashes
from check_control import check

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--runs',nargs='+',type=Path,required=True)
    p.add_argument('--supervisor',type=Path,required=True)
    p.add_argument('--synthesis',type=Path,required=True)
    p.add_argument('--out',type=Path,required=True)
    a=p.parse_args();runs=[];final={}
    for path in a.runs:
        result=json.loads((path/'results.json').read_text())
        manifest=json.loads((path/'manifest.json').read_text())
        for trial in result['tests']:
            trial=dict(trial);log=Path(trial['log']);text=log.read_text()
            text='\n'.join(l[2:] if l.startswith('# ') else l for l in text.splitlines())+'\n'
            trial['log_sha256']=hashes([log])[str(log)]
            trial['host_timeout']='HOST_TIMEOUT' in text
            trial['profile']=manifest['profile'];trial['core']=manifest['core'];trial['fpga_model']=manifest.get('fpga_model',False)
            if trial['group'] in {'followup','followup_spi'} and trial['result']=='PASS':
                trial['independent_control_oracle']=check(log.parent,text)
            if trial['group']=='bench':
                m=re.search(r'^\[BENCH-RESULT\] (.*)$',text,re.M)
                trial['benchmark']=dict(re.findall(r'(\w+)=(\S+)',m[1])) if m else None
                trial['frame_deadline_misses']=sum(int(v) for v in re.findall(r'^\[BENCH-FRAME\].*?miss=(\d+)',text,re.M))
            key=(trial['profile'],trial['core'],trial['fpga_model'],trial['tag'])
            final[key]=trial
        runs.append(dict(path=str(path.resolve()),manifest_sha256=hashes([path/'manifest.json'])[str(path/'manifest.json')],result=result))
    supervisor=json.loads((a.supervisor/'results.json').read_text())
    synthesis=json.loads((a.synthesis/'result.json').read_text())
    synthesis['netlist_check']=json.loads((a.synthesis/'netlist-check.json').read_text())
    report=a.synthesis/'project/synthesis'/ (synthesis['manifest']['top']+'.srr')
    timing=re.findall(r'Worst slack in design:\s*(-?[0-9.]+)',report.read_text())
    synthesis['pre_route_timing']=dict(worst_slack_ns=float(timing[-1]) if timing else None,report_sha256=hashes([report])[str(report)],timing_closed=False,scope='Synthesis estimates under provisional clocks; not routed STA')
    records=list(final.values())
    out=dict(scope='Selected Questa CPU/SoC/benchmark port checks; not the full 232/127-case regression or board validation',
             tests=records,passed=sum(t['result']=='PASS' for t in records),total=len(records),runs=runs,
             supervisor=supervisor,synthesis=synthesis,
             port_source_sha256=hashes([f for f in PORT.rglob('*') if f.is_file() and not {'build','__pycache__'}.intersection(f.relative_to(PORT).parts)]))
    a.out.parent.mkdir(parents=True,exist_ok=True);a.out.write_text(json.dumps(out,indent=2)+'\n')
    print('Published:',a.out,'PASS',out['passed'],'/',out['total'])
    return int(out['passed']!=out['total'] or not all(t['passed'] for t in supervisor['tests']) or not synthesis['passed'] or not synthesis['netlist_check']['passed'])
if __name__=='__main__':raise SystemExit(main())
