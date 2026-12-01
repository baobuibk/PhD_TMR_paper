#!/usr/bin/env python3
"""Build isolated RV32IMC images and separate RV32A legacy controls.

Run from the nested hardware project root. Existing output directories are
rejected so historical evidence and checked-in fixtures are preserved.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

ROOT=Path(__file__).resolve().parents[2]


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--work',type=Path,required=True)
    parser.add_argument('--prefix',default=os.environ.get('RISCV_PREFIX','riscv64-unknown-elf-'))
    args=parser.parse_args()
    os.chdir(ROOT)
    work=args.work.resolve()
    if work.exists(): parser.error('Use a fresh output directory')
    work.mkdir(parents=True);images=work/'images';images.mkdir()
    env=dict(os.environ,RISCV_PREFIX=args.prefix,RISCV_MARCH='rv32imc_zicsr_zifencei',
             FI_IMAGE_DIR=str(images),CRITICAL_IMAGE_DIR=str(images),SAFETY_IMAGE_DIR=str(images))
    commands=[]
    def run(name,command):
        print('BUILD',name,flush=True)
        commands.append(dict(name=name,command=command))
        with (work/(name+'.log')).open('w') as log:
            subprocess.run(command,env=env,stdout=log,stderr=subprocess.STDOUT,check=True)
    run('isa',[sys.executable,'sw/isa_tests/build_isa_tests.py','--group','all','--march',env['RISCV_MARCH'],
               '--prefix',args.prefix,'--out',str(work/'isa')])
    shutil.copytree(work/'isa/images',images,dirs_exist_ok=True)
    for name,script in [('fi','sw/fi_tests/build_fi_tests.sh'),('safety','sw/fi_tests/build_safety_tests.sh'),
                        ('critical','sw/fi_tests/build_critical_control.sh'),('spi','sw/spi_loader/build_spi_loader.sh')]:
        run(name,['bash',script])
    run('legacy-atomic',[sys.executable,'sw/isa_tests/build_isa_tests.py','--group','cpu','--only','rv32ua-p-*',
        '--march','rv32imac_zicsr_zifencei','--prefix',args.prefix,'--out',str(work/'legacy-atomic')])
    # Checked-in Monte Carlo prerequisite fixtures also belong to fresh regressions.
    for fixture in (ROOT/'sw/images').glob('mc-bench-*'):
        shutil.copy2(fixture,images/fixture.name)
    manifest=dict(march=env['RISCV_MARCH'],commands=commands,
                  images_sha256={p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(images.iterdir()) if p.is_file()})
    (work/'images-manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
    print('Built images:',images)
    print('Legacy RV32A controls:',work/'legacy-atomic/images')


if __name__=='__main__': main()
