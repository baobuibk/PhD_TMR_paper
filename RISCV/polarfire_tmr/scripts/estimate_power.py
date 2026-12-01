#!/usr/bin/env python3
"""SmartPower estimate of the TMR and single-core Discovery builds from netlist activity.

Prerequisite (one build per variant, see build_discovery.py):
    build/power-tmr     --firmware boot_power.S
    build/power-single  --firmware boot_power.S --single
Stages: netlist -> sim (hours, one Questa licence) -> power -> report.
The simulation is zero-delay (no SDF), so glitch power is not captured.
"""
import argparse
import json
import re
import shutil
import subprocess
import time

from common import PORT, environment, hashes, tcl, tool_home

VARIANTS = ('tmr', 'single')
NOISE = 'Illegal address on port'  # vendor RAM model, emitted during boot; counted, not stored


def run(command, cwd, log, timeout, drop=None):
    dropped = 0
    with log.open('w') as out:
        process = subprocess.Popen(list(map(str, command)), cwd=cwd, env=environment(), text=True,
                                   errors='replace', stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        start = time.time()
        for line in process.stdout:
            if drop and drop in line:
                dropped += 1
            else:
                out.write(line)
                out.flush()
            if time.time() - start > timeout:
                process.kill()
                raise SystemExit(f'timeout after {timeout} s, see {log}')
        code = process.wait()
        if drop:
            out.write(f'RUNNER suppressed_warnings={dropped} rc={code}\n')
    return code


def libero(script, directory):
    code = run([tool_home()/'Designer/bin/libero', f'SCRIPT:{script}'], directory,
               directory/(script.stem + '.log'), 7200)
    if code:
        raise SystemExit(f'Libero failed ({code}), see {directory}')


def netlist_path(work):
    return work/'project/designer/discovery_tmr_top/discovery_tmr_top_ba.v'


def stage_netlist(source, work):
    shutil.rmtree(work, ignore_errors=True)
    work.mkdir(parents=True)
    shutil.copytree(source/'project', work/'project')
    script = work/'ba.tcl'
    script.write_text(f'open_project -file {tcl(work/"project/discovery_tmr.prjx")}\n'
                      'set_root -module {discovery_tmr_top::work}\n'
                      'run_tool -name {EXPORTSDF}\nclose_project\nexit\n')
    libero(script, work)
    if not netlist_path(work).exists():
        raise SystemExit('post-layout netlist was not exported')


def stage_sim(work, timeout):
    sim = work/'sim'
    shutil.rmtree(sim, ignore_errors=True)
    sim.mkdir()
    tools = tool_home()/'QuestaSim_Pro/bin'
    steps = [
        ([tools/'vlib', 'work'], 'vlib.log'),
        ([tools/'vlog', '-sv', '-timescale', '1ns/1ps', '-work', 'work',
          tool_home()/'Designer/lib/vlog/polarfire.v', netlist_path(work), PORT/'tb/tb_power.sv'], 'compile.log'),
    ]
    for command, log in steps:
        if run(command, sim, sim/log, 3600):
            raise SystemExit(f'failed, see {sim/log}')
    run([tools/'vsim', '-c', '-onfinish', 'exit', '-voptargs=+acc=npr', '+nospecify', '+notimingchecks',
         '-lib', 'work', 'tb_power', '-do', 'onerror {quit -code 2 -f}; run -all; quit -f'],
        sim, sim/'simulation.log', timeout, drop=NOISE)
    check_sim(work)


def check_sim(work):
    text = (work/'sim/simulation.log').read_text(errors='replace') if (work/'sim/simulation.log').stat().st_size < 1 << 28 else None
    if text is None:  # unfiltered legacy logs can be several GB
        with (work/'sim/simulation.log').open(errors='replace') as stream:
            text = ''.join(line for line in stream if NOISE not in line)
    match = re.search(r'TEST_PASS \[POWER\] window=(\d+) ns workload_led_toggles=(\d+)', text)
    if not match or 'TEST_FAIL' in text or not (work/'sim/activity.vcd').exists():
        raise SystemExit(f'activity simulation did not pass: {work}')
    return dict(window_ns=int(match[1]), led_toggles=int(match[2]))


def stage_power(work):
    check_sim(work)
    out = work/'smartpower'
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir()
    shutil.copytree(work/'project', out/'project')
    options = ('-powerunit {mW} -frequnit {MHz} -toggle {true} -rail_breakdown {true} -type_breakdown {true} '
               '-clock_breakdown {true} -opcond_summary {true} -style {Text} -clock_summary {true} '
               '-activity_summary {true} -enablerates_summary {true} -with_annotation_coverage {true} -max_pin {15}')
    report = lambda name: f'smartpower_report_power {options} {tcl(out/(name + ".txt"))}\n'
    script = out/'pw.tcl'
    script.write_text(report('vectorless') +
                      f'smartpower_import_vcd -file {tcl(work/"sim/activity.vcd")} -auto_detect_top_level_name {{TRUE}} '
                      '-with_vectorless TRUE -glitch_filtering auto\n' + report('vcd'))
    top = out/'run.tcl'
    top.write_text(f'open_project -file {tcl(out/"project/discovery_tmr.prjx")}\n'
                   'set_root -module {discovery_tmr_top::work}\n'
                   f'run_tool -name {{VERIFYPOWER}} -script {tcl(script)}\nclose_project\nexit\n')
    libero(top, out)
    log = (out/'run.log').read_text(errors='replace')
    if not (out/'vcd.txt').exists() or 'Annotated Pins' not in log:
        raise SystemExit(f'VCD import or report failed, see {out/"run.log"}')


def table(text, title):
    """Return {row name: first numeric column} of the text table following `title`."""
    block = text.split('\n' + title, 1)[1]
    rows, started = {}, False
    for line in block.splitlines()[1:]:
        if line.startswith('+'):
            started = True
            continue
        if not line.startswith('|'):
            if started:
                break
            continue
        cells = [c.strip() for c in line.strip('|').split('|')]
        try:
            rows[cells[0]] = float(cells[1])
        except (ValueError, IndexError):
            pass
    return rows


def power_of(path):
    text = path.read_text(errors='replace')
    return dict(summary_mw=table(text, 'Power Summary'), by_type_mw=table(text, 'Breakdown by Type'),
                by_rail_mw=table(text, 'Breakdown by Rail'), by_clock_mw=table(text, 'Breakdown by Clock'))


def resources(source):
    text = next((source/'project/designer/discovery_tmr_top').glob('*compile_netlist_resources.rpt')).read_text()
    found = {}
    for name in ('4LUT', 'DFF', 'uSRAM', 'LSRAM'):
        match = re.search(rf'^\|\s*{name}\s*\|\s*(\d+)\s*\|', text, re.M)
        found[name] = int(match[1]) if match else None
    return found


def stage_report(build, work, destination):
    result = dict(method='SmartPower, typical process, 25 C, VCD from zero-delay post-layout netlist simulation; '
                         'estimate, not a board measurement', variants={})
    for variant in VARIANTS:
        directory, source = work/variant, build/f'power-{variant}'
        log = (directory/'smartpower/run.log').read_text(errors='replace')
        annotated = re.search(r'Percentage of Annotated Pins:\s*([\d.]+)', log)
        zero = re.search(r'Percentage of Pins with Zero Frequency:\s*([\d.]+)', log)
        manifest = json.loads((source/'manifest.json').read_text())
        result['variants'][variant] = dict(
            activity=check_sim(directory), annotated_pins_percent=float(annotated[1]),
            zero_frequency_pins_percent=float(zero[1]) if zero else None,
            vcd=power_of(directory/'smartpower/vcd.txt'), vectorless=power_of(directory/'smartpower/vectorless.txt'),
            resources=resources(source), single_core=manifest['single_core'], firmware=manifest['firmware'],
            sha256=hashes([netlist_path(directory), source/'manifest.json']))
    result['testbench_sha256'] = hashes([PORT/'tb/tb_power.sv', PORT/'sw/discovery/boot_power.S'])
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_text(json.dumps(result, indent=2).replace(str(PORT.parents[1]) + '/', '') + '\n')
    for variant, data in result['variants'].items():
        print(variant, data['vcd']['summary_mw'], data['vcd']['by_type_mw'])
    print('written', destination)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('stage', choices=('netlist', 'sim', 'power', 'report'))
    parser.add_argument('--variant', choices=VARIANTS, help='required except for report')
    parser.add_argument('--build', default=PORT/'build', type=lambda p: PORT/p)
    parser.add_argument('--work', default=PORT/'build/power-flow', type=lambda p: PORT/p)
    parser.add_argument('--timeout', type=int, default=43000, help='simulation limit in seconds')
    parser.add_argument('--output', default=PORT.parents[1]/'docs/data/power/smartpower.json', type=lambda p: PORT/p)
    args = parser.parse_args()
    if args.stage == 'report':
        return stage_report(args.build, args.work, args.output)
    if not args.variant:
        parser.error('--variant is required')
    work = args.work/args.variant
    if args.stage == 'netlist':
        stage_netlist(args.build/f'power-{args.variant}', work)
    elif args.stage == 'sim':
        stage_sim(work, args.timeout)
    else:
        stage_power(work)


if __name__ == '__main__':
    main()
