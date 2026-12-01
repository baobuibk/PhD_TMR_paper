#!/usr/bin/env python3
"""Prepare, simulate and implement the Bank-0 MPFS-DISCO-KIT bring-up profile.

Canonical RTL is immutable. Firmware ROM replacement and synthesis preservation
are staged. No programmer is called. Separate work directories retain evidence.
"""
import argparse,json,re,subprocess,sys
from pathlib import Path
from common import PORT,SOURCE,environment,tool_home,inventory,hashes,tcl,qualify_includes


def prepare(w,prefix,single=False,firmware='boot.S'):
    if w.exists():raise ValueError('Use a fresh --work for prepare')
    w.mkdir(parents=True);fw=w/'firmware';fw.mkdir();stage=w/'sources'
    src=PORT/'sw/discovery'/firmware;link=PORT/'sw/discovery/boot.ld';elf=fw/'boot.elf'
    subprocess.run([prefix+'gcc','-march=rv32imc_zicsr_zifencei','-mabi=ilp32','-nostdlib','-nostartfiles','-mno-relax','-Wl,--build-id=none','-T',str(link),str(src),'-o',str(elf)],check=True)
    subprocess.run([prefix+'objcopy','-O','binary',str(elf),str(fw/'boot.bin')],check=True)
    with (fw/'boot.dump').open('w') as f:subprocess.run([prefix+'objdump','-d',str(elf)],stdout=f,check=True)
    binary=(fw/'boot.bin').read_bytes()
    if not binary or len(binary)>4096:raise ValueError('ROM must be 1..4096 bytes')
    binary+=b'\0'*((-len(binary))%4)
    rtl=[p for p in (SOURCE/'rtl').rglob('*') if p.is_file()]
    for path in rtl:
        out=stage/path.relative_to(SOURCE);out.parent.mkdir(parents=True,exist_ok=True)
        text=path.read_text();text='`define FPGA_SOURCE\n`define POLARFIRE\n'+text
        if path.name=='tmro_core_pkg.sv':text='`ifndef POLARFIRE_TMRO_PKG_DEFINED\n`define POLARFIRE_TMRO_PKG_DEFINED\n'+text+'\n`endif\n'
        elif 'tmro_core_pkg::' in text:text='`include "tmro_core_pkg.sv"\n'+text
        def keep(m):
            return '(* '+m[1]+', syn_preserve=1, syn_noprune=1, syn_keep=1 *)' if 'DONT_TOUCH' in m[1] else m[0]
        text=re.sub(r'\(\*\s*(.*?)\s*\*\)',keep,text,flags=re.S)
        if path.name=='sirv_mrom.v':
            header=text[:text.index('module sirv_mrom')]
            text=header+'// Discovery profile: immutable boot firmware, executing at 0x1000.\nmodule sirv_mrom #(parameter AW=12,DW=32,DP=1024)(input [AW-1:2] rom_addr,output reg [DW-1:0] rom_dout);\nalways @* begin\n case(rom_addr)\n'
            for i in range(0,len(binary),4):text+=f"  10'd{i//4}:rom_dout=32'h{int.from_bytes(binary[i:i+4],'little'):08x};\n"
            text+="  default:rom_dout=32'h00000013;\n endcase\nend\nendmodule\n"
        if single:text='`define TRIPLE_CASE\n'+text
        out.write_text(text)
    qualify_includes(stage)
    incs,files=inventory();files=[stage/f.relative_to(SOURCE) for f in files]
    top=PORT/'rtl/discovery_tmr_top.sv';files.append(top)
    pdc=PORT/'boards/discovery/bank0.pdc';sdc=PORT/'boards/discovery/board.sdc';impl_sdc=PORT/'boards/discovery/board_impl.sdc'
    commands=[f'new_project -location {tcl(w/"project")} -name discovery_tmr -hdl VERILOG -family PolarFireSoC -die MPFS095T -package FCSG325 -speed -1 -die_voltage 1.0 -part_range EXT']
    commands+=['create_links -hdl_source '+tcl(f) for f in files]
    commands+=['build_design_hierarchy','set_root -module {discovery_tmr_top::work}']
    options=['set_option -hdl_define -set {FPGA_SOURCE POLARFIRE'+(' TRIPLE_CASE' if single else '')+'}',
        'set_option -include_path '+tcl(';'.join(str(stage/i.relative_to(SOURCE)) for i in incs)),
        'set_option -preserve_registers 1','set_option -resource_sharing 0']
    commands+=['configure_tool -name SYNTHESIZE -params {SYNPLIFY_OPTIONS:'+'\n'.join(options)+'}']
    commands+=['create_links -sdc '+tcl(sdc),'create_links -io_pdc '+tcl(pdc)]
    commands+=['organize_tool_files -tool SYNTHESIZE -file '+tcl(sdc)+' -module {discovery_tmr_top::work} -input_type constraint',
        'save_project','run_tool -name SYNTHESIZE','save_project','puts "DISCOVERY_SYNTHESIS_PASS"',
        'create_links -sdc '+tcl(impl_sdc),
        'organize_tool_files -tool PLACEROUTE -file '+tcl(impl_sdc)+' -file '+tcl(pdc)+' -module {discovery_tmr_top::work} -input_type constraint',
        'organize_tool_files -tool VERIFYTIMING -file '+tcl(impl_sdc)+' -module {discovery_tmr_top::work} -input_type constraint',
        'save_project','run_tool -name PLACEROUTE','save_project','puts "DISCOVERY_ROUTE_PASS"',
        'run_tool -name VERIFYTIMING','puts "DISCOVERY_TIMING_STATE=[get_tool_state -name VERIFYTIMING]"',
        'save_project','close_project','puts "DISCOVERY_IMPLEMENT_PASS"','exit']
    (w/'implement.tcl').write_text('\n'.join(commands)+'\n')
    inputs=rtl+[top,pdc,sdc,impl_sdc,src,link,Path(__file__),PORT/'scripts/common.py',PORT/'tb/tb_discovery_boot.sv',PORT/'filelist/discovery.f']
    manifest=dict(profile='MPFS-DISCO-KIT Bank0 UART/LED, official Rev2 schematic',device='MPFS095T-1FCSG325E',
        source_sha256=hashes(inputs),staged_sha256=hashes([f for f in stage.rglob('*') if f.is_file()]),
        firmware_sha256=hashes([fw/'boot.bin',elf]),files=list(map(str,files)),include_dirs=[str(stage/i.relative_to(SOURCE)) for i in incs],
        core_clock_hz=12500000,lf_clock_hz=50000000/1526,uart_baud=12500000/109,rom_entry='0x1000',rom_bytes=len(binary),
        compiler=subprocess.check_output([prefix+'gcc','--version'],text=True).splitlines()[0],
        transformations=['Define FPGA_SOURCE/POLARFIRE, qualify includes, guard package',
            'Add Synplify preservation only at existing DONT_TOUCH sites','Replace staged sirv_mrom with compiled bring-up ROM'],
        board_programmed=False,single_core=single,firmware=firmware)
    (w/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
    print('Prepared',w)


def run(w,mode):
    m=json.loads((w/'manifest.json').read_text())
    for key in ['source_sha256','staged_sha256','firmware_sha256']:
        for file,digest in m[key].items():
            if not Path(file).is_file() or hashes([Path(file)])[file]!=digest:raise ValueError('Input changed: '+file)
    env=environment()
    def call(cmd,log):
        with log.open('w') as f:return subprocess.run(list(map(str,cmd)),cwd=w,env=env,stdout=f,stderr=subprocess.STDOUT).returncode
    if mode=='simulate':
        if (w/'sim').exists():raise ValueError('Simulation already attempted; preserve old evidence')
        (w/'sim').mkdir();b=tool_home()/'QuestaSim_Pro/bin'
        rc=call([b/'vlib',w/'sim/work'],w/'sim/vlib.log')
        vendor=tool_home()/'Designer/lib/vlog/polarfire.v'
        if not rc:rc=call([b/'vlog','-sv','-svinputport=net','-timescale','1ns/1ps','-work',w/'sim/work','+define+FPGA_SOURCE','+define+POLARFIRE','+define+DISABLE_SV_ASSERTION',*(['+define+TRIPLE_CASE'] if m.get('single_core') else []),*['+incdir+'+i for i in m['include_dirs']],*m['files'],vendor,PORT/'tb/tb_discovery_boot.sv'],w/'sim/compile.log')
        if not rc:rc=call([b/'vsim','-c','-onfinish','exit','-lib',w/'sim/work','tb_discovery_boot','-do','onerror {quit -code 2 -f}; run -all; quit -f'],w/'sim/simulation.log')
        text=(w/'sim/simulation.log').read_text(errors='replace') if (w/'sim/simulation.log').exists() else ''
        ok=rc==0 and 'TEST_PASS' in text and 'TEST_FAIL' not in text
        (w/'simulation-result.json').write_text(json.dumps(dict(passed=ok,exit_code=rc,vendor_model_sha256=hashes([vendor]),manifest=m),indent=2)+'\n')
    else:
        if not json.loads((w/'simulation-result.json').read_text())['passed']:raise ValueError('Board boot simulation must pass first')
        if (w/'project').exists():raise ValueError('Implementation already attempted; preserve old evidence')
        rc=call([tool_home()/'Designer/bin/libero','SCRIPT:'+str(w/'implement.tcl')],w/'implementation.log')
        text=(w/'implementation.log').read_text(errors='replace');ok=rc==0 and 'DISCOVERY_IMPLEMENT_PASS' in text
        mapped=None
        if 'DISCOVERY_SYNTHESIS_PASS' in text and not m.get('single_core'):
            from check_netlist import inspect
            mapped=inspect(w/'project/synthesis/discovery_tmr_top.vm','soc','discovery_tmr_top');ok=ok and mapped['passed']
        state=re.search(r'DISCOVERY_TIMING_STATE=(.+)',text)
        (w/'implementation-result.json').write_text(json.dumps(dict(passed=ok,exit_code=rc,netlist=mapped,
            synthesis_passed='DISCOVERY_SYNTHESIS_PASS' in text,route_passed='DISCOVERY_ROUTE_PASS' in text,
            timing_state=state[1] if state else None,board_programmed=False,manifest=m),indent=2)+'\n')
        timed=bool(state) and state[1].strip().lower()=='tool successfully run'
        # Only the TMR bring-up image is ever exported as a programming file.
        if m.get('single_core') or m.get('firmware')!='boot.S':
            ok=ok and timed
        elif ok and timed:
            rc=subprocess.call([sys.executable,PORT/'scripts/export_discovery_job.py','--project',w/'project/discovery_tmr.prjx','--work',w/'export'],env=env);ok=ok and rc==0
        else:ok=False
    print('PASS' if ok else 'FAIL',mode,w)
    return int(not ok)


def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--work',type=Path,required=True)
    p.add_argument('--stage',choices=['prepare','simulate','implement'],default='prepare')
    p.add_argument('--prefix',default='riscv64-unknown-elf-');p.add_argument('--single',action='store_true',help='single-core, unreplicated reference build (no job export)')
    p.add_argument('--firmware',default='boot.S',choices=['boot.S','boot_power.S'])
    a=p.parse_args();w=a.work.resolve()
    if a.stage=='prepare':prepare(w,a.prefix,a.single,a.firmware);return 0
    return run(w,a.stage)
if __name__=='__main__':raise SystemExit(main())
