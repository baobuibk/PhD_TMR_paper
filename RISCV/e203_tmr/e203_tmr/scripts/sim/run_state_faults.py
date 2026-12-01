#!/usr/bin/env python3
"""Directed G5 stored-state faults, with independent signatures and explicit outcomes."""
import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import csv
from datetime import datetime
import fnmatch
import hashlib
import json
import os
from pathlib import Path
import re
import signal
import subprocess
import threading
from run_benchmarks import ROOT, provenance

TARGETS = [('rf-a0','rf','10',3), ('rf-a5','rf','15',3),
           ('csr-mscratch','csr','mscratch',4), ('csr-mtvec','csr','mtvec',4),
           ('pipeline-pc','pc','0',3), ('pipeline-ir','ir','0',5)]

def make_cases(manifest, rf_plan="qualified", images=None):
    # HMR/TMR portability: let another simulator use an isolated image build.
    images = Path(images) if images is not None else ROOT/'build/g5/images'
    cases=[]
    for record in manifest['tests']:
        name=record['name'];sym=record['symbols']
        base=(f"+BENCH +BENCH_START={sym['bench_begin']:08x} +BENCH_END={sym['bench_end']:08x} "
              f"+FRAME_START={sym['frame_begin']:08x} +FRAME_END={sym['frame_end']:08x} "
              f"+BENCH_MODE=1 +BENCH_EXPECT=0 +TB_TIMEOUT_NS={10000000 if name=='coremark' else 1000000}")
        if name=='periodic':
            crc=(images/(record['image']+'.reference')).read_text().split()[0]
            base+=f' +BENCH_FRAME_CRC={crc}'
        cases.append(['bench',f'state-{name}-clean',record['image'],base])
        phases=[128] if name=='coremark' else [64,4000,8000] if name=='periodic' else [64,128,256]
        targets=TARGETS
        # These images have not initialized a0 at the selected early offsets.
        # Use a4 in the qualified plan; retain the initial plan for audit/replay.
        if rf_plan=='qualified' and name in ('sort','copy','periodic'):
            targets=[('rf-a4','rf','14',3),*TARGETS[1:]]
        for label,target,reg,bit in targets:
            for core in range(3):
                for phase in phases:
                    tag=f'state-{name}-{label}-c{core}-t{phase}'
                    extra=f'{base} +FI_STATE_AUDIT +FI_TARGET={target} +FI_REG={reg} +FI_BIT={bit} +FI_CORE={core} +FI_ARM=bench +FI_TIME={phase} +FI_EXPECT=any'
                    if target=='csr':
                        golden=0 if reg=='mscratch' else sym['trap_entry']
                        extra+=f' +FI_CSR_GOLD={golden:08x}'
                    cases.append(['bench',tag,record['image'],extra])
    return cases

def fields(text, marker):
    match=re.search(r'^\['+re.escape(marker)+r'\] (.*)$',text,re.M)
    return dict(re.findall(r'(\w+)=(\S+)',match[1])) if match else {}

