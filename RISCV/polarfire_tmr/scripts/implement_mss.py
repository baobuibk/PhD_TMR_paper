#!/usr/bin/env python3
"""Place, route and time a synthesized full-MSS project; never program a device.

Run after prepare_mss.py --synthesize. Export of the .job is a separate step
(export_discovery_job.py), which applies the same timing gate.
"""
import argparse,json,re,subprocess
from pathlib import Path
from common import PORT,environment,tool_home,tcl,hashes
from export_discovery_job import GATE

PDC=['io/MPFS_DISCOVERY_KIT_BANK_SETTINGS.pdc','io/MPFS_DISCOVERY_KIT_BOARD_MISC.pdc','io/MPFS_DISCOVERY_MAC.pdc',
     'io/MPFS_DISCOVERY_mikroBUS.pdc','io/MPFS_DISCOVERY_RPi.pdc','io/MPFS_DISCOVERY_UARTS.pdc',
     'io/MPFS_DISCOVERY_7_SEG.pdc','fp/SW_PLL.pdc']


def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--work',type=Path,required=True,help='prepare_mss.py work directory')
    p.add_argument('--legacy-runtime',type=Path);a=p.parse_args();work=a.work.resolve()
    if not json.loads((work/'generation-result.json').read_text())['synthesis_passed']:p.error('Synthesis has not passed')
    project=work/'MPFS_DISCOVERY/MPFS_DISCOVERY.prjx';base=work/'MPFS_DISCOVERY/constraint';sdc=PORT/'constraints/mss_impl.sdc'
    derived=base/'MPFS_DISCOVERY_KIT_derived_constraints.sdc';top=' -module {MPFS_DISCOVERY_KIT::work} -input_type {constraint}'
    files=lambda items:' '.join('-file '+tcl(f) for f in items)
    commands=['open_project -file '+tcl(project),'create_links -sdc '+tcl(sdc),
        'organize_tool_files -tool PLACEROUTE '+files([base/x for x in PDC]+[derived,sdc])+top,
        'organize_tool_files -tool VERIFYTIMING '+files([derived,sdc])+top,
        'save_project','run_tool -name PLACEROUTE','save_project','puts "TMRO_MSS_ROUTE_PASS"',
        'run_tool -name VERIFYTIMING','puts "TMRO_MSS_TIMING_STATE=[get_tool_state -name VERIFYTIMING]"','save_project',
        'timing_gate '+tcl(work/'MPFS_DISCOVERY/designer')+' TMRO','close_project','puts "TMRO_MSS_IMPLEMENT_PASS"','exit']
    script=work/'implement.tcl';script.write_text(GATE+'\n'.join(commands)+'\n')
    env=environment()
    if a.legacy_runtime:
        r=a.legacy_runtime.resolve()
        env['LD_LIBRARY_PATH']=':'.join([str(r/'usr/lib/i386-linux-gnu'),str(r/'lib/i386-linux-gnu'),str(tool_home()/'Designer/lib'),env.get('LD_LIBRARY_PATH','')])
    log=work/'implementation.log'
    with log.open('w') as f:rc=subprocess.run([str(tool_home()/'Designer/bin/libero'),'SCRIPT:'+str(script)],cwd=work,env=env,stdout=f,stderr=subprocess.STDOUT).returncode
    text=log.read_text(errors='replace');state=re.search(r'TMRO_MSS_TIMING_STATE=(.+)',text)
    ok=rc==0 and 'TMRO_MSS_IMPLEMENT_PASS' in text
    (work/'implementation-result.json').write_text(json.dumps(dict(passed=ok,exit_code=rc,route_passed='TMRO_MSS_ROUTE_PASS' in text,
        timing_state=state[1] if state else None,board_programmed=False,
        input_sha256=hashes([sdc,derived,script,Path(__file__)])),indent=2)+'\n')
    print('PASS' if ok else 'FAIL',log);return int(not ok)


if __name__=='__main__':raise SystemExit(main())
