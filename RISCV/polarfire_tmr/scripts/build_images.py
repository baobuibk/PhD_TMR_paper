#!/usr/bin/env python3
"""Rebuild shared firmware and benchmarks into the PolarFire build tree."""
import argparse
import os
from pathlib import Path
import subprocess
import sys
from common import SOURCE

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--work',type=Path,required=True)
    p.add_argument('--prefix',default=os.environ.get('RISCV_PREFIX','riscv64-unknown-elf-'))
    a=p.parse_args();work=a.work.resolve()
    if work.exists():p.error('Use fresh --work')
    env=dict(os.environ,RISCV_PREFIX=a.prefix,RISCV_MARCH='rv32imc_zicsr_zifencei',G5_BUILD_DIR=str(work/'benchmarks'))
    subprocess.run([sys.executable,SOURCE/'scripts/sim/build_tmro_v1.py','--work',work/'firmware','--prefix',a.prefix],cwd=SOURCE,env=env,check=True)
    subprocess.run([sys.executable,SOURCE/'sw/benchmarks/build_benchmarks.py'],cwd=SOURCE,env=env,check=True)
    print('Firmware:',work/'firmware/images');print('Benchmarks:',work/'benchmarks')
if __name__=='__main__':main()
