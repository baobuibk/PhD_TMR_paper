#!/usr/bin/env python3
"""Block diagram of both SoC domains with a legend; implies no board qualification."""
import html
from pathlib import Path

out = Path(__file__).resolve().parents[2] / 'img/paper-access/heterogeneous-soc.svg'
W, H = 1200, 1015
INK = '#14283c'

# (fill, outline) per block class; the legend uses the same table.
STYLE = {
    'hard':   ('#cfe2f7', '#2b6199'),   # hard processor subsystem
    'tmr':    ('#c4e6c9', '#2f7a43'),   # triplicated
    'state':  ('#e3d4f3', '#6d4596'),   # triplicated storage, single logic
    'single': ('#e4e7ea', '#68737d'),   # single-copy fabric logic
    'vote':   ('#ffd9a8', '#b0620c'),   # voters and comparators
    'lab':    ('#fff3c4', '#9a7b06'),   # MSS-integrated build only
    'ext':    ('#ffffff', '#68737d'),   # off-chip
}

items = [
    f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}">'
    f'<rect width="100%" height="100%" fill="white"/><defs>'
    + ''.join(f'<marker id="{i}" markerWidth="9" markerHeight="9" refX="8" refY="4.5" '
              f'orient="auto-start-reverse" markerUnits="userSpaceOnUse"><path d="M0 0L9 4.5L0 9Z" fill="{c}"/></marker>'
              for i, c in (('a', INK), ('r', '#c02f1d')))
    + f'</defs><g font-family="Arial,Helvetica,sans-serif" fill="{INK}">'
]


def text(x, y, s, size=17, bold=False, anchor='middle', color=INK):
    items.append(f'<text x="{x}" y="{y}" font-size="{size}" font-weight="{700 if bold else 400}" '
                 f'text-anchor="{anchor}" fill="{color}">{html.escape(s)}</text>')


def rect(x, y, w, h, fill, stroke, dash=False, width=1.6, rx=6):
    d = ' stroke-dasharray="7 4"' if dash else ''
    items.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{rx}" fill="{fill}" '
                 f'stroke="{stroke}" stroke-width="{width}"{d}/>')


def box(x, y, w, h, kind, title, lines=(), size=17):
    """Block with a bold title and centred lines, vertically centred."""
    fill, stroke = STYLE[kind]
    rect(x, y, w, h, fill, stroke, dash=kind in ('lab', 'ext'))
    rows = [(title, True)] + [(line, False) for line in lines]
    top = y + h / 2 - (len(rows) - 1) * 10.5 + 6
    for i, (s, bold) in enumerate(rows):
        text(x + w / 2, top + 21 * i, s, size if bold else 16, bold)


def wire(path, both=False, red=False, dash=False):
    color, mark = ('#c02f1d', 'r') if red else (INK, 'a')
    extra = f' marker-start="url(#{mark})"' if both else ''
    if dash:
        extra += ' stroke-dasharray="7 4"'
    items.append(f'<path d="{path}" fill="none" stroke="{color}" stroke-width="2" '
                 f'marker-end="url(#{mark})"{extra}/>')


def bus(x, y, w, label):
    rect(x, y, w, 26, '#5b6673', '#3d4650', rx=4)
    text(x + w / 2, y + 18, label, 16, True, color='#ffffff')


# ---- off-chip devices -------------------------------------------------------
for x, w, name in ((22, 72, 'DDR'), (102, 100, 'Ethernet'), (210, 62, 'SD'), (280, 62, 'UART')):
    box(x, 12, w, 40, 'ext', name)
text(182, 76, 'to external host PC and storage', 15)

# ---- (a) high-performance domain --------------------------------------------
rect(10, 90, 344, 700, '#f4f8fd', '#2b6199', width=2.2, rx=10)
text(182, 118, '(a) High-performance domain', 19, True)
text(182, 140, 'Hard MSS, outside the TMR boundary', 15)
box(26, 158, 150, 70, 'hard', 'U54 cores', ['RV64, Linux'])
box(188, 158, 150, 70, 'hard', 'E51 core', ['monitor / boot'])
box(26, 244, 312, 48, 'hard', 'L2 cache and coherent switch')
box(26, 326, 150, 70, 'hard', 'DDR', ['controller'])
box(188, 326, 150, 70, 'hard', 'MSS I/O', ['Eth / SD / UART'])
box(26, 426, 312, 100, 'hard', 'Linux application software',
    ['payload data processing', 'campaign control and collector', 'mailbox client'])
box(26, 566, 312, 62, 'hard', 'FIC3 APB master', ['fabric interface controller'])
for x in (101, 263):
    wire(f'M{x} 228V244', both=True)
    wire(f'M{x} 292V326', both=True)
wire('M182 292V310H182V426', both=True)
wire('M182 526V566', both=True)
for x in (58, 152, 241, 311):
    wire(f'M{x} 52V90', both=True)

# ---- (c) fabric bridge ------------------------------------------------------
rect(370, 90, 176, 700, '#fffdf2', '#9a7b06', dash=True, width=2, rx=10)
text(458, 118, '(c) Bridge', 19, True)
text(458, 140, 'single-copy fabric', 15)
box(380, 566, 156, 62, 'lab', 'APB router', ['and CDC'])
box(380, 168, 156, 150, 'lab', 'Fault-injection', ['lab and loader', '0x4001_0000', 'RF / CSR / TCM', 'event FIFO'])
box(380, 366, 156, 128, 'lab', 'Mailbox', ['0x4001_1000', '2 x 4 frames', 'epoch / CRC'])
wire('M338 597H380', both=True)
wire('M400 566V520H376V250H380')
wire('M458 566V494')

