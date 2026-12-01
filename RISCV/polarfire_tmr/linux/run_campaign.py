#!/usr/bin/env python3
"""Run the collector on MSS Linux; produce filesystem artifacts with hashes."""
import argparse,hashlib,json,os,platform,subprocess,time,signal,shutil
from pathlib import Path

def main():
 p=argparse.ArgumentParser(description=__doc__)
 p.add_argument('--collector',type=Path,required=True);p.add_argument('--plan',type=Path,required=True)
 p.add_argument('--hardware-manifest',type=Path);p.add_argument('--uio',default='/dev/uio0');p.add_argument('--out',type=Path,required=True)
 p.add_argument('--verifier',type=Path,default=Path(__file__).resolve().parents[1]/'host/analyze_events.py')
 a=p.parse_args();plan=json.loads(a.plan.read_text())
 for trial in plan['trials']:
  if trial.get('expect') not in (None,'baseline','single','double'):p.error('Unknown expected PI scenario')
  if trial.get('expect') and not a.verifier.is_file():p.error('Use --verifier pointing to deployed analyze_events.py')
  if trial.get('expect')=='baseline' and 'second_core' in trial:p.error('Baseline cannot request a second mutation')
 out=a.out.resolve();out.mkdir(parents=True,exist_ok=False)
 (out/'plan.json').write_text(json.dumps(plan,indent=2)+'\n')
 (out/'system.json').write_text(json.dumps(dict(uname=list(platform.uname()),kernel_boot_id=Path('/proc/sys/kernel/random/boot_id').read_text().strip(),collector_sha256=hashlib.sha256(a.collector.read_bytes()).hexdigest(),uio=a.uio,start_unix=time.time()),indent=2)+'\n')
 if a.hardware_manifest:shutil.copy2(a.hardware_manifest,out/'hardware-manifest.json')
 statuses=[]
 for index,trial in enumerate(plan['trials']):
  target=out/f'trial-{index+1:04d}'
  cmd=[str(a.collector.resolve()),'-u',a.uio,'-o',str(target),'-i',str(index+1),'-c',str(trial.get('core',0)),'-r',str(trial.get('register',21)),'-b',str(trial.get('bit',3)),'-t',str(trial.get('trigger',1)),'-s',str(trial.get('seconds',2)),'-T',str(trial.get('timeout_cycles',1000000))]
  if trial.get('domain'):
   cmd+=['-d',str(trial['domain']),'-a',str(trial.get('address',0x340)),'-A',str(trial.get('second_address',trial.get('address',0x340)))]
  if 'mask' in trial:cmd+=['-M',str(trial['mask'])]
  if 'second_mask' in trial:cmd+=['-K',str(trial['second_mask'])]
  if trial.get('image'):cmd+=['-l',str(Path(trial['image']).resolve())]
  if trial.get('irq',True):cmd+=['-I']
  if trial.get('expect')=='baseline':cmd+=['-N']
  if 'second_core' in trial:cmd+=['-C',str(trial['second_core']),'-B',str(trial.get('second_bit',4)),'-g',str(trial.get('delay_after_ack',8))]
  with (out/f'trial-{index+1:04d}.log').open('w') as f:
   process=subprocess.Popen(cmd,stdout=f,stderr=subprocess.STDOUT,start_new_session=True)
   try:rc=process.wait()
   except KeyboardInterrupt:
    process.send_signal(signal.SIGTERM)
    try:rc=process.wait(timeout=10)
    except subprocess.TimeoutExpired:process.kill();rc=process.wait()
  status=dict(trial=index+1,exit_code=rc,command=cmd)
  if not rc and trial.get('expect'):
   verification=[os.sys.executable,str(a.verifier.resolve()),str(target),'--pi','--expect',trial['expect'],'--out',str(target/'verification.json')]
   with (out/f'trial-{index+1:04d}-verify.log').open('w') as stream:
    checked=subprocess.run(verification,stdout=stream,stderr=subprocess.STDOUT)
   status.update(verification_exit_code=checked.returncode,verification_command=verification)
  statuses.append(status)
  # An invalid trial is retained. Do not continue on a possibly stuck MMIO/TCM link.
  if rc:break
 (out/'campaign.json').write_text(json.dumps(dict(trials=statuses,requested=len(plan['trials'])),indent=2)+'\n')
 files={str(f.relative_to(out)):hashlib.sha256(f.read_bytes()).hexdigest() for f in out.rglob('*') if f.is_file()}
 (out/'sha256.json').write_text(json.dumps(files,indent=2)+'\n')
 for f in out.rglob('*'):
  if f.is_file():
   with f.open('rb') as stream:os.fsync(stream.fileno())
 fd=os.open(out,os.O_RDONLY);os.fsync(fd);os.close(fd)
 return int(len(statuses)!=len(plan['trials']) or any(t['exit_code'] or t.get('verification_exit_code',0) for t in statuses))
if __name__=='__main__':raise SystemExit(main())
