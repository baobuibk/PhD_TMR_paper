#!/usr/bin/env python3
"""Audit F-5 open SoC evidence without mixing it with earlier MSS revisions."""
import argparse,json,re,hashlib
from datetime import datetime,timezone
from pathlib import Path
from common import SOURCE,PORT,hashes
from check_netlist import inspect


def audit_test(tag,path):
    result=json.loads((path/'results.json').read_text())
    failures=[]
    inputs=result.get('source_sha256',{})
    if inputs:
        for file,digest in inputs.items():
            p=Path(file)
            if not p.is_file() or hashlib.sha256(p.read_bytes()).hexdigest()!=digest:
                failures.append('Source changed/missing: '+file)
        log=path/'simulation.log';logs=[log]
        passed=result.get('passed') is True and result.get('exit_code')==0
    else:
        rows=result.get('tests',[]);logs=[Path(row['log']) for row in rows]
        manifest=json.loads((path/'manifest.json').read_text())
        for file,digest in manifest['source_sha256'].items():
            p=Path(file)
            if not p.is_file() or hashlib.sha256(p.read_bytes()).hexdigest()!=digest:
                failures.append('Source changed/missing: '+file)
        passed=bool(rows) and result.get('passed')==result.get('total')==result.get('completed') and all(row['result']=='PASS' and row['exit_code']==0 for row in rows)
    for log in logs:
        text=log.read_text(errors='replace') if log.is_file() else ''
        if 'TEST_PASS' not in text or 'TEST_FAIL' in text:failures.append('Invalid transcript: '+str(log))
    return dict(tag=tag,passed=bool(passed and not failures),result=result,
                artifact_sha256=hashes([path/'results.json',*logs]),errors=failures)


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--test',action='append',required=True,help='TAG=work directory')
    p.add_argument('--synthesis',type=Path,required=True);p.add_argument('--out',type=Path,required=True)
    a=p.parse_args();tests=[]
    for value in a.test:
        tag,path=value.split('=',1);tests.append(audit_test(tag,Path(path).resolve()))
    work=a.synthesis.resolve();result=json.loads((work/'result.json').read_text())
    netlist=work/'project/synthesis/polarfire_tmr_top.vm'
    mapped=inspect(netlist,'soc','polarfire_tmr_top')
    shared=mapped['shared_peripheral_instances'];expected=dict(uart=3,spi=2,i2c=2,pwm=1,gpio=2,dma=1)
    ip_ok=all(len(shared.get(k,[]))==count for k,count in expected.items())
    changed=[f for f,h in result['manifest']['source_sha256'].items() if not Path(f).is_file() or hashlib.sha256(Path(f).read_bytes()).hexdigest()!=h]
    synth_log=(work/'libero.log').read_text(errors='replace')
    synth_ok=result.get('passed') is True and result.get('exit_code')==0 and mapped['passed'] and ip_ok and not changed and 'Synthesis completed.' in synth_log
    report_text=(work/'project/synthesis/polarfire_tmr_top.srr').read_text(errors='replace')
    lut=re.search(r'Total LUTs:\s+(\d+)',report_text)
    report=dict(passed=bool(synth_ok and all(t['passed'] for t in tests)),revision='F-5 open peripheral SoC',
        recorded_utc=datetime.now(timezone.utc).isoformat(),simulation_cases=sum(t['result'].get('total',1) for t in tests),
        device='MPFS095T-1FCSG325E',top='polarfire_tmr_top',tests=tests,
        synthesis=dict(passed=bool(synth_ok),result=result,netlist=mapped,expected_shared_instances=expected,
            peripheral_instances_passed=ip_ok,changed_inputs=changed,
            mapped_luts=int(lut[1]) if lut else None,
            artifact_sha256=hashes([netlist,work/'libero.log',work/'result.json',work/'project/synthesis/polarfire_tmr_top.srr',
                work/'project/designer/polarfire_tmr_top/polarfire_tmr_top_compile_netlist.log'])),
        source_sha256=hashes([PORT/'scripts/report_open_soc.py',PORT/'scripts/check_netlist.py',PORT/'scripts/run_lab_tests.py',
            PORT/'scripts/build_soc_smoke.py',SOURCE/'sw/soc/peripheral_smoke.S',SOURCE/'sw/soc/tmro_soc.h',PORT/'sim/soc-cases.txt']),
        limits=['Shared peripherals and DMA are single copy, not TMR hardened',
            'DMA is project-authored; the local E203 source contains no DMA',
            'No hardware request pacing, byte transfers, scatter/gather or DMA watchdog',
            'CPU/loader priority permits DMA starvation under continuous higher-priority traffic',
            'Accepted bus writes cannot be undone by fail-safe; pad override and reset are separate',
            'RTL peripheral pad models, not physical board voltage/connector measurements',
            'Synthesis only: no place-and-route, timing signoff, bitstream or board programming',
            'Fabric-only target; previous full-MSS synthesis predates this revision',
            'Selected compatibility cases only; historical full regression counts were not rerun'])
    a.out.parent.mkdir(parents=True,exist_ok=True);a.out.write_text(json.dumps(report,indent=2)+'\n')
    print('PASS' if report['passed'] else 'FAIL',a.out)
    return int(not report['passed'])
if __name__=='__main__':raise SystemExit(main())
