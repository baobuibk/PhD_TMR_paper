#!/usr/bin/env python3
"""Decode actual DUT-clock event records; acquisition success is not DUT success."""
import argparse,csv,json,struct
from pathlib import Path

def decode(data):
 if len(data)%32:raise ValueError('Truncated 32-byte event record')
 rows=[];last=-1
 for words in struct.iter_unpack('<8I',data):
  flags,lo,hi,monitor,pc,gpio,p0,p1=words;tick=lo+(hi<<32)
  if tick<=last:raise ValueError('Non-monotonic DUT timestamp')
  last=tick;rows.append(dict(tick=tick,flags=flags&255,descriptor=flags>>16,monitor=monitor,pc=pc,gpio=gpio,payload0=p0,payload1=p1,
   domain=(flags>>8)&3,hook_error=bool(flags&(1<<10)),critical=monitor&1,safe=(monitor>>6)&1,reset=(monitor>>8)&1,state=(monitor>>9)&7))
 return rows

def evaluate(root,pi=False,expect=None):
 meta=json.loads((root/'metadata.json').read_text());rows=decode((root/'events.bin').read_bytes())
 errors=[]
 if not meta.get('acquisition_valid') or meta.get('dropped') or len(rows)!=meta['records']:errors.append('Invalid or incomplete acquisition')
 injections=[r for r in rows if r['flags']&3]
 if len(injections)!=meta['requested_count']:errors.append('Missing/extra injection ACK')
 for i,row in enumerate(injections):
  bit=meta['bit'] if i==0 else meta['second_bit'];core=meta['core'] if i==0 else meta['second_core']
  domain=meta.get('domain',0);address=meta.get('address',0) if i==0 else meta.get('second_address',0)
  target=((meta['register']<<8)|core) if domain==0 else ((address<<2)|core) if domain==1 else ((address&0xfffc)|core)
  if row['domain']!=domain or row['descriptor']!=target:errors.append('Injection target/domain mismatch')
  mask=meta.get('mask' if i==0 else 'second_mask',1<<bit)
  if row['hook_error'] or row['payload1']!=(row['payload0']^mask):errors.append('Stored-state operation not confirmed')
 acquisition_ok=not errors
 sampled_safe_output_pass=not any(r['safe'] and r['gpio']!=0 for r in rows)
 if not sampled_safe_output_pass:errors.append('Unsafe sampled actuator output')
 ack_ticks=[r['tick'] for r in injections]
 safe_ticks=[r['tick'] for r in rows if r['safe']]
 reset_ticks=[r['tick'] for r in rows if r['reset']]
 recovery_ticks=[r['tick'] for i,r in enumerate(rows) if r['monitor']&32 and (i==0 or not rows[i-1]['monitor']&32)]
 def latency(ticks,origin):return next((t-origin for t in ticks if t>=origin),None)
 intervals=[];start=None
 for row in rows:
  if row['critical'] and start is None:start=row['tick']
  if not row['critical'] and start is not None:
   intervals.append(dict(start=start,end=row['tick'],ended_by='marker fell; completion versus reset requires application evidence'));start=None
 if start is not None:intervals.append(dict(start=start,end=None,ended_by='capture ended'))
 signature=None
 if pi:
  with (root/'memory.csv').open() as stream:
   mem={int(r['offset'],16):int(r['value'],16) for r in csv.DictReader(stream)}
  integral=0;expected=[]
  for i in range(32):
   e=220-(180+(i*7)%50);integral=min(128,max(-128,integral+e));expected.append(min(255,max(0,3*e+integral)))
  signature=mem.get(0x204)==1 and mem.get(0x200)==sum((i+1)*v for i,v in enumerate(expected))
  signature=signature and all(mem.get(0x100+i*4)==v and mem.get(0x300+i*4)==0x55aa33cc for i,v in enumerate(expected))
  if not signature:errors.append('PI memory signature mismatch')
 if expect:
  if not pi:errors.append('Scenario verification requires the PI application oracle')
  expected_count={'baseline':0,'single':1,'double':2}[expect]
  if meta['requested_count']!=expected_count:errors.append('Scenario injection count mismatch')
  if not intervals or not any(i['end'] is not None for i in intervals):errors.append('No closed critical interval observed')
  if any(not r['critical'] for r in injections):errors.append('Mutation occurred outside critical task')
  if expect in ('baseline','single'):
   if safe_ticks or reset_ticks:errors.append('Unexpected fail-safe/reset in baseline or single-fault trial')
   if expect=='single' and (not ack_ticks or latency(recovery_ticks,ack_ticks[0]) is None):errors.append('Recovery after first mutation absent')
  elif len(ack_ticks)==2:
   safe=latency(safe_ticks,ack_ticks[1]);reset=latency(reset_ticks,ack_ticks[1])
   if safe is None or reset is None or safe>reset:errors.append('Second-fault safe-before-reset sequence absent')
   if meta.get('final_boot',0)<=meta.get('initial_boot',0) or not meta.get('fresh_job_triggered'):errors.append('Reboot and separately triggered post-reset job not confirmed')
 return dict(acquisition_valid=acquisition_ok,errors=errors,events=len(rows),confirmed_operations=len(injections),confirmed_mutations=sum(meta.get('mask' if i==0 else 'second_mask',1<<(meta['bit'] if i==0 else meta['second_bit']))!=0 for i in range(len(injections))),
  expected_scenario=expect,dut_functional_pass=(not errors) if pi and expect and acquisition_ok else None,
  sampled_safe_output_pass=sampled_safe_output_pass,fail_safe_observed=any(r['safe'] for r in rows),reset_observed=any(r['reset'] for r in rows),
  injection_ack_ticks=ack_ticks,observed_ack_separation_cycles=ack_ticks[1]-ack_ticks[0] if len(ack_ticks)==2 else None,
  second_ack_to_safe_cycles=latency(safe_ticks,ack_ticks[1]) if len(ack_ticks)==2 else None,
  second_ack_to_reset_request_cycles=latency(reset_ticks,ack_ticks[1]) if len(ack_ticks)==2 else None,
  first_ack_to_recovery_done_cycles=latency(recovery_ticks,ack_ticks[0]) if ack_ticks else None,
  recovery_done_ticks=recovery_ticks,critical_high_intervals=intervals,pi_majority_signature_pass=signature,
  claim='Sampled hardware observations; no radiation cross-section or unsampled-pad guarantee')

def main():
 p=argparse.ArgumentParser();p.add_argument('trial',type=Path);p.add_argument('--pi',action='store_true');p.add_argument('--expect',choices=['baseline','single','double']);p.add_argument('--out',type=Path,required=True);a=p.parse_args()
 try:r=evaluate(a.trial,a.pi,a.expect)
 except (OSError,ValueError,KeyError,TypeError) as error:
  r=dict(acquisition_valid=False,errors=[str(error)],pi_majority_signature_pass=None)
 a.out.write_text(json.dumps(r,indent=2)+'\n');print(json.dumps(r,indent=2));return int(bool(r['errors']))
if __name__=='__main__':raise SystemExit(main())
