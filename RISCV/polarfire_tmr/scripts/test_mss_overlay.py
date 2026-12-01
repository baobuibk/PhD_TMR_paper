#!/usr/bin/env python3
"""Exercise real Libero SmartDesign overlay APIs using explicit vendor-interface stubs.
This is not a test of MSS/DDR/Ethernet vendor IP or board boot.
"""
import argparse,json,subprocess,sys
from pathlib import Path
from common import PORT,tool_home,environment,tcl,hashes

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--work',required=True,type=Path);a=p.parse_args();w=a.work.resolve()
 subprocess.run([sys.executable,PORT/'scripts/build_libero.py','--top','lab','--stage','create','--work',w],check=True)
 (w/'tmro_sources').symlink_to('sources',target_is_directory=True)
 stub=w/'vendor_interfaces_stub.v'
 stub.write_text('''module mss_stub(input FIC_3_PCLK,output [31:0] paddr,pwdata,output psel,penable,pwrite,input[31:0]prdata,input pready,pslverr);
 assign paddr=0;assign pwdata=0;assign psel=0;assign penable=0;assign pwrite=0;endmodule
module peripheral_stub(input[31:0]paddr,pwdata,input psel,penable,pwrite,output[31:0]prdata,output pready,pslverr);
 assign prdata=0;assign pready=1;assign pslverr=0;endmodule
module clocks_stub(input REF_CLK_50MHz,output FIC_3_CLK,RESETN_FIC_3_CLK);
 assign FIC_3_CLK=REF_CLK_50MHz;assign RESETN_FIC_3_CLK=1;endmodule
''')
 commands=['open_project -file '+tcl(w/'project/polarfire_tmr.prjx'),'create_links -hdl_source '+tcl(stub),'build_design_hierarchy']
 for module in ['mss_stub','peripheral_stub','clocks_stub']:
  commands+=['create_hdl_core -file '+tcl(stub)+' -module '+module+' -library work -package {}']
 mapping=' '.join(f'{logical}:{signal}' for logical,signal in [('PADDR','paddr'),('PSELx','psel'),('PENABLE','penable'),('PWRITE','pwrite'),('PWDATA','pwdata'),('PRDATA','prdata'),('PREADY','pready'),('PSLVERR','pslverr')])
 for module,role,bus in [('mss_stub','master','FIC_3_APB_INITIATOR'),('peripheral_stub','mirroredMaster','APB_MMASTER')]:
  commands+=['hdl_core_add_bif -hdl_core_name '+module+' -bif_definition {APB:AMBA:AMBA2:'+role+'} -bif_name '+bus+' -signal_map {'+mapping+'}']
 commands+=['create_smartdesign -sd_name MPFS_DISCOVERY_KIT','sd_create_scalar_port -sd_name MPFS_DISCOVERY_KIT -port_name REF_CLK_50MHz -port_direction IN']
 for module,instance in [('mss_stub','MSS_WRAPPER_0'),('peripheral_stub','FIC_3_PERIPHERALS_0'),('clocks_stub','CLOCKS_AND_RESETS_0')]:
  commands+=['sd_instantiate_hdl_core -sd_name MPFS_DISCOVERY_KIT -hdl_core_name '+module+' -instance_name '+instance]
 for pins in ['REF_CLK_50MHz CLOCKS_AND_RESETS_0:REF_CLK_50MHz','CLOCKS_AND_RESETS_0:FIC_3_CLK MSS_WRAPPER_0:FIC_3_PCLK','MSS_WRAPPER_0:FIC_3_APB_INITIATOR FIC_3_PERIPHERALS_0:APB_MMASTER']:
  commands+=['sd_connect_pins -sd_name MPFS_DISCOVERY_KIT -pin_names {'+pins+'}']
 commands+=['save_smartdesign -sd_name MPFS_DISCOVERY_KIT','source '+tcl(PORT/'scripts/integrate_mss.tcl'),'save_project','puts "TMRO_STUB_OVERLAY_PASS"','close_project','exit']
 script=w/'test-overlay.tcl';script.write_text('\n'.join(commands)+'\n')
 with (w/'overlay.log').open('w') as f:
  result=subprocess.run([tool_home()/'Designer/bin/libero','SCRIPT:'+str(script)],cwd=w,env=environment(),stdout=f,stderr=subprocess.STDOUT,timeout=300)
 log=(w/'overlay.log').read_text(errors='replace');ok=result.returncode==0 and 'TMRO_STUB_OVERLAY_PASS' in log
 (w/'overlay-result.json').write_text(json.dumps(dict(passed=ok,exit_code=result.returncode,vendor_interfaces_stubbed=True,claim='Real SmartDesign Tcl API/HDL elaboration only; no vendor MSS integration, Linux boot or board result',inputs_sha256=hashes([script,stub,PORT/'scripts/integrate_mss.tcl'])),indent=2)+'\n')
 print('PASS' if ok else 'FAIL',w/'overlay.log');return int(not ok)
if __name__=='__main__':raise SystemExit(main())
