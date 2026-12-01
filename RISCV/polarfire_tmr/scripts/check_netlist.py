#!/usr/bin/env python3
"""Check actual mapped TMR storage and memory instances in a Synplify VM netlist.

This checks separate logical cells, not placement separation or radiation proof.
"""
import argparse
from collections import Counter
import json
from pathlib import Path
import re
from common import hashes


def inspect(path, scope='soc',root=None):
    text=re.sub(r'\(\*.*?\*\)', '', path.read_text(), flags=re.S)
    text=re.sub(r'//[^\n]*','',text)
    modules={}
    for m in re.finditer(r'(?m)^module\s+(\S+)\s*\(.*?\bendmodule\b',text,re.S):
        instances=[]
        for typ,name in re.findall(r'(?m)^\s*(\\\S+|[A-Za-z_]\w*)\s+(\\\S+|[A-Za-z_]\w*)\s*\(',m[0]):
            if typ!='module':instances.append((typ.lstrip('\\'),name.lstrip('\\')))
        modules[m[1].lstrip('\\')]=instances
    top=root or {'soc':'polarfire_tmr_top','cpu':'e203_cpu_top','supervisor':'safety_supervisor'}[scope]
    if top not in modules:raise ValueError('Mapped top absent: '+top)
    def walk(typ,name=''):
        for cell,inst in modules.get(typ,[]):
            full=name+'.'+inst if name else inst
            if cell in modules:
                yield ('hier',full,cell)
                yield from walk(cell,full)
            else:yield ('leaf',full,cell)
    records=list(walk(top)); cores={};rams={};controllers={};ecc_rams={}
    # Report shared peripheral state even when Synplify flattens the module.
    # Counting unique instance prefixes avoids counting each primitive as an IP.
    shared={key:set() for key in ('uart','spi','i2c','pwm','gpio','dma')}
    for kind,name,typ in records:
        for key,pattern in {
            'uart':r'(?:^|\.)(u_perips_apb_uart[012])(?:\.|$)',
            'spi':r'(?:^|\.)(u_perips_apb_spi[12])(?:\.|$)',
            'i2c':r'(?:^|\.)(u_perips_apb_i2c[01])(?:\.|$)',
            'pwm':r'(?:^|\.)(u_perips_apb_pwm)(?:\.|$)',
            'gpio':r'(?:^|\.)(u_perips_apb_gpio[AB])(?:\.|$)',
            'dma':r'(?:^|\.)(u_soc_bus\.u_dma)(?:\.|$)',
        }.items():
            match=re.search(pattern,name)
            if match:shared[key].add(name[:match.end(1)])
    for kind,name,typ in records:
        if kind!='hier':continue
        match=re.search(r'gen_cores\[(\d)\]\.u_e203_core$',name)
        if match:cores[match[1]]=dict(module=typ,resources=dict(Counter(t for k,n,t in walk(typ) if k=='leaf')))
        match=re.search(r'gen_srams\[(\d)\]\.u_e203_srams$',name)
        if match:
            rams[match[1]]=dict(Counter(t for k,n,t in walk(typ) if k=='leaf'))
            # Byte SECDED adds 20 LSRAMs per 64-KiB DTCM replica.
            # Count actual parity-storage primitives, not just total RAMs.
            ecc_rams[match[1]]=sum(k=='leaf' and t=='RAM1K20' and
                'u_e203_dtcm_ram.' in n and 'check_r' in n for k,n,t in walk(typ))
        match=re.search(r'gen_tcm\[(\d)\]\.u_e203_(itcm|dtcm)_ctrl$',name)
        if match:controllers[match[1]+'-'+match[2]]=dict(Counter(t for k,n,t in walk(typ) if k=='leaf'))
    supervisor=[]
    for kind,name,typ in records:
        if kind=='leaf' and typ=='SLE' and (scope=='supervisor' or 'u_safety_supervisor.' in name):
            m=re.search(r'(?:^|\.)q([012])(?:\[\d+\])?$',name)
            if m:supervisor.append(m[1])
    banks=dict(Counter(supervisor));errors=[]
    plic=dict(Counter(m[1] for kind,name,typ in records if kind=='leaf' and typ=='SLE'
                      for m in [re.search(r'g_copy\[(\d)\]\.u_sirv_plic_man\.',name)] if m))
    if scope in {'soc','cpu'}:
        if set(cores)!={'0','1','2'}:errors.append('Expected three distinct core instances')
        for i,row in cores.items():
            if row['resources'].get('SLE',0)<100:errors.append('Missing core state '+i)
        if set(rams)!={'0','1','2'}:errors.append('Expected three SRAM groups')
        for i,row in rams.items():
            parity=ecc_rams.get(i,0)
            if parity not in {0,20}:errors.append('Unexpected DTCM ECC storage in replica '+i)
            if row.get('RAM1K20',0)!=64+parity:
                errors.append('Expected 64 data LSRAMs plus observed ECC storage in replica '+i)
        if any(ecc_rams.values()) and set(ecc_rams.values())!={20}:
            errors.append('DTCM ECC storage is missing from a replica')
        if len(controllers)!=6:errors.append('Expected three ITCM and three DTCM controller instances')
    # TMR SoC builds hold three PLIC copies; none may be merged or trimmed away.
    if scope=='soc' and (set(plic)!={'0','1','2'} or len(set(plic.values()))!=1 or min(plic.values())<100):
        errors.append('Expected three equal PLIC state copies')
    if scope in {'soc','supervisor'} and any(banks.get(str(i),0)!=138 for i in range(3)):
        errors.append('Expected three independent 138-bit supervisor banks')
    return dict(passed=not errors,scope=scope,netlist=str(path),netlist_sha256=hashes([path])[str(path)],
                cores=cores,memory_replicas=rams,dtcm_ecc_check_blocks=ecc_rams,tcm_controllers=controllers,
                supervisor_stored_bits=banks,plic_copy_sles=plic,shared_peripheral_instances={k:sorted(v) for k,v in shared.items()},
                resources=dict(Counter(t for k,n,t in records if k=='leaf')),errors=errors)


def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('netlist',type=Path)
    p.add_argument('--scope',choices=['soc','cpu','supervisor'],default='soc');p.add_argument('--out',required=True,type=Path);a=p.parse_args()
    result=inspect(a.netlist.resolve(),a.scope);a.out.write_text(json.dumps(result,indent=2)+'\n')
    print('PASS' if result['passed'] else 'FAIL',result['errors'],result['supervisor_stored_bits'])
    return int(not result['passed'])
if __name__=='__main__':raise SystemExit(main())
