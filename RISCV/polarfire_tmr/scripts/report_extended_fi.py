#!/usr/bin/env python3
"""Audit F-7 RTL/host checks with explicit distinction from MSS board tests."""
import argparse,csv,hashlib,json,re
from pathlib import Path
from common import PORT,SOURCE,hashes

def current(mapping):
 stale=[]
 for name,digest in mapping.items():
  path=Path(name)
  if not path.is_absolute():path=PORT/path
  if not path.exists() or hashlib.sha256(path.read_bytes()).hexdigest()!=digest:stale.append(name)
 if stale:raise ValueError('Inputs changed since test: '+str(stale))

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--synthesis',type=Path);a=p.parse_args()
 archive=PORT.parents[1];out=archive/'docs/data/extended-fi';out.mkdir(parents=True,exist_ok=True)
 cases=['rf','csr','tcm','apb','soc','router','baseline','single','double','csr-single','csr-double','reload']
 checks={}
 for name in cases:
  run=PORT/('build/f7-v3-tcm' if name=='tcm' else 'build/f7-v2-'+name)
  result=json.loads((run/'results.json').read_text())
  if not result['passed']:raise ValueError('RTL case failed: '+name)
  current(result['source_sha256'])
  entry=dict(passed=True,run=str(run.relative_to(PORT)),source_sha256=result['source_sha256'],artifacts_sha256=hashes([run/'results.json',run/'simulation.log']))
  if name in ['baseline','single','double','csr-single','csr-double','reload']:
   verification=json.loads((run/'verification.json').read_text())
   if not verification['acquisition_valid'] or not verification['dut_functional_pass']:raise ValueError('Oracle failed: '+name)
   entry['oracle']=verification
   entry['artifacts_sha256'].update(hashes([run/f for f in ['metadata.json','events.bin','events.hex','memory.csv','verification.json']]))
   for file in ['metadata.json','memory.csv','verification.json']:(out/(name+'-'+file)).write_bytes((run/file).read_bytes())
  checks[name]=entry
 tcm=PORT/'build/f7-v3-tcm/tcm-operations.csv'
 with tcm.open() as stream:operations=list(csv.DictReader(stream))
 if len(operations)!=15 or any(int(r['post'],16)!=int(r['pre'],16)^int(r['mask'],16) for r in operations):raise ValueError('Invalid actual RAM operation records')
 (out/'tcm-operations.csv').write_bytes(tcm.read_bytes())
 compatibility=PORT/'build/f7-compat-v2';control=json.loads((compatibility/'results.json').read_text())
 if control['passed']!=3:raise ValueError('Macro-disabled controls failed')
 current(json.loads((compatibility/'manifest.json').read_text())['source_sha256'])
 log=PORT/'build/f7-software-tests.log';text=log.read_text();count=re.search(r'Ran (\d+) tests',text)
 if not count or '\nOK\n' not in text or 'skipped=' in text:raise ValueError('Software checks incomplete')
 bundle=json.loads((PORT/'build/f7-linux-bundle-03/result.json').read_text())
 if not bundle['passed']:raise ValueError('RV64 bundle failed')
 current(bundle['source_sha256'])
 synthesis=json.loads((a.synthesis/'result.json').read_text()) if a.synthesis else None
 if synthesis:
  if not synthesis['passed']:raise ValueError('Lab synthesis failed')
  current(synthesis['manifest']['source_sha256'])
 mapped=None
 if synthesis:
  rpt=a.synthesis/'project/synthesis/tmro_mss_lab_top.srr'
  lut=re.search(r'Total LUTs:\s+(\d+)',rpt.read_text())
  resources=synthesis['netlist_check']['resources']
  mapped=dict(luts=int(lut[1]) if lut else None,sles=resources.get('SLE'),ram1k20=resources.get('RAM1K20'),ram64x12=resources.get('RAM64x12'),scope='Instrumented TMR SoC lab block; excludes hard MSS and vendor reference platform; pre-P&R',artifacts_sha256=hashes([rpt,a.synthesis/'libero.log',a.synthesis/'result.json']))
 sources=[f for directory in ['rtl','linux','host','tests'] for f in (PORT/directory).rglob('*') if f.is_file() and '__pycache__' not in str(f)]
 report=dict(revision='F-7',origin='Server RTL simulation and build checks; MSS debug/ECC hardware campaigns unexecuted',
  lab_cases=len(checks),rtl=checks,macro_disabled_controls=control,
  ram_operations=dict(total=15,mutations=sum(int(r['mask'],16)!=0 for r in operations),probes=sum(int(r['mask'],16)==0 for r in operations),artifacts_sha256=hashes([tcm])),
  csr_unit=dict(mutation_operations=17,unique_addresses=16,scope='Directed supported fields; not an exhaustive bit/time sweep'),
  software=dict(passed=True,count=int(count[1]),artifacts_sha256=hashes([log]),mss_scope='Mock OpenOCD backend/socket protocol and ECC counter arithmetic; no silicon execution'),
  linux_bundle=bundle,lab_synthesis=synthesis,mapped_resources=mapped,
  native_cache_workload=dict(origin='Host native CPU smoke only; no ECC injection',result=json.loads((PORT/'build/f7-cache-workload.json').read_text()),artifacts_sha256=hashes([PORT/'build/f7-cache-workload.json',PORT/'build/f7-cache-workload'])),
  source_sha256=hashes(sources),tooling_sha256=hashes([PORT/'scripts'/n for n in ['report_extended_fi.py','verify_lab_trial.py','draw_extended_fi.py','build_linux_bundle.py']]),
  validated=dict(csr_storage=True,quiesced_ram_rmw=True,csr_critical_pi=True,macro_disabled_selected_controls=True,
   lab_synthesis=bool(synthesis),full_mss_f7_synthesis=False,physical_debug_injection=False,mss_ecc_injection=False,board_linux=False,timing_signoff=False),
  limits=['Quiesced RAM injection only; runtime RAM injection unimplemented',
   'Both slots share one domain; mixed-domain pairs are not implemented',
   'FPGA_SOURCE common clock profile; ECC-TCM and gated-clock ASIC profiles unvalidated',
   'RAM two-replica records prove stored state; not an application/fail-safe guarantee for arbitrary memory faults',
   'Debugger halt alters timing and scope follows configured OpenOCD SMP topology',
   'MSS L2 counter evidence cannot uniquely identify target hart/address',
   'Historical F-6 full MSS resource results do not describe F-7 instrumentation'])
 (out/'validation.json').write_text(json.dumps(report,indent=2)+'\n');print(out/'validation.json')

if __name__=='__main__':main()
