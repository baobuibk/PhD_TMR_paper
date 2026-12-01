#!/usr/bin/env python3
"""Aggregate completed formal queries and SoC observations without hiding failures."""
import argparse,csv,hashlib,json,re,shutil
from collections import Counter
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
NAMES={
 'controller':['recovery_dropped','request_missing','completion_missing','irq_missing','recovery_before_trigger'],
 'shadow':['freeze_before_quiet','reset_length','duplicate_or_invalid_write','incomplete_restore_at_pc','duplicate_pc_reload','done_order','completion_missing'],
 'scrubber':['multiple_outstanding','lost_cpu_response','wrong_response_owner','wrong_external_command','wrong_scrub_address','response_timeout']}
def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('runs',nargs='+',type=Path);p.add_argument('--soc',type=Path,required=True);p.add_argument('--output',type=Path,required=True);a=p.parse_args()
 out=a.output.resolve();out.mkdir(parents=True,exist_ok=True);rows=[];sources={}
 for run in a.runs:
  run=run.resolve();r=json.loads((run/'results.json').read_text());prov=json.loads((run/'provenance.json').read_text())
  assert len(r)==len(prov['cases']),'incomplete run'
  sources[str(run.relative_to(ROOT))]=hashlib.sha256((run/'results.json').read_bytes()).hexdigest()
  shutil.copy2(run/'provenance.json',out/(run.name+'-provenance.json'))
  for row in r:
   row=dict(row);row['source_run']=str(run.relative_to(ROOT))
   case=run/row['tag'];dest=out/row['tag'];dest.mkdir(exist_ok=True)
   for name in ('fault-map.json','bmc.log','cover.log','trace.vcd','replay.log','replay.vcd','harness.sv','replay-harness.sv','replay_tb.sv','common.svh'):
    if (case/name).is_file():shutil.copy2(case/name,dest/name)
   mask=row.get('replay',{}).get('violation_mask',0)
   row['violations']=[name for bit,name in enumerate(NAMES[row['block']]) if mask & (1<<bit)]
   rows.append(row)
 assert len(rows)==len({r['tag'] for r in rows}),'duplicate query'
 soc=[]
 for log in sorted(a.soc.glob('logs/*.log')):
  txt=log.read_text();tag=re.sub(r'_\d+_\d{8}$','',log.stem)
  found=re.search(r'^\[CONTROL-RESULT\] injected=(\d+) violations=(\d+) pending=(\d+)',txt,re.M)
  assert found,('missing control result',log)
  record=dict(tag=tag,signature_pass='[SIGNATURE] PASS' in txt,runner_pass='TEST_PASS' in txt and 'TEST_FAIL' not in txt,
              injected=int(found[1]),violations=int(found[2]),pending=int(found[3]),timeout='[FI] TIMEOUT' in txt,
              injection_confirmed=bool(re.search(r'^\[CONTROL-INJECT\].*confirmed=1',txt,re.M)))
  soc.append(record);(out/'soc').mkdir(exist_ok=True);shutil.copy2(log,out/'soc'/log.name)
 summary=dict(queries=len(rows),counts=dict(Counter(r['status'] for r in rows)),baselines=sum(not r['fault'] for r in rows),
  fault_queries=sum(r['fault'] for r in rows),covers_reached=sum(r['cover']=='REACHED' for r in rows),
  counterexamples_replayed=sum(r.get('replay',{}).get('status')=='PASS' for r in rows),sources=sources,tests=rows,soc=soc)
 (out/'results.json').write_text(json.dumps(summary,indent=2)+'\n')
 with (out/'queries.csv').open('w',newline='') as f:
  keys=['tag','block','target','fault','width','status','depth','seconds','cover','violations']
  w=csv.DictWriter(f,fieldnames=keys,extrasaction='ignore');w.writeheader();w.writerows(rows)
 # Record artifacts and current analysis version; each run retains its own source hashes.
 (out/'analysis-provenance.json').write_text(json.dumps({'reporter_sha256':hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),'input_reports':sources},indent=2)+'\n')
 print(json.dumps({k:v for k,v in summary.items() if k not in ('tests','soc','sources')},indent=2))
 return int(any(r['status'] in ('ERROR','TIMEOUT') or r['cover']!='REACHED' or (r['status']=='COUNTEREXAMPLE' and r.get('replay',{}).get('status')!='PASS') for r in rows))
if __name__=='__main__':raise SystemExit(main())
