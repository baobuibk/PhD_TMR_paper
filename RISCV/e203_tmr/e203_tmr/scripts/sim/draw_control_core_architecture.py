#!/usr/bin/env python3
"""Editable SVG reference and implemented V1 architecture; never modifies or elaborates RTL."""
from html import escape
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[2]
DEST = ROOT.parents[2] / 'docs/img/control-core'
DEST.mkdir(parents=True, exist_ok=True)
BLUE = '#27628d'
PURPLE = '#7651a8'
ORANGE = '#ae641b'
GREEN = '#21765e'


class Drawing:
    def __init__(self, name, width, height, title, subtitle):
        self.name = name
        self.width = width
        self.height = height
        self.parts = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}" role="img" aria-labelledby="title desc">',
            f'<title id="title">{escape(title)}</title>', f'<desc id="desc">{escape(subtitle)}</desc>',
            '<defs>']
        for key, color in [('data', BLUE), ('recovery', PURPLE), ('safety', ORANGE), ('response', GREEN)]:
            self.parts.append(f'<marker id="{key}" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="8" markerHeight="8" orient="auto-start-reverse"><path d="M0 0 L10 5 L0 10 Z" fill="{color}"/></marker>')
        self.parts += ['</defs>', '<rect width="100%" height="100%" fill="#fff"/>']
        self.text(width/2, 36, title, 25, 'middle', True)
        self.text(width/2, 65, subtitle, 16, 'middle')

    def text(self, x, y, value, size=16, anchor='start', bold=False, color='#17324d'):
        self.parts.append(f'<text x="{x}" y="{y}" font-family="Arial,Helvetica,sans-serif" font-size="{size}" text-anchor="{anchor}" font-weight="{700 if bold else 400}" fill="{color}">{escape(value)}</text>')

    def box(self, x, y, w, h, title, lines=(), fill='#eaf2f8', stroke=BLUE, dashed=False, size=16):
        dash = ' stroke-dasharray="7 4"' if dashed else ''
        self.parts.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="9" fill="{fill}" stroke="{stroke}" stroke-width="1.7"{dash}/>')
        self.text(x+w/2, y+28, title, 18, 'middle', True)
        for i, line in enumerate(lines):
            self.text(x+14, y+54+23*i, line, size)

    def arrow(self, path, kind='data', label=None, x=0, y=0, dashed=False):
        color = {'data': BLUE, 'recovery': PURPLE, 'safety': ORANGE, 'response': GREEN}[kind]
        dash = ' stroke-dasharray="6 4"' if dashed else ''
        self.parts.append(f'<path d="{path}" fill="none" stroke="{color}" stroke-width="2"{dash}/>')
        # Explicit heads also render in SVG-to-PNG/PDF tools lacking marker support.
        tokens = re.findall(r'[MHV]|-?\d+(?:\.\d+)?', path)
        cx = cy = px = py = 0.0
        i = 0
        while i < len(tokens):
            command = tokens[i]
            px, py = cx, cy
            if command == 'M':
                cx, cy = float(tokens[i+1]), float(tokens[i+2])
                i += 3
            elif command == 'H':
                cx = float(tokens[i+1])
                i += 2
            elif command == 'V':
                cy = float(tokens[i+1])
                i += 2
            else:
                raise ValueError(f'Unsupported path: {path}')
        length = ((cx-px)**2 + (cy-py)**2)**0.5
        if length:
            ux, uy = (cx-px)/length, (cy-py)/length
            bx, by = cx-11*ux, cy-11*uy
            points = f'{cx},{cy} {bx-5*uy},{by+5*ux} {bx+5*uy},{by-5*ux}'
            self.parts.append(f'<polygon points="{points}" fill="{color}"/>')
        if label:
            self.text(x, y, label, 14, color=color)

    def save(self):
        (DEST/self.name).write_text('\n'.join(self.parts+['</svg>'])+'\n')


