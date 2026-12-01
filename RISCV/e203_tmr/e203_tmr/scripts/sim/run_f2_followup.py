#!/usr/bin/env python3
"""Reproduce all six F-2 follow-up priorities; retain DUT FAIL outcomes.

A nonzero report exit means a measured DUT/host failure, not that subsequent
cases were skipped. No production RTL is changed by this runner.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
import shutil
import subprocess
import sys

ROOT=Path(__file__).resolve().parents[2]


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--work',type=Path,required=True)
    parser.add_argument('--jobs',type=int,default=3)
    parser.add_argument('--hardened',action='store_true')
    args=parser.parse_args()
    os.chdir(ROOT)
    work=args.work.resolve()
    if work.exists(): parser.error('Use a fresh work directory')
    if args.jobs<1: parser.error('--jobs must be positive')
    work.mkdir(parents=True)
    env=dict(os.environ)
    vivado=Path(env['XILINX_VIVADO'])
    env['PATH']=str(vivado/'bin')+os.pathsep+env['PATH']
    env.setdefault('RISCV_PREFIX',str(vivado.parent/'gnu/riscv/lin/bin/riscv64-unknown-elf-'))
    env.setdefault('LIBRARY_PATH','/usr/lib/x86_64-linux-gnu')
    images=work/'images';images.mkdir()
    build_env=dict(env,CRITICAL_IMAGE_DIR=str(images))
    subprocess.run(['bash','sw/fi_tests/build_critical_control.sh'],env=build_env,check=True)
    # Retain the exact SPI loader fixture used by the original follow-up run.
    shutil.copy2(ROOT/'sw/images/spi-loader.verilog',images/'spi-loader.verilog')
    with (work/'cpu-driver.log').open('w') as log:
        cpu_status=subprocess.run([sys.executable,'scripts/sim/run_cpu_arch.py','--groups','cpu','arch',
            '--jobs',str(args.jobs),'--dump','probes','--work',str(work/'cpu')],env=env,stdout=log,stderr=subprocess.STDOUT).returncode
    cpu_reports=list((work/'cpu').glob('*/validation.json'))
    if cpu_status or len(cpu_reports)!=1: raise SystemExit('CPU/arch rerun failed; inspect cpu-driver.log')
    cases=[line for line in (ROOT/'sim/cases.txt').read_text().splitlines()
           if line.startswith(('followup|','followup_spi|'))]
    def shard(index):
        subset=cases[index::args.jobs]
        if not subset:return 0
        case_file=work/f'cases-{index}.txt';case_file.write_text('\n'.join(subset)+'\n')
        with (work/f'driver-{index}.log').open('w') as log:
            return subprocess.run([str(vivado/'bin/vivado'),'-mode','batch','-nojournal','-nolog',
                '-source','scripts/sim/run_sim.tcl','-tclargs','-group','all','-cases',str(case_file),
                '-images',str(images),'-work',str(work/f'shard-{index}'),'-dump','probes'],env=env,
                stdout=log,stderr=subprocess.STDOUT).returncode
    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        statuses=list(pool.map(shard,range(args.jobs)))
    print('SoC shard process statuses (DUT failures are retained):',statuses,flush=True)
    tools=ROOT/'build/formal/tools/root/usr'
    sup=work/'supervisor';sup.mkdir()
    subprocess.run([str(tools/'bin/iverilog'),'-B',str(tools/'lib/x86_64-linux-gnu/ivl'),'-g2012',
        '-s','tb_supervisor_fault','-o',str(sup/'sim.vvp'),'rtl/redundancy_cell/safety_supervisor.sv',
        'tb/tb_supervisor_fault.sv'],env=env,check=True)
    for i in range(18):
        with (sup/f'case-{i}.log').open('w') as log:
            subprocess.run([str(tools/'bin/vvp'),str(sup/'sim.vvp'),f'+CASE={i}',f'+CSV={sup/f"case-{i}.csv"}'],
                env=env,stdout=log,stderr=subprocess.STDOUT,check=True)
    if args.hardened:
        subprocess.run([str(tools/'bin/iverilog'),'-B',str(tools/'lib/x86_64-linux-gnu/ivl'),'-g2012',
            '-s','tb_supervisor_sweep','-o',str(sup/'sweep.vvp'),'rtl/redundancy_cell/safety_supervisor.sv',
            'tb/tb_supervisor_sweep.sv'],env=env,check=True)
        with (sup/'sweep.log').open('w') as log:
            subprocess.run([str(tools/'bin/vvp'),str(sup/'sweep.vvp'),f'+CSV={sup/"sweep.csv"}'],
                env=env,stdout=log,stderr=subprocess.STDOUT,check=True)
    return subprocess.run([sys.executable,'scripts/sim/report_f2_followup.py','--work',str(work),
        '--cpu-work',str(cpu_reports[0].parent),'--supervisor-work',str(sup),'--images',str(images)]+(['--hardened'] if args.hardened else []),env=env).returncode


if __name__=='__main__':
    raise SystemExit(main())
