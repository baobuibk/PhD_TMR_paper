#!/usr/bin/env python3
"""Publish verified RTL observations, never simulated Linux/board measurements."""
import hashlib,html,json,struct,sys
from pathlib import Path
from common import PORT,SOURCE,hashes
sys.path.insert(0,str(PORT/'host'))
from analyze_events import decode
ROOT=PORT.parents[1];DATA=ROOT/'docs/data/mss-lab';IMG=ROOT/'docs/img/mss-lab'
DATA.mkdir(parents=True,exist_ok=True);IMG.mkdir(parents=True,exist_ok=True)
def svg(width,height,items):return f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}"><rect width="100%" height="100%" fill="white"/><g font-family="DejaVu Sans, sans-serif" fill="#18334c">'+''.join(items)+'</g></svg>'
def label(x,y,s,size=14):return f'<text x="{x}" y="{y}" font-size="{size}">{html.escape(s)}</text>'
items=[label(25,28,'MSS Linux → fabric TMR fault-injection laboratory',20)]
def box(x,y,w,h,lines,color):
 items.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="7" fill="{color}" stroke="#426783"/>')
 for i,line in enumerate(lines):items.append(label(x+12,y+23+i*21,line))
def arrow(x1,y1,x2,y2):
 items.append(f'<path d="M{x1},{y1} L{x2},{y2}" stroke="#426783" fill="none" stroke-width="2" marker-end="url(#arrow)"/>')
items.append('<defs><marker id="arrow" markerWidth="9" markerHeight="9" refX="8" refY="4" orient="auto"><path d="M0,0 L8,4 L0,8" fill="#426783"/></marker></defs>')
box(25,65,230,100,['Host PC','USB–Ethernet → kit RJ45','SSH/SCP + hash verification'],'#e7f2ff')
box(325,65,260,100,['Hard MSS / U54 Linux','UIO collector → filesystem','Outside operational DUT reset'],'#e4f5ed')
box(655,65,260,100,['FIC3 APB router','0x40010000 / 4 KiB','Other addresses → vendor IP'],'#e7f2ff')
arrow(255,110,325,110);arrow(585,110,655,110)
box(655,220,260,110,['APB CDC + FI controller','2 RF descriptors + loader','Timestamp + retained FIFO','Global lab reset only'],'#fff1d6');arrow(785,165,785,220)
box(325,220,260,110,['Fabric TMR CPU','3 RF storage mutation hooks','ITCM/DTCM load + readback','Critical / PC / GPIO / ACK'],'#e7f2ff');arrow(655,250,585,250);arrow(585,300,655,300)
box(25,220,230,110,['Safety supervisor','Clamp / isolate','Reset DUT, retain lab logs'],'#ffe6e6');arrow(325,250,255,250);arrow(255,300,325,300)
items.append(label(25,375,'Linux reference integration pending vendor IP availability; no board acquisition claimed.',14))
(IMG/'architecture.svg').write_text(svg(950,400,items))
runs={'rf-storage':'lab-rf-03','apb-cdc-fifo':'lab-unit-05','apb-router':'lab-router-01','soc-loader-two-faults':'lab-soc-07','critical-pi-single':'lab-pi-single-03','critical-pi-double':'lab-pi-double-05'}
results={}
for name,run in runs.items():
 root=PORT/'build'/run;result=json.loads((root/'results.json').read_text());assert result['passed'],run
 results[name]=dict(passed=True,run=str(root.relative_to(PORT)),result_sha256=hashlib.sha256((root/'results.json').read_bytes()).hexdigest(),source_sha256=result['source_sha256'])
 if name.startswith('critical-pi') or name.startswith('soc-loader'):
  raw=(root/'events.hex').read_text();words=[int(w,16) for w in raw.split()];rows=decode(struct.pack('<'+'I'*len(words),*words))
  (DATA/(name+'-events.json')).write_text(json.dumps(dict(origin='Questa RTL simulation; not FPGA acquisition',run=str(root.relative_to(PORT)),raw_sha256=hashlib.sha256(raw.encode()).hexdigest(),events=rows),indent=2)+'\n')
  results[name]['events']=len(rows);results[name]['ack_ticks']=[r['tick'] for r in rows if r['flags']&3]
  if name=='critical-pi-double':
   first=results[name]['ack_ticks'][0]-8;last=results[name]['ack_ticks'][1]+80
   points=[r for r in rows if first<=r['tick']<=last];items=[label(20,28,'RTL observations: second RF fault during the PI critical handler',18)]
   scale=lambda tick:180+(tick-first)*7
   for i,(key,title) in enumerate([('critical','critical-active'),('safe','safe-active'),('reset','reset-request')]):
    y=85+i*75;items.append(label(15,y,title));items.append(f'<line x1="180" y1="{y}" x2="{scale(last)}" y2="{y}" stroke="#ddd"/>')
    previous=next((r[key] for r in reversed(rows) if r['tick']<first),0);x=180;path=f'M{x},{y-previous*25}'
    for row in points:
     nx=scale(row['tick']);value=row[key];path+=f' H{nx} V{y-value*25}';previous=value
    path+=f' H{scale(last)}';items.append(f'<path d="{path}" stroke="#185a9d" stroke-width="2" fill="none"/>')
   for n,tick in enumerate(results[name]['ack_ticks']):
    x=scale(tick);items.append(f'<line x1="{x}" y1="45" x2="{x}" y2="255" stroke="#c14438" stroke-dasharray="4 4"/>');items.append(label(x+3,55+n*17,f'ACK{n}: tick {tick}',12))
   items.append(label(20,295,'Event reconstruction, not a pad waveform. Programmed delay=8; observed ACK separation=11 DUT cycles.',13))
   (IMG/'critical-double.svg').write_text(svg(950,320,items))
