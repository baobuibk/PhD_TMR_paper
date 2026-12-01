#!/usr/bin/env python3
"""Create/synthesize the complete TMR SoC or individual CPU/supervisor in Libero.

Sources are staged to add Synplify preservation attributes to the pre-existing
Xilinx DONT_TOUCH sites; no generated source replaces the canonical RTL.
Physical implementation requires a reviewed board PDC, never guessed pinout.
"""
import argparse
import json
from pathlib import Path
import re
import subprocess
from common import PORT, SOURCE, environment, hashes, inventory, tcl, tool_home, qualify_includes


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--work',type=Path,required=True)
    p.add_argument('--top',choices=['soc','cpu','supervisor','lab','ipc'],default='soc')
    p.add_argument('--stage',choices=['create','synthesis','route','bitstream'],default='synthesis')
    p.add_argument('--pdc',type=Path,help='Reviewed board I/O PDC; required for route/bitstream')
    p.add_argument('--profile',choices=['tmro','e203'],default='tmro')
    p.add_argument('--core',choices=['tmr','single'],default='tmr')
    a=p.parse_args();work=a.work.resolve()
    if a.top=='lab' and (a.profile!='tmro' or a.core!='tmr'):p.error('Laboratory hooks require tmro/TMR')
    if work.exists():p.error('Use a fresh --work directory')
    if a.stage in {'route','bitstream'} and (a.top!='soc' or not a.pdc or not a.pdc.is_file()):
        p.error('Physical stages require --top soc and --pdc <reviewed board PDC>')
    work.mkdir(parents=True);stage=work/'sources';stage.mkdir()
    source_files=[f for f in (SOURCE/'rtl').rglob('*') if f.is_file()]
    transformations={}
    for f in source_files:
        out=stage/f.relative_to(SOURCE);out.parent.mkdir(parents=True,exist_ok=True)
        original=f.read_text();text=original
        if a.top=='lab':text='`define TMRO_BOARD_FI\n'+text
        if f.name=='tmro_core_pkg.sv':
            text='`ifndef POLARFIRE_TMRO_PKG_DEFINED\n`define POLARFIRE_TMRO_PKG_DEFINED\n'+text+'\n`endif\n'
        elif 'tmro_core_pkg::' in text:
            text='`include "tmro_core_pkg.sv"\n'+text
        # Synplify-specific preservation is applied only at existing preservation sites.
        def keep(m):
            attrs=m[1]
            if 'DONT_TOUCH' not in attrs:return m[0]
            return '(* '+attrs+', syn_preserve = 1, syn_noprune = 1, syn_keep = 1 *)'
        updated=re.sub(r'\(\*\s*(.*?)\s*\*\)',keep,text,flags=re.S)
        if updated!=original:transformations[str(f.relative_to(SOURCE))]='Guard/include tmro package where referenced; add syn_preserve/syn_noprune/syn_keep at existing DONT_TOUCH sites as applicable'
        out.write_text(updated)
    incs,rtl=inventory()
    files=[stage/f.relative_to(SOURCE) for f in rtl]
    wrapper=PORT/'rtl/polarfire_tmr_top.sv'
    port_files=[PORT/line.strip() for line in (PORT/'filelist/rtl.f').read_text().splitlines() if line.strip() and not line.lstrip().startswith('#')]
    if a.top=='soc': files.extend(port_files)
    if a.top=='lab':
        for l in (PORT/'filelist/lab.f').read_text().splitlines():
            if not l or l.startswith('#'):continue
            f=PORT/l;out=stage/'platform'/f.name;out.parent.mkdir(exist_ok=True)
            out.write_text('`define TMRO_BOARD_FI\n'+f.read_text());files.append(out)
    if a.top=='lab':qualify_includes(stage)
    if a.top=='ipc':files=[PORT/'rtl/tmro_apb_cdc.sv',PORT/'rtl/tmro_ipc.sv']
    if a.top=='supervisor':files=[stage/'rtl/redundancy_cell/safety_supervisor.sv']
    top={'soc':'polarfire_tmr_top','cpu':'e203_cpu_top','supervisor':'safety_supervisor','lab':'tmro_mss_lab_top','ipc':'tmro_ipc'}[a.top]
    defs=['FPGA_SOURCE','POLARFIRE']
    if a.top=='lab':defs+=['TMRO_BOARD_FI']
    if a.profile=='e203':defs+=['TMRO_LEGACY_E203']
    if a.core=='single':defs+=['TRIPLE_CASE']
    # FPGA_BOARD is intentionally absent: that path contains legacy Xilinx IOBUFs.
    options=['set_option -hdl_define -set '+tcl(' '.join(defs)),
             'set_option -include_path '+tcl(';'.join(str(stage/i.relative_to(SOURCE)) for i in incs)),
             'set_option -preserve_registers 1','set_option -resource_sharing 0']
    # CPU buses and lab APB signals are internal interfaces, not package pads.
    commands=[f'new_project -location {tcl(work/"project")} -name polarfire_tmr -hdl VERILOG -family PolarFireSoC -die MPFS095T -package FCSG325 -speed -1 -die_voltage 1.0 -part_range EXT']
    if a.top in {'lab','cpu','ipc'}:commands[0]+=' -block_mode 1'
    commands+=['create_links -hdl_source '+tcl(f) for f in files]
    commands+=['build_design_hierarchy','set_root -module '+tcl(top+'::work'),
               'configure_tool -name SYNTHESIZE']
    # Escape multiline Tcl separately; tcl() intentionally rejects newlines in paths.
    commands[-1]='configure_tool -name SYNTHESIZE -params {SYNPLIFY_OPTIONS:'+'\n'.join(options)+'}'
    if a.top=='soc':
        sdc=PORT/'constraints/fabric_50mhz.sdc'
        commands+=['create_links -sdc '+tcl(sdc)]
        for tool in ['SYNTHESIZE','PLACEROUTE','VERIFYTIMING']:
            commands+=['organize_tool_files -tool '+tool+' -file '+tcl(sdc)+' -module '+tcl(top+'::work')+' -input_type constraint']
    if a.pdc:
        commands+=['create_links -io_pdc '+tcl(a.pdc.resolve()),'organize_tool_files -tool PLACEROUTE -file '+tcl(a.pdc.resolve())+' -module '+tcl(top+'::work')+' -input_type constraint']
    if a.stage!='create':commands+=['run_tool -name SYNTHESIZE']
    if a.stage in {'route','bitstream'}:commands+=['run_tool -name PLACEROUTE','run_tool -name VERIFYTIMING']
    if a.stage=='bitstream':commands+=['run_tool -name GENERATEPROGRAMMINGDATA']
    commands+=['save_project','puts "POLARFIRE_BUILD_PASS"','close_project','exit']
    script=work/'build.tcl';script.write_text('\n'.join(commands)+'\n')
    if a.top=='ipc':port_files += [PORT/'rtl/tmro_apb_cdc.sv',PORT/'rtl/tmro_ipc.sv']
    if a.top=='lab':port_files += [PORT/l for l in (PORT/'filelist/lab.f').read_text().splitlines() if l and not l.startswith('#')]
    manifest=dict(top=top,profile=a.profile,core=a.core,device='MPFS095T-1FCSG325E',stage=a.stage,
                  source_sha256=hashes(source_files+port_files+[PORT/'filelist/rtl.f',PORT/'constraints/fabric_50mhz.sdc',Path(__file__),PORT/'scripts/common.py']),transformations=transformations)
    (work/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
    log=work/'libero.log'
    with log.open('w') as f: rc=subprocess.run([tool_home()/'Designer/bin/libero','SCRIPT:'+str(script)],cwd=work,env=environment(),stdout=f,stderr=subprocess.STDOUT).returncode
    content=log.read_text(errors='replace')
    ok=rc==0 and 'POLARFIRE_BUILD_PASS' in content and not re.search(r'^Error:',content,re.M)
    netlist_check=None
    if ok and a.stage!='create' and a.top!='ipc' and (a.core=='tmr' or a.top=='supervisor'):
        from check_netlist import inspect
        netlist_check=inspect(work/'project/synthesis'/(top+'.vm'),'soc' if a.top=='lab' else a.top,top)
        (work/'netlist-check.json').write_text(json.dumps(netlist_check,indent=2)+'\n')
        ok=ok and netlist_check['passed']
    result=dict(passed=ok,exit_code=rc,log=str(log),manifest=manifest,netlist_check=netlist_check)
    (work/'result.json').write_text(json.dumps(result,indent=2)+'\n')
    print('PASS' if ok else 'FAIL',log,flush=True)
    return int(not ok)

if __name__=='__main__':raise SystemExit(main())
