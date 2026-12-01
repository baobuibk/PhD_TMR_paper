#!/usr/bin/env python3
"""Publish F-2 follow-up evidence, preserving DUT failures and latent outcomes.

No simulations are reinterpreted as passes merely because the tool completed.
The PI oracle is a separate integer implementation, outside the firmware/TB.
"""
import argparse
import csv
import gzip
import hashlib
from html import escape
import json
from pathlib import Path
import re
import shutil

ROOT = Path(__file__).resolve().parents[2]
DOCS = ROOT.parents[2] / "docs"


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def oracle():
    integral = 0
    commands = []
    for sample in range(32):
        temperature = 180 + (sample * 7) % 50
        error = 220 - temperature
        integral = min(128, max(-128, integral + error))
        commands.append(min(255, max(0, 3 * error + integral)))
    return commands, sum((i+1)*value for i, value in enumerate(commands))


def records(path):
    with path.open() as file:
        return [row for row in csv.DictReader(file) if None not in row.values()]


def digital_wave(path, rows, title, signals, start, end, unit="ns"):
    width, left, plot = 1280, 170, 1070
    height = 115 + len(signals)*38
    key = "time_ns" if unit == "ns" else "time_ps"
    selected = [row for row in rows if start <= float(row[key]) <= end]
    before = [row for row in rows if float(row[key]) < start]
    if before:
        selected.insert(0, dict(before[-1], **{key: str(start)}))
    x = lambda time: left+(time-start)*plot/max(1,end-start)
    svg = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}" role="img">',
           f'<title>{escape(title)}</title>', '<rect width="100%" height="100%" fill="white"/>',
           '<g font-family="Arial,Helvetica,sans-serif" font-size="14" fill="#172b4d">',
           f'<text x="20" y="30" font-size="21" font-weight="bold">{escape(title)}</text>',
           f'<text x="20" y="55">Measured RTL samples / mutation snapshots; time in {unit}. State: 0 RUN, 1 ISOLATE, 2 RESET, 3 BOOT, 4 LOCKED.</text>']
    for tick in range(9):
        time=start+(end-start)*tick/8
        svg += [f'<path d="M{x(time):.2f} 85 V{height-15}" stroke="#d9e2ec"/>',
                f'<text x="{x(time):.2f}" y="80" text-anchor="middle">{time:.1f}</text>']
    for index, signal in enumerate(signals):
        y=100+38*index
        svg.append(f'<text x="15" y="{y+18}">{escape(signal)}</text>')
        if index%2==0:
            svg.append(f'<rect x="{left}" y="{y}" width="{plot}" height="29" fill="#f4f7fc"/>')
        if selected:
            last_value=selected[-1][signal]
            svg.append(f'<text x="{left+plot+8}" y="{y+19}" font-size="12">{escape(last_value)}</text>')
        runs=[]
        for row in selected:
            value=row[signal]
            if not runs or runs[-1][1]!=value:
                runs.append((float(row[key]),value))
        bus=signal in {"state","pair","suspect","gpio","injections","boot","timer","count","cause","healthy","state_raw","timer_raw","healthy_raw"}
        for i,(time,value) in enumerate(runs):
            stop=runs[i+1][0] if i+1<len(runs) else end
            a,b=x(time),x(stop)
            if bus or value not in {"0","1"}:
                svg.append(f'<rect x="{a:.2f}" y="{y+2}" width="{max(.1,b-a):.2f}" height="24" fill="none" stroke="#365c9b"/>')
                if b-a>18:
                    label=f'{int(value):03b}' if signal in {"pair","suspect"} and value.isdecimal() else value
                    svg.append(f'<text x="{(a+b)/2:.2f}" y="{y+19}" text-anchor="middle">{escape(label)}</text>')
            else:
                level=y+4 if value=="1" else y+25
                svg.append(f'<path d="M{a:.2f} {level} H{b:.2f}" stroke="#226748" stroke-width="2" fill="none"/>')
                if i: svg.append(f'<path d="M{a:.2f} {y+4} V{y+25}" stroke="#226748" stroke-width="2"/>')
    path.write_text("\n".join(svg+["</g></svg>"])+"\n")