assert 'Ran 8 tests' in (PORT/'build/linux-tools-02/software-tests.log').read_text() and '\nOK\n' in (PORT/'build/linux-tools-02/software-tests.log').read_text()
assert (PORT/'build/kernel-check-01/module/tmro_uio.ko').exists()
controls=json.loads((PORT/'build/lab-disabled-regression-04/results.json').read_text());assert controls['passed']==3
overlay=json.loads((PORT/'build/lab-overlay-api-04/overlay-result.json').read_text());assert overlay['passed'] and overlay['vendor_interfaces_stubbed']
synthesis=json.loads((PORT/'build/lab-synth-07/result.json').read_text());assert synthesis['passed'] and synthesis['netlist_check']['passed']
report=dict(lab_component_synthesis=synthesis,smartdesign_stub_test=overlay,controls=controls,evidence='Server simulation/build checks only; no board deployment',rtl_tests=results,
 software_source_sha256=hashes([p for p in (PORT/'linux').iterdir() if p.is_file()]+list((PORT/'host').glob('*.py'))+list((PORT/'tests').glob('*.py'))),
 software_tests=dict(count=8,passed=True,log='build/linux-tools-02/software-tests.log'),
 build_checks=dict(collector_native='gcc -O2 -Wall -Wextra -Werror -std=c11',collector_rv64='static RV64 Linux ELF; cross-built, not run on board',uio_driver='module built against extracted Debian Linux 6.1.0-54 amd64 headers; not board RISC-V kernel',device_tree='dtc overlay compile passed'),
 mss_integration=dict(passed=False,reference='f09b6e0d545c69406dd1e3b4582c3827d6d79efd',mss_cxz_generated=True,reason='Vendor IP absent; repository download failure/HTTP 403; SmartDesign overlay not fully executed'),
 limits=['No FPGA Linux boot or network/SCP test','No final timing closure','RF hooks are instrumentation; no irradiation measurements'])
(DATA/'validation.json').write_text(json.dumps(report,indent=2)+'\n');print(DATA/'validation.json')
