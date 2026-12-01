#!/usr/bin/env python3
"""Render repository-native SVGs for the PolarFire architecture documentation."""
from html import escape
from pathlib import Path

OUT = Path(__file__).resolve().parents[3] / 'docs/img/polarfire-design'
OUT.mkdir(parents=True, exist_ok=True)

def canvas(width, height, title):
 return [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}" role="img" aria-label="{escape(title)}">',
 '<defs><marker id="a" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M0 0L10 5L0 10Z" fill="context-stroke"/></marker></defs>',
 '<style>text{font-family:Arial,sans-serif;fill:#17324d} .heading{font-weight:700;font-size:25px} .label{font-size:18px} .small{font-size:16px}</style>',
 '<rect width="100%" height="100%" fill="white"/>',f'<text x="30" y="39" class="heading">{escape(title)}</text>']

def box(s,x,y,w,h,lines,fill='#edf4fc',dash=False,size=18):
 s.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="12" fill="{fill}" stroke="#456783" stroke-width="1.6"'+(' stroke-dasharray="7 5"' if dash else '')+'/>')
 for i,line in enumerate(lines):
  yy=y+h/2-(len(lines)-1)*13+i*26+6
  s.append(f'<text x="{x+w/2}" y="{yy}" text-anchor="middle" font-size="{size}">{escape(line)}</text>')

def arrow(s,x1,y1,x2,y2,color='#456783',dash=False,both=False):
 s.append(f'<path d="M{x1} {y1}L{x2} {y2}" fill="none" stroke="{color}" stroke-width="2.2" marker-end="url(#a)"'+(' marker-start="url(#a)"' if both else '')+(' stroke-dasharray="7 5"' if dash else '')+'/>')

def save(s,name):
 (OUT/name).write_text('\n'.join(s+['</svg>'])+'\n')

s=canvas(1500,1110,'PolarFire SoC: Linux processing + TMR real-time control')
box(s,320,75,1150,985,[], '#f8fafc')
s.append('<text x="345" y="109" class="heading">MPFS095T / MPFS-DISCO-KIT</text>')
box(s,345,130,325,490,[], '#edf4fc')
s.append('<text x="365" y="162" class="label">Hard MSS / Linux domain</text>')
box(s,365,185,285,125,['U54 application processors','Linux + collector / UIO','Payload and data processing'])
box(s,365,340,285,105,['DDR / SD filesystem','MSS Ethernet / UART','Vendor reference platform'])
box(s,365,480,285,95,['FIC3 APB initiator','Lab: 0x40010000','IPC: 0x40011000'])
arrow(s,507,310,507,340);arrow(s,507,445,507,480)
box(s,700,130,745,900,[], '#f0f8f4')
s.append('<text x="725" y="162" class="label">FPGA fabric / shared clock-reset infrastructure</text>')
box(s,725,185,695,225,[], '#e5f2ff')
s.append('<text x="745" y="217" class="label">Lab domain: retained across operational DUT reset</text>')
box(s,745,240,285,135,['APB router + toggle CDC','TCM loader + IPC mailbox','Hardware FI scheduler'])
box(s,1060,240,340,135,['64-bit DUT timestamp','256 x 32-byte event FIFO','Polling; lab IRQ not wired to MSS'])
arrow(s,1030,307,1060,307,both=True)
arrow(s,650,525,687,525);arrow(s,687,525,687,307);arrow(s,687,307,725,307)
box(s,725,465,695,340,[], '#fff')
s.append('<text x="745" y="498" class="label">Operational DUT: one RV32IMC logical hart</text>')
for x,i in [(745,0),(970,1),(1195,2)]:
 box(s,x,525,205,115,[f'Replica {i}: CPU + CSR','Local ITCM 64 KiB','DTCM 64 KiB + ECC'], '#edf7ed',size=16)
