#!/usr/bin/env python3
"""Generate the integrated safety architecture/FSM figures using editable SVG."""
import argparse
from pathlib import Path
from html import escape

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--hardened", action="store_true")
args = parser.parse_args()
DEST = Path(__file__).resolve().parents[5] / "docs/img" / ("f2-hardened" if args.hardened else "safety")
DEST.mkdir(parents=True, exist_ok=True)


class Drawing:
    def __init__(self, title, height):
        self.parts = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1200 {height}" role="img">',
                      f'<title>{escape(title)}</title>',
                      '<defs><marker id="arrow" markerWidth="8" markerHeight="8" refX="7" refY="4" orient="auto"><path d="M0 0 L8 4 L0 8Z" fill="#365c9b"/></marker></defs>',
                      '<rect width="100%" height="100%" fill="white"/>']
        self.text(600, 32, title, size=23, anchor="middle", bold=True)

    def text(self, x, y, text, size=16, anchor="start", bold=False):
        self.parts.append(f'<text x="{x}" y="{y}" font-family="Arial,Helvetica,sans-serif" font-size="{size}" text-anchor="{anchor}" fill="#172b4d" font-weight="{"bold" if bold else "normal"}">{escape(text)}</text>')

    def box(self, x, y, w, h, title, lines=(), color="#e9f0ff"):
        self.parts.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="9" fill="{color}" stroke="#486581" stroke-width="1.5"/>')
        self.text(x+w/2, y+29, title, 18, "middle", True)
        for index, line in enumerate(lines):
            self.text(x+16, y+57+index*25, line, 15)

    def arrow(self, path, label="", x=0, y=0):
        self.parts.append(f'<path d="{path}" fill="none" stroke="#365c9b" stroke-width="2" marker-end="url(#arrow)"/>')
        if label:
            self.text(x, y, label, 14)

    def save(self, name):
        (DEST/name).write_text("\n".join(self.parts+["</svg>"])+"\n")


d = Drawing("E203 TMR with protected supervisor storage (F-2H)" if args.hardened else "Integrated E203 TMR with retained fail-safe supervision (F-2)", 1030)
d.text(600, 59, "Implemented RTL: CPU, bus, PLIC, peripherals and debug reset together; AON and supervisor retained", 15, "middle")
d.box(30, 95, 705, 100, "Operational reset domain", ["Three E203 cores + triplicated TCM paths + shadow recovery", "Bus / PLIC / CLINT / peripherals / debug; AON bus CDC and queue flushed"], "#f0f4f8")
for i in range(3):
    d.box(40+i*230, 235, 200, 85, f"E203 core {i}", ["Pipeline / RF / CSR"], "#e6f4ea")
    d.arrow(f"M{140+i*230} 320 V365")