def parse_trial(row, work):
    _,tag,image,args=row
    r=dict(tag=tag,workload=image.removeprefix('bench-'),fault='+FI_TARGET=' in args,
           classification='invalid',functional_pass=False,testbench_pass=False)
    logs=list(work.glob('*/logs/'+tag+'_*.log'))
    if len(logs)!=1:
        r['detail']='missing or duplicate log';return r
    log=logs[0];text=log.read_text()
    # HMR/TMR portability: simulator outputs may live in a sibling platform tree.
    r['log']=str(log.relative_to(ROOT)) if log.is_relative_to(ROOT) else str(log)
    r['injection']=fields(text,'FI-INJECT');r['fi']=fields(text,'FI-RESULT')
    r['benchmark']=fields(text,'BENCH-RESULT')
    end_error=re.search(r'^\[FI\] end state : cores agree=.*error_o now=0b([01xXzZ]+)',text,re.M)
    r['end_voter_error']=end_error[1] if end_error else None
    events=re.search(r'^\[FI\] counts    : recover_en rises (\d+).*falls (\d+), done pulses (\d+)',text,re.M)
    r['recovery_events']=dict(zip(('rises','falls','done'),map(int,events.groups()))) if events else {}
    r['csr_final']=fields(text,'FI-CSR')
    r['frame_signatures']=[dict(re.findall(r'(\w+)=(\S+)',line)) for line in re.findall(r'^\[BENCH-FRAME-SIG\] (.*)$',text,re.M)]
    r['frames']=[dict(re.findall(r'(\w+)=(-?\d+)',line)) for line in re.findall(r'^\[BENCH-FRAME\] (.*)$',text,re.M)]
    r['functional_pass']='[SIGNATURE] PASS' in text and r['fi'].get('x3')=='1'
    r['testbench_pass']=r['functional_pass'] and 'TEST_PASS' in text and 'TEST_FAIL' not in text
    r['detail']=r['fi'].get('reason','missing FI result')
    if r['fault'] and (r['injection'].get('confirmed')!='1' or r['injection'].get('bench_active')!='1'):
        r['detail']='unconfirmed injection or injection outside region';return r
    if not r['fi']:
        r['detail']='missing final monitor report';return r
    if r['end_voter_error'] is None or (r['fault'] and not r['recovery_events']):
        r['detail']='missing end-state/recovery-count monitor';return r
    if r['fault'] and r['recovery_events']['rises']!=int(r['fi']['rcv_count']):
        r['detail']='inconsistent recovery counts';return r
    golden=re.search(r'\+FI_CSR_GOLD=([0-9a-fA-F]+)',args)
    if golden and not r['csr_final']:
        r['detail']='missing final CSR state';return r
    csr_good=not golden or all(r['csr_final'].get(c,'').lower()==golden[1].lower() for c in ('c0','c1','c2'))
    if r['benchmark']:
        b=r['benchmark']
        if abs(float(b['elapsed_ns'])-int(b['cycles'])*float(b['period_ns']))>0.01:
            r['detail']='clock/time mismatch';return r
    detected=int(r['fi'].get('det_cyc',-1))>=0
    ev=r['recovery_events']
    recovered=(int(r['fi'].get('rcv_done',-1))>=0 and int(r['fi'].get('rcv_fall',-1))>=0
               and ev.get('rises',0)>0 and ev['rises']==ev['falls']==ev['done'])
    if '[FI] TIMEOUT' in text:
        r['classification']='timeout'
    elif not r['functional_pass']:
        if 'TEST_FAIL [SIGNATURE]' in text and 'got ' not in text and 'X/Z' not in text:
            r['classification']='invalid'
        elif r['fi'].get('x3')!='1':r['classification']='detected_failure' if detected else 'undetected_execution_failure'
        else:r['classification']='detected_failure' if detected else 'silent_output_failure'
    elif not r['benchmark']:
        r['classification']='invalid';r['detail']='missing region completion'
    elif r['workload']=='periodic' and (len(r['frames'])!=5 or len(r['frame_signatures'])!=60):
        r['classification']='timing_protocol_failure'
    elif any(f['match']!='1' for f in r['frame_signatures']):
        r['classification']='detected_failure' if detected else 'silent_output_failure'
        r['functional_pass']=False
    elif r['fi'].get('agree')!='1' or not csr_good:
        r['classification']='latent_state_error'
    elif r['end_voter_error']!='000':
        r['classification']='state_or_monitor_failure'
    elif not r['testbench_pass']:
        r['classification']='state_or_monitor_failure'
    elif not r['fault']:
        r['classification']='clean'
    elif recovered:
        r['classification']='detected_recovered' if detected else 'invalid'
    elif detected:
        r['classification']='detected_without_recovery'
    else:r['classification']='masked_or_overwritten'
    return r