def core(proposed):
    d = Drawing('baseline-v1.svg' if proposed else 'e203-reference.svg', 1500, 1260,
        'TMR-oriented CPU V1: single-core baseline' if proposed else 'E203 reference: configured single-copy CPU datapath',
        'IMPLEMENTED V1 (E203-derived): RV32IMC + Zicsr + Zifencei, M-mode, 32 GPRs' if proposed else
        'REFERENCE: RV32IMAC, M-mode, 32 GPRs; NICE/FPU/cache/MMU absent in the reviewed configuration')
    d.box(35, 100, 1030, 90, 'Platform inputs / architectural control',
        ['Clock, reset, reset vector; synchronized external / timer / software interrupts'], fill='#f0f3f5')
    d.box(1110, 100, 350, 90, 'CPU debug: retained in V1' if proposed else 'CPU debug path',
        ['Debug IRQ / halt / step / CSR' if proposed else 'Debug IRQ / halt / step / CSR'], dashed=False)
    d.box(35, 220, 350, 725, 'Stage 1: IFU', fill='#f3f7fa')
    d.box(65, 285, 290, 100, 'PC selection / redirect', ['Reset, branch, trap, mret', 'Recovery resume PC'])
    d.box(65, 455, 290, 100, 'Instruction fetch', ['ICB request / response', 'Fetch state and instruction buffer'])
    d.box(65, 625, 290, 100, 'Alignment / early decode', ['16 / 32-bit instructions', 'Cross-word C instruction support'])
    d.box(65, 795, 290, 100, 'Lite branch prediction', ['Static branch rule; JAL/JALR', 'Register dependency checks'])
    d.box(430, 220, 635, 725, 'Stage 2: EXU (decode / execute / write-back)', fill='#f2f8f4', stroke=GREEN)
    d.box(460, 285, 575, 100, 'Decode / dispatch / dependency checks',
        ['RV32IMC; atomic instructions trap' if proposed else 'RV32IMAC, CSR, trap and privileged instructions',
         'Hazard checks and ALU / LSU / CSR selection'])
    d.box(460, 455, 260, 100, 'Integer register file', ['32 x 32-bit GPR view', 'x0 fixed to zero'])
    d.box(770, 455, 265, 100, 'Machine CSRs', ['Trap / IRQ / scratch state', 'Cycle / instret counters'])
    d.box(460, 625, 260, 100, 'ALU / branch / AGU', ['Integer / shifts / compare', 'Effective address calculation'])
    d.box(770, 625, 265, 100, 'Shared iterative M unit', ['Multiply + divide retained', 'ALU adder / handshake'])
    d.box(460, 795, 260, 100, 'OITF: 2 entries', ['Pending destination / PC', 'RAW / WAW checks'])
    d.box(770, 795, 265, 100, 'Write-back / commit / trap', ['Short + long-result handling', 'Branch / trap redirects'])
    d.box(1110, 240, 350, 110, 'ITCM controller + RAM', ['Instruction fetch; data / loader access', '64 KiB retained in V1' if proposed else '64 KiB in the reviewed configuration'])
    d.box(1110, 420, 350, 110, 'DTCM controller + RAM', ['Data / stack; no cache', '64 KiB retained in V1' if proposed else '64 KiB in the reviewed configuration'])
    d.box(1110, 600, 350, 110, 'LSU: one outstanding access', ['Load / store; response and error tracking', 'AMO / LR-SC removed in V1' if proposed else 'AMO / LR-SC enabled'])
    d.box(1110, 790, 350, 110, 'BIU / address decode', ['ICB ready-valid; response buffering', 'Keep boot and active MMIO routes'])
    d.box(1110, 985, 350, 110, 'Platform memory / MMIO', ['PLIC / CLINT / HMR / peripherals', 'Boot ROM / QSPI loader path'])
    d.arrow('M1460 145 H1480 V930 H1045 V850 H1035', label='debug controls', x=1210, y=930, dashed=False)
    d.arrow('M1065 145 H1085 V575 H900 V555', label='IRQ / reset control', x=875, y=598)
    d.arrow('M210 385 V455')
    d.arrow('M210 555 V625')
    d.arrow('M355 675 H405 V335 H460', label='instruction + PC', x=220, y=410)
    d.arrow('M210 725 V795')
    d.arrow('M65 845 H48 V335 H65', kind='response')
    d.arrow('M1110 295 H1090 V430 H370 V505 H355', kind='response', label='fetch response', x=385, y=421)
    d.arrow('M355 485 H390 V205 H1285 V240', label='fetch command', x=600, y=202)
    d.arrow('M590 385 V455')
    d.arrow('M900 385 V455')
    d.arrow('M590 555 V625')
    d.arrow('M720 675 H770', label='shared adder', x=723, y=608)
    d.arrow('M770 695 H720')
    d.arrow('M590 725 V795', label='pending / dependency metadata', x=460, y=780)
    d.arrow('M900 725 V795')
    d.arrow('M720 845 H770')
    d.arrow('M900 895 V925 H440 V505 H460', kind='response', label='RF write / CSR update', x=565, y=920)
    d.arrow('M1035 845 H1075 V270 H400 V335 H355', kind='response', label='flush / redirect', x=760, y=265)
    d.arrow('M720 700 H745 V750 H1090 V655 H1110', label='LSU dispatch', x=940, y=742)
    d.arrow('M1110 680 H1100 V770 H1020 V795', kind='response', label='load result / error', x=1107, y=760)
    d.arrow('M1285 600 V530', kind='data')
    d.arrow('M1310 530 V600', kind='response')
    d.arrow('M1285 710 V790')
    d.arrow('M1310 790 V710', kind='response')
    d.arrow('M1285 900 V985')
    d.arrow('M1310 985 V900', kind='response')
    if proposed:
        d.box(35, 985, 1030, 110, 'NEW: explicit architectural-state / quiesce / restore interface',
            ['Valid-qualified RF + CSR + trap updates; per-core quiet / resume information',
             'Restore RF / CSR writes and PC redirect; same interface used in baseline and TMR'],
            fill='#f2eafa', stroke=PURPLE)
        d.arrow('M900 895 V985', 'recovery')
        d.arrow('M35 1065 H25 V365 H65', 'recovery', label='restore / resume', x=55, y=971, dashed=True)
        d.box(35, 1140, 1425, 90, 'V1 boundary and standalone operation',
            ['Baseline uses one core and no TMR guarantee; recovery inputs inactive unless a test controller drives them.',
             'A removed; firmware rebuilt for IMC. OITF=1, blocking LSU, Zmmul-only and no predictor are V2 experiments.'],
            fill='#fff5e5', stroke=ORANGE)
    else:
        d.box(35, 985, 1030, 110, 'Existing E203-derived integration hooks',
            ['Reviewed RTL already exports HMR RF / CSR updates, quiet / resume and restore controls.',
             'V1 makes this contract explicit and reduces dependence on internal hierarchy.'], fill='#f0f3f5')
        d.box(35, 1140, 1425, 90, 'How to read this reference',
            ['Arrows group functional paths; blocks are not extra pipeline stages. Memory latency can span multiple cycles.',
             'This is the single-copy reference view. Existing F-2H TMR and supervisor are documented separately.'],
            fill='#fff5e5', stroke=ORANGE)
    d.save()


