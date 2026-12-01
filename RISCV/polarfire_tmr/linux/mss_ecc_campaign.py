#!/usr/bin/env python3
"""Request MSS L2 ECC injection through the BSP cache driver's debugfs hook.

The driver must expose its supported injection file. A request is not evidence
of an upset: counter deltas are reported separately and cannot identify a hart.
"""
import argparse,json,os,subprocess,time
from pathlib import Path

def deltas(before,after):
 changes={name:after[name]-value for name,value in before.items() if name in after}
 if any(value<0 for value in changes.values()):raise ValueError('ECC counters reset or wrapped; observation is invalid')
 return changes

def main():
 p=argparse.ArgumentParser(description=__doc__)
 p.add_argument('--inject-file',type=Path,required=True)
 p.add_argument('--bit',type=int,required=True);p.add_argument('--metadata',action='store_true')
 p.add_argument('--counter',action='append',type=Path,default=[])
 p.add_argument('--out',required=True,type=Path)
 p.add_argument('--workload',nargs='+',required=True,help='Explicit workload executable and arguments, without a shell')
 a=p.parse_args()
 if not 0<=a.bit<(24 if a.metadata else 64):p.error('Initial supported range: data bits 0..63, metadata bits 0..23; verify actual device SRAM width')
 hook=a.inject_file.resolve()
 if not str(hook).startswith('/sys/kernel/debug/'):p.error('Injection hook must be the BSP driver file under /sys/kernel/debug')
 try:report=a.out.open('x')
 except OSError as error:p.error('Cannot create report before injection: '+str(error))
 result=dict(method='BSP debugfs L2 ECC injection',bit=a.bit,metadata=a.metadata,
  injection_requested=False,ecc_event_observed=None,target_hart=None,dut_functional_pass=None,
  limitation='L2 is shared; unrelated writes may trigger injection. This is not a CPU GPR/CSR SEU.')
 report.write(json.dumps(result)+'\n');report.flush();os.fsync(report.fileno())
 try:
  before={str(f):int(f.read_text().strip(),0) for f in a.counter}
  result['counters_before']=before
  value=a.bit|(0x10000 if a.metadata else 0)
  hook.write_text(str(value)+'\n');result.update(injection_requested=True,request_value=value,start_unix=time.time())
  run=subprocess.run(a.workload,capture_output=True,text=True,timeout=60)
  result.update(workload=a.workload,workload_exit_code=run.returncode,stdout=run.stdout,stderr=run.stderr)
  try:
   checked=json.loads(run.stdout)
   if isinstance(checked.get('functional_pass'),bool):result['dut_functional_pass']=checked['functional_pass']
  except (ValueError,AttributeError):pass
  after={str(f):int(f.read_text().strip(),0) for f in a.counter}
  changes=deltas(before,after);result.update(counters_after=after,counter_deltas=changes)
  if changes:result['ecc_event_observed']=any(v>0 for v in changes.values())
 except Exception as error:result['error']=str(error)
 report.seek(0);report.write(json.dumps(result,indent=2)+'\n');report.truncate();report.flush();os.fsync(report.fileno());report.close();print(a.out)
 return int(bool(result.get('error')) or result.get('workload_exit_code')!=0 or result['ecc_event_observed'] is not True)

if __name__=='__main__':raise SystemExit(main())
