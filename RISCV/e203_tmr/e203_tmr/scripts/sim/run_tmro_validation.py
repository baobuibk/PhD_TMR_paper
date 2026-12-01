#!/usr/bin/env python3
"""V1 single/TMR regression and legacy controls in isolated XSim snapshots.

Firmware must first be built in --images. Ten positive RV32A tests are excluded
only from the V1 profile and replaced by cpu-tmro-profile (44 illegal encodings).
No published pre-V1 artifacts are overwritten.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[2]


def snapshot():
    paths=[]
    for folder in ['rtl','tb','filelist','constraints','scripts/sim','scripts/vivado',
                   'sw/cpu_tests','sw/isa_tests','sw/arch_tests','sw/benchmarks','sw/fi_tests','sw/spi_loader']:
        paths += [p for p in (ROOT/folder).rglob('*') if p.is_file() and '__pycache__' not in p.parts]
    return {str(p.relative_to(ROOT)):hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(paths)}


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--work',type=Path,required=True)
    parser.add_argument('--images',type=Path,default=ROOT/'build/tmro-v1/images')
    parser.add_argument('--legacy-images',type=Path,default=ROOT/'build/isa/images',
                        help='Separate A-enabled positive test images')
    parser.add_argument('--jobs',type=int,default=3,help='shards per single/TMR group')
    parser.add_argument('--define',action='append',default=[],help='extra Verilog macro, e.g. E203_PLIC_SINGLE')
    args=parser.parse_args()
    os.chdir(ROOT)
    work=args.work.resolve();images=args.images.resolve()
    if work.exists():parser.error('Use fresh --work directory')
    if args.jobs<1:parser.error('--jobs must be positive')
    work.mkdir(parents=True)
    rows=[l.split('|') for l in (ROOT/'sim/cases.txt').read_text().splitlines() if l and not l.startswith('#')]
    supported={'isa','cpu','arch','fi','spi','safety','followup','followup_spi'}
    atomic=[r for r in rows if r[2].startswith('rv32ua-p-')]
    tmr=[r for r in rows if r[0] in supported and r not in atomic]
    single=[r for r in tmr if r[0] in {'isa','cpu','arch'}]
    # Controlled legacy tests use the archived positive atomic images and the
    # same rebuilt PI image used by V1 (no atomic instructions in that program).
    legacy=atomic+[r for r in rows if r[1] in {'f2-control-clean','f2-control-rf-single'}]
    legacy_images=work/'legacy-images';shutil.copytree(images,legacy_images)
    for r in atomic:
        for path in args.legacy_images.resolve().glob(r[2]+'.*'):shutil.copy2(path,legacy_images/path.name)
    jobs=[]
    for name,group,profile,mode,img in [('tmr',tmr,'tmro','tmr',images),('single',single,'tmro','single',images)]:
        for i in range(args.jobs):
            subset=group[i::args.jobs]
            if subset:jobs.append((f'{name}/shard-{i}',subset,profile,mode,img))
    jobs.append(('legacy/shard-0',legacy,'e203','tmr',legacy_images))
    for _,selected,_,_,img in jobs:
        for row in selected:
            if not (img/(row[2]+'.riscv.verilog')).is_file():raise RuntimeError(f'Missing image {row[2]}')
    provenance=dict(defines=args.define,source_sha256=snapshot(),captured='before simulations',images=str(images),
        excluded_v1_atomic=atomic,jobs=[dict(name=n,profile=p,core=m,cases=s,images=str(i)) for n,s,p,m,i in jobs])
    (work/'provenance.json').write_text(json.dumps(provenance,indent=2)+'\n')
    env=dict(os.environ,LIBRARY_PATH='/usr/lib/x86_64-linux-gnu')
    vivado=Path(env['XILINX_VIVADO'])/'bin/vivado'
    def run(job):
        name,selected,profile,mode,img=job
        directory=work/name;directory.mkdir(parents=True)
        cf=directory/'cases.txt';cf.write_text('\n'.join('|'.join(r) for r in selected)+'\n')
        with (directory/'driver.log').open('w') as log:
            rc=subprocess.run([str(vivado),'-mode','batch','-nojournal','-nolog','-source','scripts/sim/run_sim.tcl',
                '-tclargs','-cases',str(cf),'-profile',profile,'-core',mode,'-images',str(img),'-work',str(directory),
                '-dump','probes']+(['-define',*args.define] if args.define else []),env=env,stdout=log,stderr=subprocess.STDOUT).returncode
        print(name,'exit',rc,'cases',len(selected),flush=True)
        return dict(name=name,exit_code=rc)
    print('Run:',work,'V1 TMR:',len(tmr),'V1 single:',len(single),'legacy controls:',len(legacy),flush=True)
    # Finish every shard even if a DUT or tool failure occurs in another shard.
    with ThreadPoolExecutor(max_workers=args.jobs*2) as pool:statuses=list(pool.map(run,jobs))
    after=snapshot()
    changed=[name for name,h in provenance['source_sha256'].items() if after.get(name)!=h]
    result=dict(statuses=statuses,source_changed_during_run=changed)
    (work/'driver-result.json').write_text(json.dumps(result,indent=2)+'\n')
    return int(bool(changed) or any(r['exit_code'] for r in statuses))


if __name__=='__main__':
    raise SystemExit(main())