# ---- (b) TMR safety domain --------------------------------------------------
rect(562, 12, 628, 778, '#f5fbf6', '#2f7a43', width=2.2, rx=10)
text(876, 40, '(b) TMR safety domain (fabric, RV32IMC bare metal)', 19, True)
for i, x in enumerate((578, 780, 982)):
    box(x, 56, 192, 62, 'tmr', f'E203 core {i}', ['IFU / EXU / RF / CSR'])
    box(x, 136, 192, 50, 'tmr', f'ITCM {i} + DTCM {i}', size=16)
    wire(f'M{x + 96} 118V136', both=True)
    wire(f'M{x + 96} 186V204', both=True)
box(578, 204, 394, 52, 'vote', 'Voters: bus, commit, CSR, memory')
box(982, 204, 192, 52, 'single', 'ITCM scrubber')
box(578, 282, 192, 92, 'state', 'Shadow state', ['PC, RF, 16 CSR', 'three banks'])
box(790, 282, 182, 92, 'single', 'Recovery', ['controller', '(HMR registers)'])
box(992, 282, 182, 92, 'tmr', 'PLIC x3', ['voted state', 'and outputs'])
wire('M674 256V282')
wire('M876 256V282')
wire('M790 328H770', red=True)          # restore command
wire('M992 312H972', red=True)          # claim
wire('M972 346H992', red=True)          # recovery request
# restored state back to all three replicas
items.append('<path d="M674 282V270H566V49H1078" fill="none" stroke="#c02f1d" stroke-width="2"/>')
for x in (674, 876, 1078):
    wire(f'M{x - 40} 49V56', red=True)
bus(578, 396, 596, 'ICB system bus with fail-safe kill')
wire('M778 256V396', both=True)
wire('M1083 374V396', both=True)
box(578, 442, 140, 70, 'single', 'ICB DMA')
box(728, 442, 140, 70, 'single', 'CLINT', ['timer / SW irq'])
box(878, 442, 140, 70, 'single', 'Boot ROM', ['QSPI boot'])
box(1028, 442, 146, 70, 'state', 'Safety', ['supervisor'])
for x in (648, 798, 948, 1101):
    wire(f'M{x} 422V442', both=True)
bus(578, 536, 596, 'Peripheral bus (APB)')
wire('M572 409H570V549H578', both=True)
for x, w, name, line in ((578, 92, 'UART', 'x3'), (678, 104, 'SPI', 'x2 + QSPI'), (790, 76, 'I2C', 'x2'),
                         (874, 130, 'Timer / PWM', '16 channels'), (1012, 162, 'GPIO A / B', '20 pins each')):
    box(x, 586, w, 62, 'single', name, [line])
    wire(f'M{x + w / 2} 562V586', both=True)
box(940, 682, 234, 52, 'single', 'Safe-value pad clamp')
wire('M1093 648V682')
wire('M1174 477H1182V708H1174', red=True)   # supervisor isolates outputs
text(876, 772, 'Buses and peripherals carry voted values and are not triplicated', 15)
# lab hooks and mailbox endpoint
wire('M536 190H556V162H578', dash=True)
wire('M536 430H556V523H640V536', both=True, dash=True)

# ---- off-chip devices of the safety domain ----------------------------------
box(578, 812, 340, 44, 'ext', 'QSPI flash, serial devices')
box(940, 812, 234, 44, 'ext', 'Sensors / actuators')
wire('M748 790V812', both=True, dash=True)
wire('M1057 734V812', dash=True)

# ---- legend -----------------------------------------------------------------
rect(10, 872, 1180, 134, '#ffffff', '#68737d', width=1.2)
text(26, 896, 'Legend', 17, True, 'start')


def key(x, y, kind, label):
    fill, stroke = STYLE[kind]
    rect(x, y - 15, 30, 20, fill, stroke, dash=kind in ('lab', 'ext'), rx=3)
    text(x + 40, y, label, 16, anchor='start')


key(26, 924, 'hard', 'Hard processor subsystem')
key(330, 924, 'tmr', 'Triplicated (TMR)')
key(590, 924, 'state', 'Triplicated storage, single logic')
key(920, 924, 'vote', 'Majority voter')
key(26, 954, 'single', 'Single-copy fabric logic')
key(330, 954, 'lab', 'MSS-integrated build only')
key(590, 954, 'ext', 'Off-chip device')
wire('M920 949H950', both=True)
text(960, 954, 'Data / bus', 16, anchor='start')
wire('M26 983H56', red=True)
text(66, 988, 'Recovery and fail-safe control', 16, anchor='start')
wire('M330 983H360', dash=True)
text(370, 988, 'Laboratory access or board-specific I/O', 16, anchor='start')
text(760, 988, 'Interrupt request wiring to the PLIC is omitted.', 16, anchor='start')

items.append('</g></svg>')
out.parent.mkdir(parents=True, exist_ok=True)
out.write_text(''.join(items))
print(out)
