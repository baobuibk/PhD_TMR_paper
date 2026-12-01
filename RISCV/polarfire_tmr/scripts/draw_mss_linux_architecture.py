#!/usr/bin/env python3
"""Render the implemented MSS-controlled laboratory and its reset boundaries."""
import html
from pathlib import Path
ROOT=Path(__file__).resolve().parents[3]
target=ROOT/'docs/img/mss-lab/linux-controlled-soc.svg'
parts=['''<svg xmlns="http://www.w3.org/2000/svg" width="1140" height="740" viewBox="0 0 1140 740">
<rect width="1140" height="740" fill="white"/>
<defs><marker id="a" markerWidth="8" markerHeight="8" refX="7" refY="4" orient="auto"><path d="M0 0L8 4L0 8" fill="#35536b"/></marker></defs>
<g font-family="DejaVu Sans,sans-serif" fill="#18334c">''']
def text(x,y,line,size=16):parts.append(f'<text x="{x}" y="{y}" font-size="{size}">{html.escape(line)}</text>')
def box(x,y,w,h,lines,color='#edf4fb'):
 parts.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="8" fill="{color}" stroke="#52718b" stroke-width="1.5"/>')
 for n,line in enumerate(lines):text(x+12,y+26+n*25,line)
def arrow(path):parts.append(f'<path d="{path}" fill="none" stroke="#35536b" stroke-width="2" marker-end="url(#a)"/>')
text(20,30,'Linux-controlled TMR SoC experiment platform',24)
box(20,60,245,105,['Host PC','SSH / SCP over Ethernet','Independent result analysis'])
box(320,60,345,105,['Hard MSS: U54 Linux + DDR / SD','Campaign manager + polling UIO','Firmware files / event files'],'#e4f3e9')
box(725,60,390,105,['FIC3 lab: 0x40010000 / IPC: 0x40011000','Clock-domain handshake to DUT','Other addresses → vendor peripherals'])
arrow('M265 110H320');arrow('M665 110H725')
parts.append('<rect x="20" y="200" width="1095" height="205" rx="10" fill="#fffaf0" stroke="#bb8a35" stroke-dasharray="6 4"/>')
text(35,226,'Laboratory domain: retained through operational DUT reset',20)
box(40,245,315,135,['Load / run controller','HOLD → QUIET → load → verify','Broadcast ITCM / DTCM access','ENTRY → LAUNCH; loader watchdog'],'#fff1d8')
box(390,245,320,135,['Cycle-based RF fault injector','0 / 1 / 2 faults; x1–x31 per core','Critical / recovery trigger + delay','ACK: pre, post, target, timestamp'],'#fff1d8')
box(745,245,350,135,['Retained event FIFO + 64-bit ticks','Critical / recovery / safe / reset','Overflow + dropped-event detection','Linux drains FIFO into filesystem'],'#fff1d8')
arrow('M920 165V235H195V245');arrow('M550 235V245');arrow('M920 235V245')
arrow('M710 304H745')
parts.append('<rect x="20" y="440" width="1095" height="205" rx="10" fill="#f7fbff" stroke="#52718b" stroke-dasharray="6 4"/>')
text(385,467,'DUT: bare-metal TMR control SoC',20)
box(40,490,315,125,['Triplicated ITCM / DTCM','Three independent CPU replicas','Voted execution + state recovery','Loader reads use majority voting'])
box(390,490,320,125,['PLIC + recovery controller','Software-configured task priorities','Deferred recovery / watchdog','Shared serial I/O, PWM and DMA'])
box(745,490,350,125,['Retained safety supervisor','Trusted-pair disagreement → isolate','Clamp outputs → reset DUT','Safe outputs until boot qualification'],'#fbe8e6')
arrow('M195 380V490');arrow('M550 380V425H260V490');arrow('M355 550H390');arrow('M710 550H745')
arrow('M1075 490V415H935V380')
text(20,681,'Experiment: load/readback → launch → READY → arm/trigger → capture → quiesce → signature/oracle',18)
text(20,712,'MSS and lab survive DUT reset. Global fabric reset clears lab state. FPGA/Linux board validation is separate.',16)
parts.append('</g></svg>');target.parent.mkdir(parents=True,exist_ok=True);target.write_text(''.join(parts))
print(target)
