#!/usr/bin/env python3
"""Compact vector views of the implemented CPU for two-column publication.

Detailed source architecture remains in docs/control-core-architecture.md.
No measured waveform or result data is changed by this drawing script.
"""
from pathlib import Path
from html import escape
DEST=Path(__file__).resolve().parents[2]/'img/paper-access'
DEST.mkdir(parents=True,exist_ok=True)
class Figure:
 def __init__(self,h,title):
  self.items=[f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1000 {h}" role="img"><title>{escape(title)}</title><defs><marker id="a" markerWidth="9" markerHeight="9" refX="8" refY="4" orient="auto"><path d="M0 0L8 4L0 8Z" fill="#233f5a"/></marker></defs><rect width="100%" height="100%" fill="white"/>']
 def text(self,x,y,t,size=20,bold=False,anchor='middle'):
  self.items.append(f'<text x="{x}" y="{y}" text-anchor="{anchor}" font-family="Arial,Helvetica,sans-serif" font-size="{size}" font-weight="{700 if bold else 400}" fill="#172b4d">{escape(t)}</text>')
 def box(self,x,y,w,h,title,lines,kind='core'):
  colors={'core':('#edf4fa','#28547a'),'state':('#f3eafa','#744e9b'),'safe':('#fff0dd','#9d5b12'),'memory':('#eaf6ee','#226746')}
  fill,stroke=colors[kind];self.items.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="7" fill="{fill}" stroke="{stroke}" stroke-width="2"/>')
  self.text(x+w/2,y+31,title,21,True)
  for i,t in enumerate(lines):self.text(x+w/2,y+65+29*i,t,18)
 def arrow(self,d):self.items.append(f'<path d="{d}" stroke="#233f5a" stroke-width="2" fill="none" marker-end="url(#a)"/>')
 def save(self,name):(DEST/name).write_text('\n'.join(self.items+['</svg>'])+'\n')

def draw():
 f=Figure(650,'TMR-oriented CPU: single execution replica and recovery boundary')
 f.text(500,30,'Clock/reset, interrupts and development debug',20)
 f.text(500,62,'RV32IMC + Zicsr/Zifencei; machine mode; 32 GPRs',20,True)
 f.box(30,105,235,305,'Stage 1: IFU',['PC / redirect','Instruction fetch','16/32-bit alignment','Lite branch prediction'])
 f.box(300,105,390,305,'Stage 2: EXU',['Decode / dispatch / dependencies','32 GPRs and machine CSRs','ALU / branch / address generation','Iterative multiply and divide','OITF: two entries','Commit / write-back / trap'])
 f.box(725,105,245,305,'Memory interfaces',['LSU: one outstanding','BIU routing / handshake','ITCM: 64 KiB','DTCM: 64 KiB','Boot / PLIC / CLINT / MMIO'],'memory')
 f.arrow('M265 235H300');f.arrow('M690 235H725');f.arrow('M725 325H690')
 f.box(30,475,455,145,'Architectural observations',['Qualified RF / CSR / trap updates','Quiet, resume PC and restore strobes'],'state')
 f.box(515,475,455,145,'Recovery commands',['Quiesce; RF / CSR write; PC resume','Inputs inactive in single-core baseline'],'state')
 f.arrow('M445 410V475');f.arrow('M740 475V445H610V410')
 f.text(500,447,'Typed state/recovery boundary',19,True)
 f.save('cpu-baseline.svg')
 f=Figure(835,'TMR-oriented CPU: integrated execution, recovery and fail-safe architecture')
 f.text(500,28,'Common clock/reset, interrupts and qualified voted responses',20)
 for x,n in [(30,0),(350,1),(670,2)]:
  f.box(x,75,300,150,f'CPU replica {n}',['IFU / EXU / RF / CSR','Independent execution state'])
  f.arrow(f'M{x+150} 35V75');f.arrow(f'M{x+150} 225V250H300V280')
 f.box(30,280,580,165,'Qualified comparison and voting',['Execution / bus / RF / CSR / trap channels','Voted commands and architectural updates','Qualified pairwise differences'])
 f.box(650,280,320,165,'Protected shadow / restore',['Three state banks; voted restore','Drain / freeze / pipeline reset','16 CSR + 32 RF slots; resume'],'state')
 f.arrow('M610 335H650');f.arrow('M810 445V465H985V45H50V75')
 for x in [370,690]:f.arrow(f'M{x} 45V75')
 f.text(900,270,'Restore broadcast',18)
 f.box(30,515,300,155,'Interrupt control / SoC fabric',['3 x PLIC, voted: source 15','Software priority and claim','Shared: CLINT / boot / MMIO'])
 f.box(350,515,300,155,'Triplicated TCM paths',['3 x ITCM and 3 x DTCM','Controller / response voting','ITCM content scrub / reload'],'memory')
 f.box(670,515,300,175,'Retained safety supervisor',['Retain suspect; monitor other pair','Stored-state TMR / safe hold','ISOLATE / RESET / BOOT','Qualified ACK or LOCKED'],'safe')
 f.arrow('M180 445V515');f.arrow('M500 445V515');f.arrow('M610 428H985V560H970')
 f.arrow('M330 575H340V475H810V445')
 f.text(650,466,'Claim / recovery policy',18)
 f.box(30,720,940,85,'Bus isolation and retained GPIO override',[],'safe')
 f.text(500,780,'Safe outputs during isolation, operational reset and boot; release only after qualified ACK',18)
 f.arrow('M820 690V720');f.arrow('M500 670V720')
 f.save('cpu-tmr.svg')
 f=Figure(665,'Recovery controller and architectural-state restoration')
 f.box(30,45,250,115,'IDLE',['Voted execution; policy enabled'])
 f.box(375,45,250,115,'WAIT_CLAIM',['Recovery IRQ pending'])
 f.box(720,45,250,115,'RECOVER',['Drain and restore state'],'state')
 f.arrow('M280 95H375');f.text(325,73,'Deferred',17)
 f.arrow('M625 95H720');f.text(675,192,'Claim / watchdog',17)
 f.arrow('M155 160V215H845V160');f.text(430,207,'Immediate policy',17)
 f.box(30,265,940,215,'Protected-state sequencer',[],'state')
 steps=[('DRAIN',['Quiet / timeout']),('FREEZE',['Shadow capture off']),('PIPE RESET',['Reset execution']),('RF / CSR',['Parallel restore']),('PC RESUME',['Saved resume PC']),('COMPLETE',['Return to control'])]
 for n,(title,lines) in enumerate(steps):
  x=42+153*n;f.box(x,345,143,105,title,[], 'core');f.text(x+71.5,415,lines[0],14)
  if n<5:f.arrow(f'M{x+143} 393H{x+153}')
 f.arrow('M845 215V265')
 f.box(375,530,250,95,'COOLDOWN',['Qualified return to IDLE'])
 f.arrow('M500 480V530');f.arrow('M375 575H15V100H30')
 f.text(500,652,'RF: 32 slots; CSR: 16 slots in parallel. Fatal supervision can override ordinary recovery.',18)
 f.save('recovery-flow.svg')
 f=Figure(780,'Retained fail-safe supervisor: isolation, operational reset and boot release')
 f.box(370,45,260,140,'RUN',['Normal execution','Retain first suspect'],'safe')
 f.box(370,270,260,155,'ISOLATE',['Safe GPIO; block commands','Hold for two hfclk edges'],'safe')
 f.box(710,270,260,155,'RESET',['Safe GPIO; reset asserted','Hold for 16 hfclk edges'],'safe')
 f.box(710,520,260,155,'BOOT',['Safe GPIO; reset released','Qualified ACK + health','65,536-edge timeout'],'safe')
 f.box(30,520,260,155,'LOCKED',['Safe GPIO; reset held','External/AON reset required'],'safe')
 f.arrow('M500 185V270');f.text(500,231,'Trusted pair loses agreement',18)
 f.arrow('M630 345H710');f.text(670,325,'2 edges',17)
 f.arrow('M840 425V520');f.text(840,478,'16 edges',18)
 f.arrow('M710 595H290');f.text(500,578,'Boot timeout / disagreement',18)
 f.arrow('M710 550H665V115H630');f.text(660,218,'ACK',18)
 f.arrow('M160 520V115H370');f.text(170,475,'External reset',18,False,'start')
 f.text(500,732,'Retained storage: three banks + safe-hold latch. Shared next-state / clock / reset remain.',18)
 f.save('safety-flow.svg')
 # Preserve sampled trace data; change only publication labels/font sizes.
 root=Path(__file__).resolve().parents[2]
 for name in ['pi-outputs','f2-control-rf-single','f2-rf-double-gap8','f2-rf-double-gap8-zoom']:
  text=(root/'img/tmro-v1'/(name+'.svg')).read_text()
  text=text.replace('V1 measured control/recovery: f2-control-rf-single','Critical service and claim-triggered restoration')
  text=text.replace('V1 measured control/recovery: f2-rf-double-gap8','Second observable fault and safe operational reboot')
  text=text.replace('V1 observable fatal:','Observable fatal:')
  text=text.replace('font-size="12"','font-size="15"').replace('font-size="14"','font-size="18"').replace('font-size="16"','font-size="18"')
  (DEST/(name+'.svg')).write_text(text)
 print('Generated compact publication SVGs:',DEST)
if __name__=='__main__':draw()
