#!/usr/bin/env python3
"""Generate a pinned Linux-capable Discovery reference plus the TMR lab overlay.

No programming is performed. Vendor IP downloads and MSS generation are done by
Libero. The prepared reference retains DDR/Ethernet/UART/SD boot connectivity.
"""
import argparse,json,re,shutil,subprocess,os
from pathlib import Path
from common import PORT,SOURCE,tool_home,environment,inventory,tcl,hashes,qualify_includes
PIN='f09b6e0d545c69406dd1e3b4582c3827d6d79efd'

def main():
 p=argparse.ArgumentParser(description=__doc__)
 p.add_argument('--reference',required=True,type=Path);p.add_argument('--work',required=True,type=Path)
 p.add_argument('--generate',action='store_true')
 p.add_argument('--synthesize',action='store_true',help='Generate integration and synthesize the complete reference plus TMR lab')
 p.add_argument('--offline',action='store_true',help='Use installed vault IP; skip vendor download_core block')
 p.add_argument('--legacy-runtime',type=Path,help='Private runtime root with usr/lib/i386-linux-gnu for legacy IP generators')
 p.add_argument('--vault',type=Path,help='Use this vault only for the child Libero process')
 p.add_argument('--pf-ccc-version',help='Pin the PF_CCC component version instead of the reference wildcard')
 a=p.parse_args();ref=a.reference.resolve();work=a.work.resolve()
 selected_vault=(a.vault or Path(os.environ.get('MSCC_IDE_VAULT_LOCATION',str(Path.home()/'microchip/common/vault')))).resolve()
 if a.legacy_runtime and not (a.legacy_runtime/'usr/lib/i386-linux-gnu').is_dir():p.error('Legacy runtime directory is missing i386 libraries')
 if a.vault and not (selected_vault/'index.xml').is_file():p.error('Selected vault has no index.xml')
 if a.pf_ccc_version and not re.fullmatch(r'\d+\.\d+\.\d+',a.pf_ccc_version):p.error('Invalid PF_CCC version')
 revision=subprocess.check_output(['git','-C',ref,'rev-parse','HEAD'],text=True).strip()
 if revision!=PIN:p.error('Reference revision differs from reviewed '+PIN)
 if subprocess.check_output(['git','-C',ref,'status','--porcelain'],text=True).strip():p.error('Reference checkout has local changes')
 if work.exists():p.error('Use fresh --work')
 shutil.copytree(ref,work,ignore=shutil.ignore_patterns('.git'))
 stage=work/'tmro_sources';files=[]
 for f in (SOURCE/'rtl').rglob('*'):
  if not f.is_file():continue
  target=stage/f.relative_to(SOURCE);target.parent.mkdir(parents=True,exist_ok=True);text='`define FPGA_SOURCE\n`define POLARFIRE\n`define TMRO_BOARD_FI\n'+f.read_text()
  if f.name=='tmro_core_pkg.sv':text='`ifndef POLARFIRE_TMRO_PKG_DEFINED\n`define POLARFIRE_TMRO_PKG_DEFINED\n'+text+'\n`endif\n'
  elif 'tmro_core_pkg::' in text:text='`include "tmro_core_pkg.sv"\n'+text
  def keep(m):return '(* '+m[1]+', syn_preserve=1, syn_noprune=1, syn_keep=1 *)' if 'DONT_TOUCH' in m[1] else m[0]
  target.write_text(re.sub(r'\(\*\s*(.*?)\s*\*\)',keep,text,flags=re.S))
 incs,rtl=inventory();files=[stage/f.relative_to(SOURCE) for f in rtl]
 for line in (PORT/'filelist/lab.f').read_text().splitlines():
  f=PORT/line;target=stage/'platform'/f.name;target.parent.mkdir(exist_ok=True);target.write_text('`define FPGA_SOURCE\n`define POLARFIRE\n`define TMRO_BOARD_FI\n'+f.read_text());files.append(target)
 qualify_includes(stage)
 # Debian emits warnings on stderr even when MSS generation exits successfully.
 # Tcl exec treats stderr as failure; merge it while preserving the exit code.
 vendor=work/'MPFS_DISCOVERY_KIT_REFERENCE_DESIGN.tcl'
 text=vendor.read_text()
 text='\n'.join(line+' 2>@1' if 'exec $mss_config_loc -GENERATE' in line else line for line in text.splitlines())+'\n'
 transformations=[]
 if a.offline:
  pattern=r'\ttry \{\n.*?\n\t\} on error err \{\n.*?\n\t\}'
  match=re.search(pattern,text,re.S)
  if not match or match[0].count('download_core -vlnv')!=33:raise ValueError('Pinned reference download block changed')
  text=text[:match.start()]+'puts "TMRO_OFFLINE_VAULT: vendor downloads skipped"'+text[match.end():]
  transformations.append('Skipped reference download block; use installed vault')
 vendor.write_text(text)
 if a.pf_ccc_version:
  component=work/'script_support/components/PF_CCC_C0.tcl'
  original=component.read_text()
  if original.count('Actel:SgCore:PF_CCC:*')!=1:raise ValueError('Unexpected PF_CCC component source')
  component.write_text(original.replace('Actel:SgCore:PF_CCC:*','Actel:SgCore:PF_CCC:'+a.pf_ccc_version))
  transformations.append('Pinned PF_CCC:'+a.pf_ccc_version)
 commands=['source '+tcl(work/'MPFS_DISCOVERY_KIT_REFERENCE_DESIGN.tcl')]
 commands+=['create_links -hdl_source '+tcl(f) for f in files]
 commands+=['build_design_hierarchy']
 opts='set_option -hdl_define -set {FPGA_SOURCE POLARFIRE TMRO_BOARD_FI}\nset_option -include_path '+tcl(';'.join(str(stage/i.relative_to(SOURCE)) for i in incs))+'\nset_option -preserve_registers 1\nset_option -resource_sharing 0'
 commands+=['configure_tool -name SYNTHESIZE -params {SYNPLIFY_OPTIONS:'+opts+'}']
 commands+=['source '+tcl(PORT/'scripts/integrate_mss.tcl'),'derive_constraints_sdc']
 # DUT divided-clock constraints, appended to the derived constraints for synthesis.
 syn_sdc=PORT/'constraints/mss_synth.sdc'
 commands+=['create_links -sdc '+tcl(syn_sdc),'organize_tool_files -tool SYNTHESIZE -file '+tcl(work/'MPFS_DISCOVERY/constraint/MPFS_DISCOVERY_KIT_derived_constraints.sdc')+' -file '+tcl(syn_sdc)+' -module {MPFS_DISCOVERY_KIT::work} -input_type {constraint}']
 commands+=['save_project','puts "TMRO_MSS_GENERATION_PASS"']
 if a.synthesize:commands+=['run_tool -name SYNTHESIZE','save_project','puts "TMRO_MSS_SYNTHESIS_PASS"']
 commands+=['close_project','exit']
 script=work/'generate_tmro.tcl';script.write_text('\n'.join(commands)+'\n')
 (work/'provenance.json').write_text(json.dumps(dict(reference_commit=revision,legacy_runtime=str(a.legacy_runtime.resolve()) if a.legacy_runtime else None,offline=a.offline,pf_ccc_version=a.pf_ccc_version,transformations=transformations,vault_location=str(selected_vault),installed_vault_sha256=hashes([selected_vault/'index.xml']) if (selected_vault/'index.xml').exists() else {},reference_url='https://github.com/polarfire-soc/polarfire-soc-discovery-kit-reference-design',rtl_sha256=hashes([f for f in (SOURCE/'rtl').rglob('*') if f.is_file()]),platform_sha256=hashes(list((PORT/'rtl').glob('*.sv'))),generate_script_sha256=hashes([script,PORT/'scripts/integrate_mss.tcl'])),indent=2)+'\n')
 if a.generate or a.synthesize:
  env=environment()
  if a.vault:env['MSCC_IDE_VAULT_LOCATION']=str(selected_vault)
  if a.legacy_runtime:
   runtime=a.legacy_runtime.resolve()
   env['LD_LIBRARY_PATH']=':'.join([str(runtime/'usr/lib/i386-linux-gnu'),str(runtime/'lib/i386-linux-gnu'),str(tool_home()/'Designer/lib'),env.get('LD_LIBRARY_PATH','')])
   env['PATH']=str(runtime/'usr/bin')+os.pathsep+env.get('PATH','')
  with (work/'generation.log').open('w') as f:r=subprocess.run([tool_home()/'Designer/bin/libero','SCRIPT:'+str(script)],cwd=work,env=env,stdout=f,stderr=subprocess.STDOUT)
  text=(work/'generation.log').read_text(errors='replace');generated='TMRO_MSS_GENERATION_PASS' in text;synthesized='TMRO_MSS_SYNTHESIS_PASS' in text;ok=r.returncode==0 and generated and (not a.synthesize or synthesized)
  (work/'generation-result.json').write_text(json.dumps(dict(passed=ok,exit_code=r.returncode,generation_passed=generated,synthesis_requested=a.synthesize,synthesis_passed=synthesized),indent=2)+'\n');print('PASS' if ok else 'FAIL',work/'generation.log');return int(not ok)
 print('Prepared:',script)
 return 0
if __name__=='__main__':raise SystemExit(main())