def control_plot(path, commands, measured):
    left, top, width, height=75,80,1080,330
    xy=lambda i,value: (left+i*width/31,top+height*(255-value)/255)
    points=lambda data: ' '.join(f'{xy(i,v)[0]:.2f},{xy(i,v)[1]:.2f}' for i,v in enumerate(data))
    svg=['<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1220 500" role="img">',
         '<title>Integer PI critical task: independent oracle and actual GPIO outputs</title>',
         '<rect width="100%" height="100%" fill="white"/>',
         '<g font-family="Arial,Helvetica,sans-serif" fill="#172b4d" font-size="16">',
         '<text x="30" y="30" font-size="22" font-weight="bold">Critical PI task under one RF SEU: all 32 actuator outputs match</text>',
         '<text x="30" y="56">Fixed synthetic temperature sequence; green = actual GPIO pad, red circles = independent host oracle</text>']
    for value in (0,64,128,192,255):
        y=xy(0,value)[1]
        svg.extend([f'<path d="M{left} {y} H{left+width}" stroke="#d9e2ec"/>', f'<text x="25" y="{y+5}">{value}</text>'])
    svg.append(f'<polyline points="{points(measured)}" fill="none" stroke="#226748" stroke-width="3"/>')
    for i,value in enumerate(commands):
        x,y=xy(i,value)
        svg.append(f'<circle cx="{x:.2f}" cy="{y:.2f}" r="4" fill="white" stroke="#bb3636" stroke-width="2"/>')
    for i in (0,4,8,12,16,20,24,28,31):
        svg.append(f'<text x="{xy(i,0)[0]:.2f}" y="442" text-anchor="middle">{i}</text>')
    svg+=['<text x="510" y="477">Sensor sample index</text>','</g></svg>']
    path.write_text("\n".join(svg)+"\n")


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--work",type=Path,default=Path("build/f2-followup-run"))
    parser.add_argument("--cpu-work",type=Path,required=True)
    parser.add_argument("--supervisor-work",type=Path,default=Path("build/f2-supervisor-fi"))
    parser.add_argument("--images",type=Path,default=Path("sw/images"))
    parser.add_argument("--hardened", action="store_true", help="Publish separate post-fix evidence")
    args=parser.parse_args()
    work=ROOT/args.work
    name="f2-hardened" if args.hardened else "f2-followup"
    data=DOCS/"data"/name; figures=DOCS/"img"/name
    data.mkdir(parents=True,exist_ok=True);figures.mkdir(parents=True,exist_ok=True)
    expected,checksum=oracle()
    expected_cases=[line.split('|') for line in (ROOT/"sim/cases.txt").read_text().splitlines()
                    if line.startswith(("followup|","followup_spi|"))]
    tests=[]; traces={}
    for group,tag,image,plusargs in expected_cases:
        logs=list(work.glob("shard-*/logs/"+tag+"_*.log"))
        if len(logs)!=1: raise RuntimeError(f"Missing/ambiguous log for {tag}")
        log=logs[0]; text=log.read_text(); base=log.parent.parent/"followup"
        matches=re.findall(r'^\[FOLLOWUP-RESULT\] (.*)$',text,re.M)
        metrics=dict(re.findall(r'(\w+)=([^ ]+)',matches[0])) if matches else {}
        injected=re.findall(r'^\[FOLLOWUP-INJECT\] (.*)$',text,re.M)
        injection_rows=[dict(re.findall(r'(\w+)=([^ ]+)',line)) for line in injected]
        for inj in injection_rows:
            assert int(inj['pre'],16)^int(inj['post'],16)==1<<int(inj['bit'])
        simulator_pass="TEST_PASS [FOLLOWUP]" in text and "TEST_FAIL" not in text
        errors=[]; traces[tag]=records(base/(tag+'.csv'))
        gpio=records(base/(tag+'-gpio.csv'))
        signature_checked=False
        if metrics.get('signature')=='1':
            lines=(base/(tag+'.sig')).read_text().splitlines()
            if len(lines)!=33: errors.append('signature length')
            else:
                for i,line in enumerate(lines[:32]):
                    fields=line.split(); values=[int(v,16) for v in fields[1:]]
                    if int(fields[0])!=i or values[:3]!=[expected[i]]*3 or values[3:]!=[0x55aa33cc]*3:
                        errors.append(f'signature sample {i}')
                if [int(v,16) for v in lines[-1].split()[1:]]!=[checksum]*3: errors.append('checksum')
            last_boot=max(int(row['boot']) for row in gpio)
            active=[row for row in gpio if int(row['boot'])==last_boot]
            if len(active)!=32: errors.append('actuator count')
            for i,row in enumerate(active):
                if i>=32 or int(row['index'])!=i or int(row['command'])!=expected[i] or int(row['pad'])!=expected[i]:
                    errors.append(f'actuator sample {i}')
            if not 0<int(metrics['response'])<=int(metrics['deadline']): errors.append('deadline')
            signature_checked=True
        if simulator_pass and tag!='f2-flash-bad-image' and not signature_checked:
            errors.append('required control signature absent')
        if simulator_pass and (len(matches)!=1 or errors): verdict='HOST_FAIL'
        elif simulator_pass: verdict='PASS'
        elif 'TEST_FAIL [FOLLOWUP]' in text: verdict='DUT_FAIL'
        else: verdict='TOOL_OR_INCOMPLETE'
        witness=re.findall(r'^\[FOLLOWUP-SUPERVISOR\].*$',text,re.M)
        if args.hardened and tag in {'f2-supervisor-state-seu','f2-supervisor-timer-seu'}:
            assert len(witness)==1
            mutation=dict(re.findall(r'(\w+)=([^ ]+)',witness[0]))
            xor=int(mutation['pre'])^int(mutation['post'])
            assert xor and not (xor & (xor-1)), mutation
        row=dict(group=group,tag=tag,image=image,plusargs=plusargs,verdict=verdict,
                 metrics=metrics,confirmed_seus=injection_rows,host_errors=errors,
                 signature_checked=signature_checked,
                 evidence_kind=("LATENT_OBSERVATION" if metrics.get("outcome")=="LATENT_CSR" else "NEGATIVE_WITNESS" if verdict=="DUT_FAIL" else "REQUIREMENT_CHECK"),
                 critical_response_edges=int(metrics["response"]) if signature_checked else None, witness=witness,
                 log_sha256=sha(log),trace_sha256=sha(base/(tag+'.csv')),
                 image_sha256=sha(ROOT/args.images/(image+'.riscv.verilog')))
        for suffix in ('.csv','-gpio.csv','.sig'):
            path=base/(tag+suffix)
            if path.exists():
                if suffix.endswith('.csv'): (data/(path.name+'.gz')).write_bytes(gzip.compress(path.read_bytes(),mtime=0))
                else: shutil.copy2(path,data/path.name)
        shutil.copy2(log,data/(tag+'.log'));tests.append(row)
    cpu_dir=ROOT/args.cpu_work
    cpu=json.loads((cpu_dir/'validation.json').read_text())
    assert cpu['total']==97 and cpu['passed']==97 and cpu['failed_or_not_run']==0
    for test in cpu['tests']:
        log=Path(test['log']);text=log.read_text()
        assert test['result']=='PASS' and 'TEST_PASS' in text and 'TEST_FAIL' not in text
        if test['group']=='arch': assert '[SIGNATURE] PASS' in text
        test['log_sha256']=sha(log)
        test['image_sha256']=sha(Path(cpu['images'])/(test['image']+'.riscv.verilog'))
    (data/'cpu-arch.json').write_text(json.dumps(cpu,indent=2)+'\n')
    supervisor=[]
    for i in range(18):
        log=ROOT/args.supervisor_work/f'case-{i}.log';text=log.read_text()
        match=re.search(r'^\[SUPERVISOR-RESULT\] (.*)$',text,re.M)
        if not match: raise RuntimeError(f'Incomplete supervisor test {i}')
        metrics={key:int(value) for key,value in re.findall(r'(\w+)=(\d+)',match[1])}
        violations=re.findall(r'^\[SUPERVISOR-VIOLATION\].*$',text,re.M)
        injections=re.findall(r'^\[SUPERVISOR-INJECT\].*$',text,re.M)
        assert metrics['injections']==(0 if i==0 else 1)
        for line in injections:
            mutation=dict(re.findall(r'(\w+)=([^ ]+)',line))
            xor=int(mutation['pre'],16)^int(mutation['post'],16)
            assert xor and not (xor & (xor-1))
        if args.hardened:
            assert 'TEST_PASS [SUPERVISOR]' in text and 'TEST_FAIL' not in text
            assert metrics['violations']==0
        supervisor.append(dict(case=i,metrics=metrics,violations=violations,
            properties=sorted({line.split(" ",3)[-1] for line in violations}),
            injections=injections,log_sha256=sha(log)))
        shutil.copy2(log,data/f'supervisor-{i}.log')
        path=ROOT/args.supervisor_work/f'case-{i}.csv'
        (data/f'supervisor-{i}.csv.gz').write_bytes(gzip.compress(path.read_bytes(),mtime=0))
    refs=[ROOT/'filelist/rtl.f',ROOT/'sim/cases.txt',ROOT/'tb/tb_top.v',ROOT/'tb/tb_followup.svh',
          ROOT/'tb/tb_supervisor_fault.sv',ROOT/'sw/fi_tests/critical_control.S',
          ROOT/'scripts/sim/run_sim.tcl',ROOT/'scripts/sim/run_f2_followup.py',ROOT/'sw/fi_tests/build_critical_control.sh',Path(__file__),ROOT/'rtl/core/config.v',ROOT/'rtl/core/e203_defines.v']
    refs += [ROOT/line for line in (ROOT/'filelist/rtl.f').read_text().splitlines() if line and not line.startswith(('+','#'))]
    result=dict(scope=('F-2H protected supervisor regression' if args.hardened else 'Six F-2 follow-up priorities; original production RTL, no hardening changes'),
        simulator='Vivado/XSim 2026.1 (SoC), Icarus Verilog (supervisor unit)',
        work=str(args.work),cpu_work=str(args.cpu_work),supervisor_work=str(args.supervisor_work),
        total=len(tests),passed=sum(t['verdict']=='PASS' for t in tests),
        failed=sum(t['verdict'] in {'DUT_FAIL','HOST_FAIL'} for t in tests),
        incomplete=sum(t['verdict']=='TOOL_OR_INCOMPLETE' for t in tests),
        cpu_arch_total=97,cpu_arch_passed=97,oracle_commands=expected,oracle_checksum=checksum,
        deadline_edges=2400,deadline_basis='Selected from clean 1885-edge pilot before the full fault campaign; synthetic, not mission-derived',
        latent_observations=sum(t["evidence_kind"]=="LATENT_OBSERVATION" for t in tests),
        behavioral_checks_passed=sum(t["verdict"]=="PASS" and t["evidence_kind"]!="LATENT_OBSERVATION" for t in tests),
        supervisor_control_passed=supervisor[0]['metrics']['violations']==0,
        supervisor_fault_trials=17,supervisor_fault_trials_with_violations=sum(s['metrics']['violations']>0 for s in supervisor[1:]),
        spi_loader_sha256=sha(ROOT/args.images/'spi-loader.verilog'),
        source_snapshot_timing='Captured after execution; production RTL unchanged throughout this campaign',
        source_sha256={str(p.relative_to(ROOT)):sha(p) for p in sorted(set(refs))},tests=tests,supervisor=supervisor)
    if args.hardened:
        sweep_log=ROOT/args.supervisor_work/'sweep.log'
        sweep_text=sweep_log.read_text()
        assert '[SUPERVISOR-SWEEP] trials=453 failures=0 repair_edges=1' in sweep_text
        assert '[SUPERVISOR-ACK-GUARDS] checks=2 failures=0' in sweep_text
        assert 'TEST_PASS [SWEEP]' in sweep_text and 'TEST_FAIL' not in sweep_text
        sweep_csv=ROOT/args.supervisor_work/'sweep.csv'
        sweep_rows=records(sweep_csv)
        assert len(sweep_rows)==453
        for row in sweep_rows:
            assert int(row['pre'],16)^int(row['post'],16)==1<<int(row['bit'])
        result['stored_bit_sweep']=dict(trials=453,failed=0,ack_guards=2,
            log_sha256=sha(sweep_log),trace_sha256=sha(sweep_csv))
        for name in ['tb/tb_supervisor_sweep.sv','scripts/vivado/check_safety_supervisor.tcl']:
            result['source_sha256'][name]=sha(ROOT/name)
        shutil.copy2(sweep_log,data/'supervisor-sweep.log')
        (data/'supervisor-sweep.csv.gz').write_bytes(gzip.compress(sweep_csv.read_bytes(),mtime=0))
    (data/'results.json').write_text(json.dumps(result,indent=2)+'\n')
    control=records(next(work.glob('shard-*/followup/f2-control-rf-single-gpio.csv')))
    control_plot(figures/'control-oracle.svg',expected,[int(r['pad']) for r in control])
    signals=['critical','injections','pair','suspect','irq','recover','restore','done','safe','reset','gpio','state']
    double=traces['f2-rf-double-gap8'];center=next(float(r['time_ns']) for r in double if r['safe']=='1')
    digital_wave(figures/'stored-rf-double.svg',double,'Stored RF SEUs during PI task: containment and reset',signals,center-300,center+250)
    failing=traces['f2-supervisor-state-seu'];center=(next(float(r['time_ns']) for r in failing if r['state']=='1') if args.hardened else float(failing[-1]['time_ns']))
    if args.hardened:
        digital_wave(figures/'supervisor-state-seu.svg',failing,
            'Protected state SEU: raw state flips, voted state and safe GPIO hold',
            ['state_raw','state','safe_latched','safe','reset','gpio','critical'],center-10,center+30)
    else:
        digital_wave(figures/'supervisor-release-violation.svg',failing,
            'DUT FAIL: state 1 to 0 releases GPIO 0 to 160 without ACK',signals,center-150,center)
    flash=traces['f2-flash-fatal-reboot'];released=[r for r in flash if r['boot']=='2' and r['state']=='0']
    center=float(released[0]['time_ns'])
    digital_wave(figures/'flash-reboot.svg',flash,'Flash reboot after clearing retained ITCM: qualified output release',signals,center-300,center+200)
    unit=records(ROOT/args.supervisor_work/'case-12.csv')
    if args.hardened:
        start=next(float(r['time_ps']) for r in unit if r['state']=='3')-10000
        end=next(float(r['time_ps']) for r in unit if r['state']=='0' and float(r['time_ps'])>start)+20000
        digital_wave(figures/'supervisor-early-ack.svg',unit,'Protected healthy counter: early ACK rejected',
            ['state','safe','reset','ack','healthy','healthy_raw','timer'],start,min(end,float(unit[-1]['time_ps'])),unit='ps')
        timer=traces['f2-supervisor-timer-seu']
        center=next(float(r['time_ns']) for r in timer if r['state']=='2')
        digital_wave(figures/'supervisor-timer-seu.svg',timer,'Protected timer SEU: reset duration preserved',
            ['timer_raw','state','safe','reset','gpio'],center-5,center+80)
    else:
        digital_wave(figures/'supervisor-early-ack.svg',unit,'DUT FAIL: healthy-counter upset permits an early boot release',
            ['state','pair','safe','isolate','reset','healthy','timer','count'],next(float(r['time_ps']) for r in unit if r['state']=='3' and int(r['healthy'])>=8)-30000,
            next(float(r['time_ps']) for r in unit if r['state']=='3' and int(r['healthy'])>=8)+30000,unit='ps')
    print(json.dumps({key:result[key] for key in ('total','passed','failed','incomplete','cpu_arch_passed','supervisor_fault_trials_with_violations')},indent=2))
    return 1 if result['failed'] or result['incomplete'] or (args.hardened and any(s['metrics']['violations'] for s in supervisor)) else 0


if __name__=='__main__':
    raise SystemExit(main())