def collect(cases,work,statuses):
    results=[parse_trial(c,work) for c in cases]
    counts=dict(Counter(r['classification'] for r in results))
    report=dict(parser_sha256=hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),cases=len(cases),statuses=statuses,counts=counts,functional_pass=sum(r['functional_pass'] for r in results),testbench_pass=sum(r['testbench_pass'] for r in results),tests=results)
    (work/'results.json').write_text(json.dumps(report,indent=2)+'\n')
    with (work/'results.csv').open('w',newline='') as stream:
        writer=csv.DictWriter(stream,fieldnames=['tag','workload','fault','classification','functional_pass','testbench_pass','detail','log'],extrasaction='ignore')
        writer.writeheader();writer.writerows(results)
    print(json.dumps({k:v for k,v in report.items() if k!='tests'},indent=2),flush=True)
    # Latent and non-recovered faults remain findings, even if functional output is correct.
    good={'clean','detected_recovered','masked_or_overwritten'}
    return 0 if not any(statuses) and all(r['classification'] in good for r in results) else 1


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--jobs',type=int,default=8)
    p.add_argument('--only',default='*')
    p.add_argument('--rf-plan',choices=['initial','qualified'],default='qualified',help='qualified uses a4 instead of uninitialized a0 in sort/copy/periodic')
    p.add_argument('--dump',choices=['none','probes','all'],default='probes')
    p.add_argument('--prepare-only',action='store_true')
    p.add_argument('--collect',type=Path,help='Reclassify a completed run using preserved logs, without simulation')
    a=p.parse_args()
    if a.collect:
        work=a.collect.resolve()
        old=json.loads((work/'results.json').read_text())
        cases=[line.split('|') for line in (work/'cases.txt').read_text().splitlines() if line and not line.startswith('#')]
        return collect(cases,work,old['statuses'])
    if a.jobs<1:p.error('jobs must be positive')
    manifest=json.loads((ROOT/'build/g5/build-manifest.json').read_text())
    for record in manifest['tests']:
        path=ROOT/'build/g5/images'/(record['image']+'.riscv.verilog')
        if hashlib.sha256(path.read_bytes()).hexdigest()!=record['image_sha256']:p.error(f'image checksum mismatch: {path}')
    cases=[c for c in make_cases(manifest,a.rf_plan) if fnmatch.fnmatchcase(c[1],a.only)]
    if not cases:p.error('no cases selected')
    work=ROOT/'build/g5-state/runs'/datetime.now().strftime('%Y%m%d_%H%M%S');work.mkdir(parents=True)
    (work/'cases.txt').write_text('\n'.join('|'.join(c) for c in cases)+'\n')
    hashes={str(f.relative_to(ROOT)):hashlib.sha256(f.read_bytes()).hexdigest() for f in (ROOT/'build/g5/images').glob('*') if f.is_file()}
    (work/'provenance.json').write_text(json.dumps(dict(source_sha256=provenance(),image_and_reference_sha256=hashes,build=manifest,options=vars(a)),indent=2)+'\n')
    print(f'State FI: {len(cases)} cases; {work}',flush=True)
    if a.prepare_only:return 0
    # Put long CoreMark cases first so that all workers share their cost.
    scheduled=sorted(cases,key=lambda c: 'coremark' not in c[1])
    shards=[scheduled[i::a.jobs] for i in range(min(a.jobs,len(cases)))]
    processes=[];lock=threading.Lock()
    def run(item):
        index,rows=item;d=work/f'worker-{index}';d.mkdir()
        cf=d/'cases.txt';cf.write_text('\n'.join('|'.join(c) for c in rows)+'\n')
        command=['vivado','-mode','batch','-nojournal','-nolog','-source','scripts/sim/run_sim.tcl','-tclargs','-cases',str(cf),'-images',str(ROOT/'build/g5/images'),'-work',str(d),'-dump',a.dump]
        with (d/'runner.log').open('w') as stream:
            proc=subprocess.Popen(command,cwd=ROOT,stdout=stream,stderr=subprocess.STDOUT,start_new_session=True)
            with lock:processes.append(proc)
            code=proc.wait()
        print(f'worker-{index}: {code}',flush=True);return code
    pool=ThreadPoolExecutor(max_workers=a.jobs)
    try:statuses=list(pool.map(run,enumerate(shards)))
    except KeyboardInterrupt:
        with lock:
            for proc in processes:
                if proc.poll() is None:os.killpg(proc.pid,signal.SIGTERM)
        raise
    finally:pool.shutdown(wait=True)
    return collect(cases,work,statuses)

if __name__=='__main__':raise SystemExit(main())
