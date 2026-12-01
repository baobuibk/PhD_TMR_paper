#!/usr/bin/env python3
"""Report the DTCM ECC extension using completed, current-source test evidence."""
import argparse,json,re
from pathlib import Path
from common import PORT,hashes

def main():
 p=argparse.ArgumentParser(description=__doc__)
 p.add_argument('--out',type=Path,required=True)
 p.add_argument('--synthesis',type=Path,required=True)
 a=p.parse_args()
 unit={name:PORT/'build'/folder for name,folder in [
  ('codeword','dtcm-ecc-unit-final'),('controller','dtcm-ecc-ctrl-final'),
  ('tmr_lab','dtcm-ecc-tmr-parity-final-03')]}
 suites={name:PORT/'build'/folder for name,folder in [
  ('tmr','dtcm-ecc-regression-final'),('single','dtcm-ecc-single-final'),
  ('fpga','dtcm-ecc-fpga-final')]}
 rows={};ok=True
 def current(record):
  # Some runners list unused sources too. Require exact final source equality,
  # including test tops, rather than assuming a change is irrelevant.
  h=record['source_sha256'];return h==hashes([Path(x) for x in h])
 for name,w in unit.items():
  d=json.loads((w/'results.json').read_text());same=current(d)
  log=(w/'simulation.log').read_text()
  match=re.search(r'TEST_PASS \[DTCM_ECC\] checks=(\d+)',log)
  actual_checks=int(match[1]) if match else None
  row=dict(passed=d['passed'] and same and (name!='codeword' or actual_checks==93451),source_current=same,
           codeword_checks=actual_checks,
           evidence=str((w/'results.json').relative_to(PORT)),
           artifacts_sha256=hashes([w/'results.json',w/'simulation.log']))
  rows[name]=row;ok=ok and row['passed']
 for name,w in suites.items():
  d=json.loads((w/'results.json').read_text());m=json.loads((w/'manifest.json').read_text());same=current(m)
  row=dict(passed=d['total']==d['completed']==d['passed'] and same,
           total=d['total'],completed=d['completed'],passed_cases=d['passed'],source_current=same,
           evidence=str((w/'results.json').relative_to(PORT)),
           artifacts_sha256=hashes([w/'results.json',w/'manifest.json']))
  rows[name]=row;ok=ok and row['passed']
 s=json.loads(a.synthesis.read_text());same=current(s['manifest'])
 parity=(s.get('netlist_check') or {}).get('dtcm_ecc_check_blocks',{})
 ecc_storage=parity=={'0':20,'1':20,'2':20}
 srr=Path(s['netlist_check']['netlist']).with_suffix('.srr')
 timing=re.search(r'^e203_cpu_top\|clk\s+([\d.]+) MHz\s+([\d.]+) MHz\s+([\d.]+)\s+([\d.]+)\s+(-?[\d.]+)',srr.read_text(errors='replace'),re.M)
 if not timing:raise RuntimeError('Missing CPU synthesis timing estimate')
 timing_record=dict(requested_mhz=float(timing[1]),estimated_mhz=float(timing[2]),slack_ns=float(timing[5]),timing_met=float(timing[5])>=0,scope='Unrouted inferred-clock estimate, not board timing signoff')
 rows['cpu_synthesis']=dict(passed=s['passed'] and same and ecc_storage,source_current=same,
  dtcm_ecc_check_blocks=parity,timing=timing_record,
  scope='PolarFire MPFS095T CPU top synthesis and structural TMR audit; no route/timing signoff',
  evidence=str(a.synthesis.resolve().relative_to(PORT)),artifacts_sha256=hashes([a.synthesis,srr,PORT/'scripts/check_netlist.py']))
 ok=ok and rows['cpu_synthesis']['passed']
 report=dict(passed=ok,feature='Byte SECDED DTCM before TMR voting',
  codeword=dict(data_bits=8,check_bits=5,per_word_data_bits=32,per_word_check_bits=20),
  unit_checks=rows['codeword']['codeword_checks'],integrated_cases=sum(v['total'] for k,v in rows.items() if k in suites),
  checks=rows,timing_closed=False,limitations=['CPU synthesis has negative inferred-clock slack; no board operating frequency is established',
   'No autonomous DTCM writeback scrubber',
   'SECDED guarantees are per byte codeword; no arbitrary multi-bit/common-mode coverage',
   'Board execution, physical fault injection, place-and-route and timing signoff unverified'])
 a.out.parent.mkdir(parents=True,exist_ok=True);a.out.write_text(json.dumps(report,indent=2)+'\n')
 print('PASS' if ok else 'FAIL',a.out)
 return int(not ok)
if __name__=='__main__':raise SystemExit(main())
