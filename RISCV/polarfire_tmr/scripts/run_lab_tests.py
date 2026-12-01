#!/usr/bin/env python3
"""Questa tests for the MSS APB laboratory and the instrumented TMR SoC."""
import argparse,json,subprocess
from pathlib import Path
from common import *

def main():
 p=argparse.ArgumentParser();p.add_argument('--work',type=Path,required=True);p.add_argument('--top',default='tb_lab');p.add_argument('--image',type=Path);p.add_argument('--double',action='store_true');p.add_argument('--board-clocks',action='store_true',help='DUT clock = pclk/4');p.add_argument('--component',action='store_true',help='simulate tmro_mss_lab_component with its own dividers and a 50 MHz FIC3 clock');p.add_argument('--plusarg',action='append',default=[]);a=p.parse_args()
 if any(not arg.startswith('+') or '\n' in arg for arg in a.plusarg):p.error('Expected +NAME[=VALUE] plusargs')
 w=a.work.resolve()
 if a.component and a.board_clocks:p.error('--component generates its own clocks')
 if a.component and a.top not in ('tb_lab_soc','tb_lab_pi','tb_ipc_soc','tb_tcm_lab','tb_tcm_ecc_lab'):p.error('--component needs a testbench that instantiates the lab top')
 if w.exists():p.error('Use fresh --work')
 w.mkdir(parents=True);
 if a.top in ('tb_lab_soc','tb_lab_pi','tb_soc_open','tb_ipc_soc'):
  import shutil
  shutil.copy2(a.image or PORT/'tb/lab_smoke.hex',w/'program.hex')
 b=tool_home()/'QuestaSim_Pro/bin';env=environment();incs,src=inventory()
 testbench=PORT/'tb'/(a.top+'.sv')
 if not testbench.exists():testbench=SOURCE/'tb'/(a.top+'.sv')
 if not testbench.is_file():p.error('Missing testbench: '+str(testbench))
 files=src+[PORT/l for l in (PORT/'filelist/lab.f').read_text().splitlines()]+[testbench]
 inputs=files+[SOURCE/l.strip() for l in (SOURCE/'filelist/rtl_headers.f').read_text().splitlines() if l.strip() and not l.lstrip().startswith('#')]+([PORT/'tb/tmro_component_clocks.vh'] if a.component else [])+([w/'program.hex'] if (w/'program.hex').exists() else [])
 before=hashes(inputs)
 def call(cmd,log):
  with log.open('w') as f:return subprocess.run(list(map(str,cmd)),cwd=w,env=env,stdout=f,stderr=subprocess.STDOUT,timeout=900).returncode
 rc=call([b/'vlib',w/'work'],w/'vlib.log')
 if not rc:rc=call([b/'vlog','-sv','-svinputport=net','-timescale','1ns/10ps','-work',w/'work','+define+FPGA_SOURCE','+define+TMRO_BOARD_FI','+define+DISABLE_SV_ASSERTION',*(['+define+TMRO_BOARD_CLOCKS'] if a.board_clocks else []),*(['+define+TMRO_COMPONENT','+incdir+'+str(PORT/'tb')] if a.component else []),*['+incdir+'+str(i) for i in incs],*files],w/'compile.log')
 if not rc:rc=call([b/'vsim','-c','-onfinish','exit','-lib',w/'work',a.top,*(['+DOUBLE'] if a.double else []),*a.plusarg,'-do','onerror {quit -code 2 -f}; run -all; quit -f'],w/'simulation.log')
 text=(w/'simulation.log').read_text() if (w/'simulation.log').exists() else ''
 ok=rc==0 and 'TEST_PASS' in text and 'TEST_FAIL' not in text
 changed=[str(f) for f in inputs if hashes([f])[str(f)]!=before[str(f)]]
 ok=ok and not changed
 (w/'results.json').write_text(json.dumps(dict(passed=ok,exit_code=rc,source_sha256=before,inputs_changed=changed,top=a.top,plusargs=a.plusarg,board_clocks=a.board_clocks,component=a.component),indent=2)+'\n');print('PASS' if ok else 'FAIL',w)
 return int(not ok)
if __name__=='__main__':raise SystemExit(main())
