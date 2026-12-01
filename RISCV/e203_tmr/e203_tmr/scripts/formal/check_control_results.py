#!/usr/bin/env python3
"""Check the recorded pilot findings as regression expectations, not DUT PASS."""
import argparse,json
from pathlib import Path

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('report',type=Path);a=p.parse_args()
 d=json.loads(a.report.read_text());rows=d['tests']
 assert len(rows)==25==len({r['tag'] for r in rows})
 baseline=[r for r in rows if not r['fault']];assert len(baseline)==5
 assert all(r['status']=='BOUNDED_PASS' for r in baseline)
 tolerated={'controller-m0-watchdog','controller-m0-enable'}
 for r in rows:
  assert r['cover']=='REACHED',r['tag']
  if r['fault']:
   expected='BOUNDED_PASS' if r['tag'] in tolerated else 'COUNTEREXAMPLE'
   assert r['status']==expected,(r['tag'],r['status'],expected)
  if r['status']=='COUNTEREXAMPLE':
   replay=r['replay'];assert replay['status']=='PASS' and replay['violation_mask']>0,r['tag']
   assert len(replay['events'])==1
   assert 0<=replay['events'][0]['bit']<r['width']
 soc={r['tag']:r for r in d['soc']};assert len(soc)==5
 for tag in ('control-crc-clean','control-crc-trigger-only'):
  assert soc[tag]['runner_pass'] and soc[tag]['signature_pass'] and not soc[tag]['violations']
 for tag in ('control-crc-state','control-crc-reset_count','control-crc-pc_issued'):
  assert soc[tag]['injection_confirmed'] and soc[tag]['violations']>0 and not soc[tag]['runner_pass']
 assert soc['control-crc-state']['signature_pass'] and soc['control-crc-reset_count']['signature_pass']
 assert soc['control-crc-pc_issued']['timeout'] and not soc['control-crc-pc_issued']['signature_pass']
 print('Expected findings reproduced: 18 formal counterexamples + 3 SoC violations; 5 formal baselines and 2 SoC controls pass.')
 print('This checks regression expectations; it does not declare the faulted DUT safe.')
if __name__=='__main__':main()
