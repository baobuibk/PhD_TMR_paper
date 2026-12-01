#!/usr/bin/env python3
"""Vector architecture of F-7 state-injection mechanisms and evidence paths."""
import html
from pathlib import Path
out=Path(__file__).resolve().parents[3]/'docs/img/mss-lab/extended-state-fi.svg'
items=['''<svg xmlns="http://www.w3.org/2000/svg" width="1160" height="720" viewBox="0 0 1160 720"><rect width="100%" height="100%" fill="white"/><defs><marker id="a" markerWidth="8" markerHeight="8" refX="7" refY="4" orient="auto"><path d="M0 0L8 4L0 8" fill="#34556c"/></marker></defs><g font-family="DejaVu Sans,sans-serif" fill="#17334a">''']
def text(x,y,s,size=17):items.append(f'<text x="{x}" y="{y}" font-size="{size}">{html.escape(s)}</text>')
def box(x,y,w,h,lines,color):
 items.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="8" fill="{color}" stroke="#52718b" stroke-width="1.5"/>')
 for n,line in enumerate(lines):text(x+14,y+28+27*n,line)
def arrow(path):items.append(f'<path d="{path}" fill="none" stroke="#34556c" stroke-width="2" marker-end="url(#a)"/>')
text(20,32,'F-7: CPU state and memory fault injection',25)
box(20,65,720,90,['U54 Linux → FIC3 APB / CDC → laboratory controller','Domain + replica + object address + XOR mask + trigger / delay'],'#e6f3eb')
box(780,65,360,90,['Hard-MSS experiment controller','External PC debugger / BSP tool'],'#f1eaff')
box(20,210,340,235,['CSR: live storage mutation','16 implemented CSR addresses','Reject constant / reserved bits','Normal / trap / restore update first','Then XOR on selected replica','ACK: actual pre/post + error'],'#e9f2fc')
box(400,210,340,235,['ITCM / DTCM: quiesced RAM RMW','HOLD → drain → pause TCM','Selected replica, 32-bit word / lane','Read → XOR → write → verify','Mask 0: independent read-only probe','Busy prevents premature launch'],'#fff1d9')
box(780,210,360,235,['Hard U54: separate mechanisms','JTAG: halt → read/XOR/write','Forced readback → resume','L2: BSP ECC injection + workload','Counter evidence / checksum','No RTL hook inside hard CPU'],'#f1eaff')
arrow('M190 155V210');arrow('M570 155V210');arrow('M960 155V210')
box(20,500,720,115,['Retained laboratory FIFO: ACK, domain/target, pre/post, timestamp','DUT-clock evidence; survives operational DUT reset','Independent application oracle checks recovery, fail-safe and new boot job'],'#e6f3eb')
box(780,500,360,115,['Independent host / BSP reports','Debugger sequence uses host time','Requests and ECC events separated'],'#f1eaff')
arrow('M190 445V500');arrow('M570 445V500');arrow('M960 445V500')
text(20,665,'Fabric CSR/RAM paths are synthesizable instrumentation. RAM runtime injection without quiesce is not implemented.',16)
text(20,694,'Hard-MSS server tests exercise protocol/mocks; physical debugger and ECC board campaigns remain unexecuted.',16)
items.append('</g></svg>');out.parent.mkdir(parents=True,exist_ok=True);out.write_text(''.join(items));print(out)
