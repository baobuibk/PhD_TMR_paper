#!/usr/bin/env python3
"""Run G5 cases in isolated single/TMR snapshots; preserve invalid trials."""
import argparse,csv,json,os,re,signal,subprocess,threading,hashlib
from pathlib import Path
from datetime import datetime
from concurrent.futures import ThreadPoolExecutor
ROOT=Path(__file__).resolve().parents[2]
def provenance():
 files=[]
 for folder in ('rtl','tb','filelist','scripts/sim','sw/benchmarks','sw/coremark'):
  files.extend(p for p in (ROOT/folder).rglob('*') if p.is_file() and '__pycache__' not in p.parts)
 return {str(p.relative_to(ROOT)):hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(files)}

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--jobs',type=int,default=6);p.add_argument('--only',default='*');p.add_argument('--dump',choices=['none','probes','all'],default='probes');a=p.parse_args()
 import fnmatch
 cases=[l.split('|') for l in (ROOT/'build/g5/cases.txt').read_text().splitlines() if l and not l.startswith('#')]
 cases=[r for r in cases if fnmatch.fnmatchcase(r[1],a.only)]
 if not cases or a.jobs<1:p.error('no cases or invalid jobs')
 manifest=json.loads((ROOT/'build/g5/build-manifest.json').read_text())
 for record in manifest['tests']:
  image=ROOT/'build/g5/images'/(record['image']+'.riscv.verilog')
  if hashlib.sha256(image.read_bytes()).hexdigest()!=record['image_sha256']:
   p.error(f'image changed since build: {image}')
 source_hashes=provenance()
 work=ROOT/'build/g5/runs'/datetime.now().strftime('%Y%m%d_%H%M%S');work.mkdir(parents=True)
 (work/'provenance.json').write_text(json.dumps({'captured':'before simulation', 'source_sha256':source_hashes, 'selected_cases':cases, 'options':vars(a)},indent=2)+'\n')
 single=[r for r in cases if r[1].endswith('-single')];tmr=[r for r in cases if not r[1].endswith('-single')]
 jobs=([('single',single)] if single else [])+[(f'tmr-{i}',tmr[i::a.jobs]) for i in range(min(a.jobs,len(tmr)))]
 processes=[];lock=threading.Lock()
 def run(job):
  name,rows=job;d=work/name;d.mkdir();cf=d/'cases.txt';cf.write_text('\n'.join('|'.join(r) for r in rows)+'\n')
  command=['vivado','-mode','batch','-nojournal','-nolog','-source','scripts/sim/run_sim.tcl','-tclargs','-cases',str(cf),'-core','single' if name=='single' else 'tmr','-images',str(ROOT/'build/g5/images'),'-work',str(d),'-dump',a.dump]
  with (d/'runner.log').open('w') as f:
   proc=subprocess.Popen(command,cwd=ROOT,stdout=f,stderr=subprocess.STDOUT,start_new_session=True)
   with lock:processes.append(proc)
   rc=proc.wait()
  print(name,rc,flush=True);return rc
 print('G5 run:',work,'cases:',len(cases),flush=True)
 pool=ThreadPoolExecutor(max_workers=a.jobs+1)
 try:statuses=list(pool.map(run,jobs))
 except KeyboardInterrupt:
  with lock:
   for proc in processes:
    if proc.poll() is None:os.killpg(proc.pid,signal.SIGTERM)
  raise
 finally:pool.shutdown(wait=True)
 results=[]
 for _,tag,image,extra in cases:
  matches=list(work.glob('*/logs/'+tag+'_*.log'));r={'tag':tag,'workload':image.removeprefix('bench-'),'result':'NOT_RUN'}
  if len(matches)==1:
   log=matches[0];txt=log.read_text();r['log']=str(log.relative_to(ROOT));r['result']='PASS' if 'TEST_PASS' in txt and 'TEST_FAIL' not in txt and '[SIGNATURE] PASS' in txt else 'FAIL'
   metric=re.search(r'^\[BENCH-RESULT\] (.*)$',txt,re.M)
   if metric:r.update({k:float(v) if '.' in v else int(v) for k,v in re.findall(r'(\w+)=([\d.]+)',metric[1])})
   else:r['result']='INVALID'
   r['frames_detail']=[{k:int(v) for k,v in re.findall(r'(\w+)=(-?\d+)',m)} for m in re.findall(r'^\[BENCH-FRAME\] (.*)$',txt,re.M)]
   if r['workload']=='periodic' and len(r['frames_detail'])!=5:r['result']='INVALID'
   fi=re.search(r'^\[FI-RESULT\] (.*)$',txt,re.M)
   if fi:
    r['fi']={k:v for k,v in re.findall(r'(\w+)=(\S+)',fi[1])}
    if '+FI_TARGET=' in extra:
     for k in ['inj_cyc','det_cyc','rcv_start','rcv_done','rcv_fall','rcv_count']:
      if int(r['fi'].get(k,-1))<0:r['result']='INVALID'
     if int(r['fi'].get('rcv_count',0))!=1:r['result']='INVALID'
   elif '+FI_TARGET=' in extra:r['result']='INVALID'
  results.append(r)
 report={'cases':len(cases),'passed':sum(r['result']=='PASS' for r in results),'statuses':statuses,'dump':a.dump,'build':manifest,'tests':results}
 (work/'results.json').write_text(json.dumps(report,indent=2)+'\n')
 keys=['tag','workload','result','cycles','retire_events','elapsed_ns','period_ns','frames','log']
 with (work/'results.csv').open('w') as f:
  writer=csv.DictWriter(f,fieldnames=keys,extrasaction='ignore');writer.writeheader();writer.writerows(results)
 print(f"G5: {report['passed']}/{len(results)} PASS; {work/'results.json'}",flush=True)
 return 0 if report['passed']==len(results) and all(s==0 for s in statuses) else 1
if __name__=='__main__':raise SystemExit(main())