def tmr():
    d = Drawing('tmr-v1.svg', 1600, 1610, 'TMR-oriented CPU V1: integrated recovery and fail-safe',
        'IMPLEMENTED V1: three independent E203-derived replicas; PLIC recovery and F-2H supervision retained')
    d.box(40, 105, 1080, 95, 'Common inputs / execution epoch',
        ['Same logical hart, program, clock/reset; broadcast qualified IRQs and voted responses',
         'Operational reset: cores, recovery state, bus/PLIC/peripherals; RAM contents retained'], fill='#f0f3f5')
    d.box(1180, 105, 380, 195, 'Retained F-2H supervisor',
        ['Voted stored state + safe-hold latch', 'Retain first suspect; monitor other pair',
         'Fatal overrides PLIC priority', 'External/AON reset; ungated hfclk', 'Shared next-state/voter logic remains'],
        fill='#fff5e5', stroke=ORANGE, size=15)
    for i, x in enumerate([40, 420, 800]):
        d.box(x, 265, 340, 165, f'V1 core replica {i}',
            ['IFU / EXU / ALU / iterative M', '32 GPR + machine CSR state', 'Local LSU / BIU control state', 'Independent computation replica'],
            fill='#e9f5ee', stroke=GREEN)
        d.arrow(f'M{x+170} 200 V265')
        d.box(x, 460, 340, 90, 'Architectural / recovery ports',
            ['RF / CSR / trap updates; quiet', 'Restore writes / resume PC'], fill='#f2eafa', stroke=PURPLE)
        d.arrow(f'M{x+170} 430 V460')
        d.arrow(f'M{x+140} 550 V580 H285 V640')
        d.arrow(f'M{x+200} 550 V605 H850 V640', 'recovery')
    d.box(40, 640, 490, 130, 'Qualified vote / CPU command isolation',
        ['Address/data/control; gate CPU valid / ready', 'Vote before memory or MMIO side effects', 'Pair checks; preserve every active CPU path'])
    d.box(600, 640, 490, 130, 'Architectural-update vote / capture',
        ['Qualified RF, CSR and implicit trap updates', 'Preserve update timing / ordering semantics', 'Quiet and resume PC for recovery'],
        fill='#f2eafa', stroke=PURPLE)
    d.arrow('M1180 165 H1145 V90 H580 V105', 'safety', label='operational reset', x=650, y=85)
    d.box(1180, 660, 380, 210, 'HMR / recovery controller',
        ['Mode, IRQ pending, timeout, retract', 'Claim ID 15 starts restoration',
         'Drain -> freeze -> pipeline reset', 'Restore RF / CSR / resume PC',
         'Watchdog fallback; cleanup request', 'Quiet reports per replica are qualified'], fill='#f2eafa', stroke=PURPLE, size=15)
    d.arrow('M530 750 H545 V790 H1160 V690 H1180', label='mismatch / recovery request', x=1185, y=635)
    d.arrow('M600 700 H580 V630 H400', 'safety')
    d.box(600, 835, 490, 110, 'Triplicated architectural shadow state',
        ['Three RF/CSR shadow banks; voted restore data', '16 CSR restore slots; identity writes removed'],
        fill='#e9f5ee', stroke=GREEN)
    d.arrow('M850 770 V835', 'recovery')
    d.arrow('M1180 835 H1140 V890 H1090', 'recovery', label='capture / restore control', x=1185, y=900)
    d.arrow('M1090 860 H1155 V570 H210 V550', 'recovery', label='restore broadcast; handshake reports per core', x=640, y=565, dashed=True)
    d.arrow('M590 570 V550', 'recovery', dashed=True)
    d.arrow('M970 570 V550', 'recovery', dashed=True)
    d.arrow('M530 665 H555 V630 H400 V230 H1160 V315 H1280 V300', 'safety', label='qualified pair differences', x=600, y=223)
    d.box(40, 835, 490, 95, 'Voted TCM / loader request distribution',
        ['Fetch / data ports; boot-loader and scrub access', 'Preserve arbitration and error responses'])
    d.arrow('M285 770 V835')
    for i, x in enumerate([40, 210, 380]):
        d.box(x, 980, 150, 130, f'TCM copy {i}',
            ['ITCM controller', '+ instruction RAM', 'DTCM controller', '+ data RAM'],
            fill='#e9f5ee', stroke=GREEN, size=14)
        d.arrow(f'M285 930 V950 H{x+75} V980')
        d.arrow(f'M{x+75} 1110 V1140 H285 V1175', 'response')
    d.box(40, 1175, 490, 95, 'TCM response vote / compare / resync',
        ['Voted data, ready/error; repair disagreement', 'ITCM content scrub; DTCM observed on access'])
    d.arrow('M40 1220 H15 V150 H40', 'response', label='voted responses to common inputs', x=45, y=1288)
    d.box(600, 985, 490, 80, 'MMIO bridge / response tracking',
        ['Preserve backpressure and error responses'])
    d.arrow('M530 730 H550 V960 H850 V985')
    d.box(600, 1120, 490, 135, 'Shared PLIC / CLINT / HMR / APB',
        ['HMR IRQ 15; critical GPIO IRQ 16', 'Firmware programs priority / watchdog', 'Claim / complete; firmware boot ACK', 'GPIO / PWM / UART / QSPI peripherals'])
    d.arrow('M850 1065 V1120')
    d.arrow('M1180 715 H1125 V1160 H1090', label='HMR IRQ 15', x=1185, y=925)
    d.arrow('M1090 1205 H1140 V790 H1180', 'recovery', label='claim ID 15', x=1185, y=950)
    d.arrow('M600 1190 H575 V615 H1150 V210 H25 V175 H40', 'response', label='IRQs / MMIO responses to common inputs', x=600, y=1309)
    d.arrow('M1090 1150 H1170 V390 H1330 V300', 'recovery', label='keyed boot ACK', x=1185, y=410)
    d.box(1180, 1010, 380, 145, 'Final peripheral pad override',
        ['GPIO safe value + output enable', 'QSPI inactive in ISOLATE/RESET', 'GPIO held safe during BOOT', 'Qualified boot ACK releases GPIO'], fill='#fff5e5', stroke=ORANGE, size=15)
    d.arrow('M1090 1240 H1110 V1125 H1180')
    d.arrow('M1560 250 H1580 V1080 H1560', 'safety', label='safe hold', x=1465, y=980)
    d.arrow('M1430 300 V340 H1165 V625 H550 V700 H530', 'safety', label='isolation / reset control', x=1180, y=370)
    d.box(1180, 1230, 380, 80, 'External control outputs', ['Measured at physical GPIO/PWM pins'], fill='#f0f3f5')
    d.arrow('M1370 1155 V1230')
    d.box(40, 1360, 1520, 100, 'Recovery and fail-safe policy',
        ['Correctable mismatch -> continue voted service while recovery waits for claim or watchdog.',
         'Trusted pair loses agreement -> ISOLATE -> operational RESET -> BOOT with safe GPIO -> ACK / LOCKED.'],
        fill='#fff5e5', stroke=ORANGE)
    d.box(40, 1490, 1520, 85, 'Protection boundary',
        ['Green = replicated execution/storage; purple = implemented state / recovery contract; orange = safety path.',
         'Shared voters, bus, PLIC, clock/reset and next-state logic remain targets for further hardening and configuration FI.'],
        fill='#f0f3f5')
    d.save()


if __name__ == '__main__':
    core(False)
    core(True)
    tmr()
    print(f'Generated three architecture SVGs in {DEST}')
