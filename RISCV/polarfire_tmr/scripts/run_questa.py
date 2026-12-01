#!/usr/bin/env python3
"""Run the shared CPU/TMR cases on Questa Microchip Edition, without Vivado.

Every selected case must finish with TEST_PASS, no TEST_FAIL, a successful tool
exit and, where present, the upstream host signature comparison. Fresh output
folders prevent accidental reuse of results. RTL is compiled once per TB mode.
"""
import argparse
import fnmatch
import json
from pathlib import Path
import shlex
import os
import signal
import subprocess
import sys
import time
from common import PORT, SOURCE, environment, hashes, inventory, tcl, tool_home


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--groups', nargs='+', default=['all'])
    p.add_argument('--only', default='*', help='Comma-separated tag globs')
    p.add_argument('--cases', type=Path, default=SOURCE/'sim/cases.txt')
    p.add_argument('--images', type=Path, default=SOURCE/'build/tmro-v1/images')
    p.add_argument('--work', type=Path, required=True)
    p.add_argument('--profile', choices=['tmro','e203'], default='tmro')
    p.add_argument('--core', choices=['tmr','single'], default='tmr')
    p.add_argument('--seed', type=int, default=1)
    p.add_argument('--fpga-model', action='store_true', help='Exercise FPGA_SOURCE RAM/clock branches')
    p.add_argument('--dump', choices=['none','probes','all'], default='none')
    p.add_argument('--timeout', type=int, default=900, help='Wall seconds per tool/case')
    p.add_argument('--check', action='store_true', help='Validate inputs without invoking simulator')
    a = p.parse_args()
    rows, excluded = [], []
    for line in a.cases.read_text().splitlines():
        if not line.strip() or line.lstrip().startswith('#'): continue
        fields=line.split('|')
        if len(fields)!=4: p.error('Invalid case: '+line)
        g,tag,image,extra=fields
        if 'all' not in a.groups and g not in a.groups: continue
        if not any(fnmatch.fnmatchcase(tag,pat) for pat in a.only.split(',')): continue
        if (a.profile=='tmro' and image.startswith('rv32ua-p-')) or (a.profile=='e203' and image=='cpu-tmro-profile'):
            excluded.append(fields); continue
        if a.core=='single' and (g not in {'isa','cpu','arch','bench'} or '+FI_TARGET=' in extra):
            excluded.append(fields); continue
        rows.append(fields)
    if not rows: p.error('No selected cases')
    images=a.images.resolve(); inputs=[a.cases.resolve()]
    for g,tag,img,extra in rows:
        suffixes=['riscv.verilog']
        if g in {'isa','cpu','arch'}: suffixes+=['tohost']
        if g=='arch': suffixes+=['signature','reference']
        for suffix in suffixes:
            f=images/(img+'.'+suffix)
            if not f.is_file(): p.error('Missing '+str(f))
            inputs.append(f)
        if g in {'spi','followup_spi'}:
            if not (images/'spi-loader.verilog').is_file(): p.error('Missing SPI loader')
            inputs.append(images/'spi-loader.verilog')
    incs,rtl=inventory(); tincs,tb=inventory('tb.f')
    src=rtl+tb+list((SOURCE/'rtl').rglob('*.vh'))+list((SOURCE/'rtl').rglob('*.v'))+list((SOURCE/'tb').glob('*.svh'))
    manifest=dict(profile=a.profile,core=a.core,fpga_model=a.fpga_model,cases=rows,excluded=excluded,
                  runner_sha256=hashes(list((PORT/"scripts").glob("*.py"))),
                  source_sha256=hashes(src+inputs),simulator=str(tool_home()/'QuestaSim_Pro/bin/vsim'))
    if a.check:
        print(json.dumps(dict(selected=len(rows),excluded=len(excluded),images=str(images)))); return 0
    work=a.work.resolve()
    if work.exists(): p.error('Use a fresh --work directory')
    work.mkdir(parents=True)
    (work/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
    env=environment(); bins=tool_home()/'QuestaSim_Pro/bin'
    def call(cmd,log,cwd=work):
        start=time.monotonic()
        with log.open('w') as f:
            proc=subprocess.Popen(list(map(str,cmd)),cwd=cwd,env=env,stdout=f,stderr=subprocess.STDOUT,start_new_session=True)
            try: rc=proc.wait(timeout=a.timeout)
            except subprocess.TimeoutExpired:
                os.killpg(proc.pid,signal.SIGTERM); proc.wait(); f.write('\nTEST_FAIL HOST_TIMEOUT\n'); rc=124
        return rc,round(time.monotonic()-start,3)
    compiled={}; results=[]
    for g,tag,img,extra in rows:
        mode=g if g in {'spi','safety','followup','followup_spi'} else 'base'
        if mode not in compiled:
            d=work/('compile-'+mode); d.mkdir()
            rc,_=call([bins/'vlib',d/'work'],d/'vlib.log',d)
            defs=['DISABLE_SV_ASSERTION']
            if a.fpga_model: defs+=['FPGA_SOURCE','POLARFIRE']
            if mode in {'spi','followup_spi'}: defs+=['SPI_LOAD']
            if mode in {'followup','followup_spi'}: defs+=['TB_FOLLOWUP','TB_NO_FAULT_INJECT']
            elif mode=='safety': defs+=['TB_SAFETY','TB_NO_FAULT_INJECT']
            elif a.core=='tmr': defs+=['TB_FAULT_INJECT']
            if a.core=='single': defs+=['TRIPLE_CASE','TB_NO_FAULT_INJECT']
            if a.profile=='e203': defs+=['TMRO_LEGACY_E203']
            # FPGA_SOURCE is deliberately absent for portable RTL behavioral tests.
            cmd=[bins/'vlog','-sv','-svinputport=net','-work',d/'work','-timescale','1ns/10ps']
            cmd+=['+define+'+x for x in defs]+['+incdir+'+str(x) for x in incs+tincs]+rtl+tb
            if not rc: rc,_=call(cmd,d/'compile.log',d)
            if rc: raise RuntimeError('Questa compilation failed: '+str(d))
            compiled[mode]=d
        d=compiled[mode]; out=work/tag; out.mkdir()
        plus=[f'+TESTCASE={images/img}',f'+SEED={a.seed}','+DUMPWAVE=0']
        if (images/(img+'.tohost')).exists(): plus+=['+TOHOST_PC='+(images/(img+'.tohost')).read_text().strip()]
        sig=images/(img+'.signature')
        if sig.exists():
            first,last=sig.read_text().split();plus += [f'+SIG_BEGIN={first}',f'+SIG_END={last}',f'+SIG_FILE={out/"signature.sig"}']
        if g in {'spi','followup_spi'}: plus+=['+SPI_LOADER='+str(images/'spi-loader.verilog')]
        if g=='safety': plus+=['+SAFETY_CSV='+str(out/'trace.csv')]
        if g in {'followup','followup_spi'}:
            plus += [f'+FOLLOWUP_CSV={out/"trace.csv"}',f'+FOLLOWUP_GPIO={out/"gpio.csv"}',f'+FOLLOWUP_SIGNATURE={out/"control.sig"}']
        plus+=shlex.split(extra)
        script='onerror {quit -code 2 -f}\n'
        if a.dump!='none':
            target='sim:/tb_top/*' if a.dump=='all' else 'sim:/tb_top/pw_*'
            script+='log '+('-r ' if a.dump=='all' else '')+target+'\n'
            script+='vcd file '+tcl(out/'wave.vcd')+'\nvcd add '+('-r ' if a.dump=='all' else '')+target+'\n'
        script+='run -all\nquit -code 0 -f\n';(out/'run.do').write_text(script)
        cmd=[bins/'vsim','-c','-suppress','7061','-onfinish','exit','-wlf',out/'wave.wlf','-lib',d/'work','tb_top','-sv_seed',str(a.seed),*plus,'-do',out/'run.do']
        if a.dump!='none': cmd.insert(2,'-voptargs=+acc')
        log=out/'simulation.log';rc,elapsed=call(cmd,log,out)
        sig_ok=None
        if sig.exists():
            check=subprocess.run([sys.executable,SOURCE/'scripts/sim/check_signature.py',out/'signature.sig',images/(img+'.reference'),sig,'--copies','1' if a.core=='single' else '3'],capture_output=True,text=True)
            with log.open('a') as f:f.write(check.stdout+check.stderr)
            sig_ok=check.returncode==0
        content=log.read_text(errors='replace')
        # Questa prefixes HDL transcript lines with '# '; keep the raw transcript
        # separately and normalize the evidence consumed by the shared checkers.
        (out/'raw-transcript.log').write_text(content)
        content='\n'.join(line[2:] if line.startswith('# ') else line for line in content.splitlines())+'\n'
        control=None
        if g in {'followup','followup_spi'}:
            from check_control import check
            try:
                control=check(out,content)
                content+='[CONTROL-ORACLE] PASS '+json.dumps(control)+'\n'
            except (ValueError,KeyError,OSError) as error:
                control={'error':str(error)};content+='TEST_FAIL [CONTROL-ORACLE] '+str(error)+'\n'
        log.write_text(content)
        state_record=None
        if tag.startswith('state-'):
            sys.path.insert(0,str(SOURCE/'scripts/sim'))
            from run_state_faults import parse_trial
            compat=out/'classification';logs=compat/'shard-0/logs';logs.mkdir(parents=True)
            (logs/(tag+'_questa.log')).symlink_to(log)
            state_record=parse_trial([g,tag,img,extra],compat)
            (out/'state-classification.json').write_text(json.dumps(state_record,indent=2)+'\n')
        ok=rc==0 and 'TEST_PASS' in content and 'TEST_FAIL' not in content and sig_ok is not False
        if state_record is not None:
            ok=ok and state_record['classification'] in {'clean','detected_recovered','masked_or_overwritten'}
        results.append(dict(group=g,tag=tag,image=img,result='PASS' if ok else 'FAIL',exit_code=rc,seconds=elapsed,signature=sig_ok,control_oracle=control,state_classification=state_record,log=str(log)))
        (work/'results.json').write_text(json.dumps(dict(profile=a.profile,core=a.core,total=len(rows),completed=len(results),passed=sum(r['result']=='PASS' for r in results),tests=results),indent=2)+'\n')
        print(tag,results[-1]['result'],elapsed,flush=True)
    changed=[f for f,h in manifest['source_sha256'].items() if hashes([Path(f)])[f]!=h]
    if changed: raise RuntimeError('Inputs changed during run: '+str(changed))
    return int(any(r['result']!='PASS' for r in results))

if __name__=='__main__': raise SystemExit(main())
