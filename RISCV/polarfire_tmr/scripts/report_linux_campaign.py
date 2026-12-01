#!/usr/bin/env python3
"""Publish F-6 checks without folding them into historical V1/F-5 counts."""
import argparse,json,re
from pathlib import Path
from common import PORT,SOURCE,hashes

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--system-report',type=Path)
 a=p.parse_args();archive=PORT.parents[1];out=archive/'docs/data/mss-lab/linux-campaign-validation.json'
 runs={'rf':'rf','apb-loader':'unit2','router':'router','soc':'soc',
  'baseline':'baseline7','single':'single7','double':'double7','reload':'reload6',
  'uart-a':'uart-a','uart-b':'uart-b','uart2':'uart2'}
 checks={}
 for tag,suffix in runs.items():
  root=PORT/('build/mss-linux-f6-'+suffix);result=json.loads((root/'results.json').read_text())
  if not result['passed']:raise ValueError('Failed RTL run '+tag)
  stale=[name for name,digest in result['source_sha256'].items() if not Path(name).exists() or hashes([Path(name)])[name]!=digest]
  if stale:raise ValueError('Source changed after run '+tag+': '+str(stale))
  entry=dict(passed=True,run=str(root.relative_to(PORT)),source_sha256=result['source_sha256'],artifact_sha256=hashes([root/'results.json',root/'simulation.log']))
  if tag in ('baseline','single','double','reload'):
   verification=json.loads((root/'verification.json').read_text())
   if not verification['dut_functional_pass'] or not verification['acquisition_valid']:raise ValueError('Oracle failed '+tag)
   entry['verification']=verification
   entry['artifact_sha256'].update(hashes([root/n for n in ['events.hex','events.bin','metadata.json','memory.csv','verification.json']]))
   # Publish concise actual observations alongside the evidence, not transient waves.
   for n in ['verification.json','metadata.json','memory.csv']:
    (out.parent/('linux-'+tag+'-'+n)).write_bytes((root/n).read_bytes())
  checks[tag]=entry
 software=PORT/'build/mss-linux-f6-software-tests.log';text=software.read_text()
 count=re.search(r'Ran (\d+) tests',text)
 if not count or '\nOK\n' not in text:raise ValueError('Software checks incomplete')
 bundle=json.loads((PORT/'build/mss-linux-f6-bundle-02/result.json').read_text())
 overlay=json.loads((PORT/'build/mss-linux-f6-overlay/overlay-result.json').read_text())
 if not bundle['passed'] or not overlay['passed']:raise ValueError('Build/API check failed')
 system=json.loads(a.system_report.read_text()) if a.system_report else None
 report=dict(revision='F-6',origin='Server RTL simulation, userspace build and Libero checks; no physical board acquisitions',
  rtl_cases=len(checks),rtl_checks=checks,software_tests=dict(passed=True,count=int(count[1]),artifact_sha256=hashes([software])),
  tooling_sha256=hashes([PORT/'scripts'/name for name in ['run_lab_tests.py','verify_lab_trial.py','build_linux_bundle.py','report_linux_campaign.py','prepare_mss.py','integrate_mss.tcl','draw_mss_linux_architecture.py']]),
  linux_bundle=bundle,smartdesign_stub_check=overlay,full_mss_system=system,
  source_sha256=hashes([f for directory in ['rtl','linux','host','tests'] for f in (PORT/directory).rglob('*') if f.is_file() and '__pycache__' not in str(f)]),
  corrected_attempts=[dict(run='build/mss-linux-f6-unit',reason='Baseline test compared against stale RF value after a deliberate missing-ACK mutation; fixed pre-baseline snapshot'),
   dict(run='build/mss-linux-f6-single2',reason='APB polling missed one-cycle recovery pulse; TB now latches pulse and verifier checks timestamped FIFO record'),
   dict(run='build/mss-linux-f6-reload4',reason='Test incorrectly assumed a held READY value; corrected to qualify a new boot counter regardless of the held marker'),
   dict(run='build/mss-linux-f6-reload5',reason='SV hex literal adjacent to ternary token caused a compile error; added explicit spacing'),
   dict(run='build/mss-linux-f6-system',reason='Legacy vendor generator had unavailable X display; rerun with private Xvfb')],
  limitations=['No physical kit/FlashPro is attached to this server',
   'No board Linux boot, kernel-matched RISC-V module run, real UIO acquisition, network/SCP or electrical pin validation',
   'No timing signoff or programming image for this full MSS revision',
   'QUIET qualifies CPUs; autonomous DMA must be stopped by application before loader/snapshot handoff',
   'Readback and final DTCM signature use majority voting, not independent per-replica dumps',
   'RF emulation is not radiation testing; Linux/lab remain outside the DUT fault-tolerance boundary'])
 out.parent.mkdir(parents=True,exist_ok=True);out.write_text(json.dumps(report,indent=2)+'\n');print(out)

if __name__=='__main__':main()
