#!/usr/bin/env python3
"""Audit a completed real-vendor MSS + TMR lab synthesis; no board claims."""
import argparse,json,re
from pathlib import Path
from common import hashes,PORT
from check_netlist import inspect

def main():
 p=argparse.ArgumentParser(description=__doc__)
 p.add_argument('--work',type=Path,required=True)
 p.add_argument('--out',type=Path,required=True)
 p.add_argument('--vault-provenance',type=Path)
 p.add_argument('--resume-compile-log',type=Path,help='Audit an interrupted orchestration using mapper success and a separately completed Libero COMPILE log')
 p.add_argument('--resume-synthesis-log',type=Path,help='Log of a resumed Libero SYNTHESIZE/save after an interrupted orchestration')
 a=p.parse_args();work=a.work.resolve()
 provenance=json.loads((work/'provenance.json').read_text());log=(work/'generation.log').read_text(errors='replace')
 project=work/'MPFS_DISCOVERY';top='MPFS_DISCOVERY_KIT';vm=project/'synthesis'/f'{top}.vm'
 recovery_artifacts=[]
 if a.resume_compile_log or a.resume_synthesis_log:
  resume=(a.resume_synthesis_log or a.resume_compile_log).resolve();resume_text=resume.read_text(errors='replace')
  mapper=project/'synthesis/synlog'/f'{top}_fpga_mapper.srr'
  mapped=mapper.is_file() and 'Mapper successful!' in mapper.read_text(errors='replace')
  compiled='TMRO_MSS_RESUME_COMPILE_PASS' in resume_text
  resumed_synthesis='TMRO_MSS_RESUME_SYNTHESIS_PASS' in resume_text
  generated=(project/'component/work'/top/f'{top}.v').is_file() and f"'{top}' was successfully generated." in log
  result=dict(passed=bool(generated and mapped and (resumed_synthesis if a.resume_synthesis_log else compiled)),exit_code=None,
   original_orchestration_interrupted=True,generation_passed=generated,
   synthesis_requested=True,synthesis_passed=bool(mapped),libero_compile_command_passed=compiled if a.resume_compile_log else None,
   libero_synthesis_completed=resumed_synthesis,
   recovery_basis='Completed Synplify mapper report plus explicit resumed Libero tool/save marker; original orchestration exit unknown')
  state=re.search(r'(?m)^TMRO_SYNTHESIS_STATE=(.+)$',resume_text)
  result['libero_synthesis_state']=state[1] if state else None
  result['libero_native_compile_completed']=bool(resumed_synthesis and 'Synthesis completed.' in resume_text and (project/'designer'/top/f'{top}_compile_netlist.log').is_file())
  recovery_artifacts=[resume,mapper,work/('resume_synthesis.tcl' if a.resume_synthesis_log else 'resume_compile.tcl')]
 else:
  result=json.loads((work/'generation-result.json').read_text())
 check=inspect(vm,'soc',top) if result.get('synthesis_passed') and vm.is_file() else None
 if check:(work/'netlist-check.json').write_text(json.dumps(check,indent=2)+'\n')
 # Look for an actual silicon MSS primitive instance, excluding the HDL wrapper.
 hard_mss_types=[]
 if check:
  text=vm.read_text()
  candidates=re.findall(r'(?m)^\s*(MSS|PFSOC_MSS)\s+(?:\\\S+|\w+)\s*\(',text)
  hard_mss_types=sorted(set(candidates))
 components=[]
 for name,vendor,library,core,version in re.findall(r"Component '([^']+)' was successfully created and configured with vendor:(\S+) library:(\S+) name:(\S+) version:([^\s.]+\.[^\s.]+\.[^\s.]+)\.",log):
  components.append(dict(component=name,vendor=vendor,library=library,core=core,version=version))
 artifacts=recovery_artifacts+[work/'generation-result.json',work/'provenance.json',work/'generate_tmro.tcl',work/'generation.log',
  project/'component/work'/top/f'{top}.v',project/'constraint'/f'{top}_derived_constraints.sdc',
  project/'synthesis'/f'{top}.srr',vm,project/'MPFS_DISCOVERY.prjx',
  project/'tooldata'/f'{top}_tools.xml',
  project/'designer'/top/f'{top}_compile_netlist.log']
 synthesis_report=(project/'synthesis'/f'{top}.srr').read_text(errors='replace') if vm.is_file() else ''
 lut_match=re.search(r'Total LUTs:\s+(\d+)',synthesis_report)
 mapped_resources=dict(luts=int(lut_match[1]) if lut_match else None,
  sles=check['resources'].get('SLE') if check else None,
  ram1k20=check['resources'].get('RAM1K20') if check else None,
  ram64x12=check['resources'].get('RAM64x12') if check else None,
  scope='Whole Discovery reference plus instrumented TMR lab; synthesis counts, before P&R interface logic')
 archive=json.loads(a.vault_provenance.read_text()) if a.vault_provenance else None
 passed=bool(result.get('passed') and result.get('synthesis_passed') and check and check['passed'] and hard_mss_types)
 report=dict(passed=passed,scope='Complete pinned Discovery Kit reference + FIC3 router + TMR laboratory',
  evidence='Libero/Synplify synthesis with real vendor IP, not FPGA/board measurements',
  vendor_interfaces_stubbed=False,device='MPFS095T-1FCSG325E',top=top,result=result,
  provenance=provenance,official_megavault=archive,configured_vendor_components=components,
  hard_mss_primitive_types=hard_mss_types,netlist_check=check,mapped_resources=mapped_resources,
  artifact_sha256=hashes([f for f in artifacts if f.is_file()]),
  smartdesign_warnings=list(dict.fromkeys(line for line in log.splitlines() if line.startswith('Warning:') and any(s in line for s in ['address space','ID width mismatch','Floating output pin']))),
  validated=dict(project_generation=bool(result.get('generation_passed')),synthesis=bool(result.get('synthesis_passed')),
   mapped_tmr_storage=bool(check and check['passed']),physical_placement=False,timing_signoff=False,
   bitstream=False,board_boot_linux=False,board_injection=False,filesystem_and_scp_on_board=False),
  limits=['Hard MSS is a silicon primitive, not three soft CPU replicas',
   'Mapped logical cell separation is not physical placement separation',
   'Libero COMPILE acceptance is recorded separately from physical implementation',
   'No place-and-route, FPGA programming, Linux boot, or board SCP result',
   'Reference AXI address/ID warnings require review before board operation'])
 a.out.parent.mkdir(parents=True,exist_ok=True);a.out.write_text(json.dumps(report,indent=2)+'\n')
 print('PASS' if passed else 'FAIL',a.out);print('Hard MSS',hard_mss_types)
 return int(not passed)
if __name__=='__main__':raise SystemExit(main())