d.box(40, 365, 660, 105, "Qualified comparisons + majority voter", ["Pair differences: bit 0 = cores 0/1; bit 1 = 0/2; bit 2 = 1/2", "First consistent outlier is retained; remaining pair is monitored"], "#e6f4ea")
d.box(810, 95, 350, 190, "Protected retained supervisor" if args.hardened else "Retained safety supervisor", (["Ungated hfclk; external/AON reset", "FSM, suspect, timers, diagnostics: TMR", "Protected safe latch; qualified ACK", "Shared next-state logic / clock / reset", "HMR offsets: 0x34 / 0x38 / 0x3C"] if args.hardened else ["Clock: ungated internal hfclk", "Reset: external/AON corerst only", "Suspect / cause / fatal count retained", "Priority over PLIC recovery", "New HMR offsets: 0x34 / 0x38 / 0x3C"]), "#fff4df")
d.arrow("M700 400 H765 V170 H810", "Pair differences", 600, 347)
d.arrow("M810 120 H760 V80 H370 V95", "Operational reset request", 395, 79)
d.box(40, 545, 315, 125, "Existing HMR + PLIC", ["Single fault → priority IRQ 15", "Claim / watchdog → shadow restore", "Restore completion → new epoch"])
d.arrow("M180 470 V545", "Mismatch", 190, 509)
d.arrow("M355 605 H780 V225 H810", "Restore valid / done", 455, 590)
d.box(425, 545, 275, 125, "CPU command isolation", ["Gate valid and core ready", "8 ICB command paths", "No new CPU commands"])
d.arrow("M560 470 V545", "Voted commands", 570, 509)
d.arrow("M900 285 V515 H650 V545", "isolate", 910, 350)
d.box(425, 715, 275, 90, "TCM / bus / peripherals", ["Accepted work aborted by reset"], "#f0f4f8")
d.arrow("M560 670 V715")
d.box(810, 365, 350, 120, "Firmware boot acknowledgement", ["Write 0x53414645 to HMR + 0x34", "Accepted only in BOOT after", "8 healthy sampled cycles"])
d.arrow("M1020 365 V285", "Keyed ACK", 1030, 330)
d.box(810, 565, 350, 150, "Final pad override", ["GPIO A/B: parameterized value + OE", "Applied after peripheral/inspect mux", "QSPI: CS high, SCK low, DQ off", "QSPI released in BOOT for fetching"], "#fff4df")
d.arrow("M1100 285 V565", "safe / isolate", 1015, 541)
d.arrow("M700 760 H755 V675 H810", "Raw pad outputs", 590, 835)
d.arrow("M1010 715 V790", "Controlled external outputs", 910, 821)
d.box(30, 885, 1130, 115, "Safety boundary and boot contract", ["Demonstration default: GPIO driven low; board integration must set safe value/OE for each pin.", ("3 x 138 stored bits with majority feedback. Shared voter, next-state logic, clock and reset are not hardened." if args.hardened else "CPU-originated requests are isolated; supervisor is single-copy. Already accepted external effects are not undone."), ("Retained ITCM and flash reload tested. Operational reset retains supervisor/AON and does not erase RAM." if args.hardened else "Warm-reset tests boot from retained ITCM. Supervisor, AON and RAM contents are not reset/erased.")], "#fff4df")
d.save("architecture.svg")

d = Drawing("F-2H: voted FSM and protected safe hold" if args.hardened else "Integrated fail-safe/reset/boot state machine", 870)
d.box(35, 105, 480, 150, "RUN (0)", ["External/AON reset enters legacy normal operation", "First outlier: retain suspect, allow PLIC recovery", "Recovery done: clear suspect; 8-cycle settle", "Remaining pair differs / all-pairs ambiguity → fatal"])
d.box(700, 105, 460, 150, "ISOLATE (1): 2 hfclk cycles", ["GPIO forced safe; QSPI inactive", "CPU command valid / ready blocked", "Fatal cause and event count retained"], "#fff4df")
d.arrow("M515 180 H700", "Detected fatal", 540, 162)
d.box(700, 325, 460, 125, "RESET (2): 16 hfclk cycles", ["Request reset: CPU / bus / PLIC / peripherals / debug", "Reset catcher adds 20-edge release synchronization", "Retain AON / RAM; flush bus CDC / response queue"])
d.arrow("M930 255 V325")
d.box(700, 520, 460, 155, "BOOT (3)", ["Release operational reset and CPU command gate", "Keep GPIO safe; allow QSPI bootstrap traffic", "Firmware: scratch-RAM / mtvec check, then keyed ACK", "Require 8 healthy cycles before accepting ACK"])
d.arrow("M930 450 V520")
d.box(35, 520, 480, 155, "LOCKED (4)", ["Boot timeout (65,536 cycles), or boot disagreement", "Hold operational reset and safe outputs", "Do not repeatedly reset/release", "External/AON-originated reset is required to exit"], "#fff4df")
d.arrow("M700 610 H515", "Boot fails", 545, 594)
d.arrow("M1160 600 H1180 V82 H275 V105", "Valid boot ACK → RUN; retain diagnostic cause/count", 525, 77)
d.box(35, 730, 1125, 110, "Detection coverage", ["Monitor compares qualified outputs, not physical fault events; latent and common-mode faults can remain invisible.", "Comparison is suppressed during intentional shadow restoration and its settle interval.", ("Safe latch uses triplicated storage; clear only on qualified ACK. Storage repairs after one clock edge." if args.hardened else "After detection: safe outputs at the next sampled edge; isolation precedes operational reset.")], "#f0f4f8")
d.save("flow.svg")