box(s,745,665,655,100,['Voting + protected shadow / restore + PLIC arbitration','Shared ICB/APB peripherals + DMA (single copies)'], '#edf7ed')
for x in [847,1072,1297]:arrow(s,x,640,x,665)
arrow(s,880,410,880,465,both=True)
s.append('<text x="895" y="443" class="small">Load / hold / inject / observe</text>')
box(s,725,820,695,40,['Current lab: GPIO sampled internally; external pad mapping pending'], '#fff4d9',size=16)
box(s,725,885,695,95,['Retained safety supervisor + protected safe latch','Override peripheral outputs; reset operational DUT; qualify boot release'], '#ffe8e8',size=17)
s.append('<path d="M1420 932H1433V785H1420" fill="none" stroke="#ba3f42" stroke-width="2.2" marker-end="url(#a)"/>')
s.append('<text x="745" y="1010" class="small">Main reset preserves supervisor, lab capture and MSS/Linux.</text>')
box(s,30,160,250,240,['Host PC','Analysis / verification','SSH / SCP over Ethernet','USB-Ethernet adapter','may be used on PC side'])
arrow(s,280,275,345,275,both=True)
box(s,30,485,250,190,['Build server','Libero / Synplify / Questa','RV32 bare-metal tools','RV64 Linux collector','Artifacts; no auto programming'], '#f4effb',size=16)
box(s,345,680,325,185,['Application partition','Linux: processing + storage','TMR: bare-metal control','Bounded queues + CRC / epoch','No shared DDR ring / RPMsg'], '#fff4d9',size=17)
box(s,345,895,325,105,['Hard MSS is outside TMR','Board boot, I/O and timing','require separate validation'], '#fff4d9',size=17)
s.append('<text x="30" y="1090" class="small">Functional boundaries shown; the drawing does not establish physical or temporal fault isolation.</text>')
save(s,'system.svg')

s=canvas(1280,650,'DTCM read path: SECDED in each replica, then majority voting')
for y,i in [(105,0),(245,1),(385,2)]:
 box(s,30,y,230,95,[f'DTCM replica {i}','32 data + 20 check bits'], '#edf4fc')
 box(s,305,y,220,95,['4 x SECDED (13,8)','Corrected data / CE / UE'], '#edf7ed',size=17)
 box(s,570,y,175,95,['DTCM controller','Read response + error'], '#edf4fc',size=16)
 arrow(s,260,y+47,305,y+47);arrow(s,525,y+47,570,y+47);arrow(s,745,y+47,795,y+47)
box(s,795,105,180,375,['TCM voter','Data + response','Majority read','CE/UE events','to memory status'], '#e5f2ff')
box(s,1030,245,220,95,['Logical LSU / loader','Corrected-voted data','or voted bus error'], '#edf7ed',size=16)
arrow(s,975,292,1030,292)
box(s,30,525,1220,95,['Normal store: broadcast data + byte mask; regenerate check bits for selected bytes in every replica.','Read correction does not repair stored bits; firmware rewrites a trusted word. Raw FI preserves check bits.'], '#fff4d9',size=17)
save(s,'dtcm-ecc.svg')
print(OUT)

s=canvas(1400,860,'F-8: application messages between MSS Linux and the voted TMR endpoint')
box(s,30,130,300,250,['Hard MSS / U54 Linux','Client + separate UIO device','0x40011000 / FIC3 APB','Polling; exclusive owner'], '#edf4fc',size=19)
box(s,1030,130,340,250,['Three RV32IMC replicas','Voted PPI / ICB / APB','CPU endpoint: 0x10012800','Firmware CRC + sequence checks'], '#edf7ed',size=18)
box(s,410,110,540,470,[], '#fff4d9')
box(s,435,155,490,130,['Linux -> TMR: 4-slot request queue','Private staging -> atomic PUSH','36-byte frame; 16-byte payload'], '#edf4fc',size=19)
box(s,435,320,490,130,['TMR -> Linux: 4-slot response queue','Head stable until qualified POP','Epoch + sequence + CRC-32'], '#edf7ed',size=19)
box(s,435,480,490,65,['Shared fabric storage/control, outside core TMR'], '#ffe8e8',size=17)
arrow(s,330,220,435,220);arrow(s,925,220,1030,220)
arrow(s,1030,385,925,385);arrow(s,435,385,330,385)
box(s,30,470,300,130,['Host-side toggle CDC','No cacheable shared DDR','ID / ABI / bounds checking'], '#edf4fc',size=18)
box(s,1030,470,340,130,['RX level -> shared PLIC source 16','Reference firmware polls','Normal messages do not HOLD CPU'], '#edf7ed',size=17)
box(s,210,660,980,130,['Core-only restoration: preserve queues and epoch','Operational reset: flush queues, increment epoch, require both sides to SYNC','Timeout/reset: no automatic replay; application reconciles uncertain command effects'], '#ffe8e8',size=19)
s.append('<text x="30" y="835" class="small">RTL + firmware verified on server; hard-MSS Linux and complete F-8 board timing remain unverified.</text>')
save(s,'ipc.svg')
