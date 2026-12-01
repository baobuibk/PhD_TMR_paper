#!/usr/bin/env python3
"""Build reproducible G5 kernels and independent output signatures."""
import hashlib,json,os,shutil,subprocess,zlib
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
OUT=Path(os.environ.get('G5_BUILD_DIR',str(ROOT/'build/g5'))); IMG=OUT/'images'; SRC=ROOT/'sw/benchmarks'
NAMES=['crc','fir','matrix','sort','copy','periodic']
def build():
 IMG.mkdir(parents=True,exist_ok=True)
 prefix=os.environ.get('RISCV_PREFIX','riscv64-unknown-elf-')
 flags=['-march='+os.environ.get('RISCV_MARCH','rv32imac_zicsr_zifencei'),'-mabi=ilp32','-O2','-ffreestanding','-fno-builtin','-msmall-data-limit=0','-nostdlib','-nostartfiles','-mno-relax','-Wl,--build-id=none','-T'+str(SRC/'link.ld')]
 inp=[(i*37+11)&255 for i in range(128)]
 refs=[[zlib.crc32(bytes(inp))]*4,[sum(inp[j+k]*(k+1) for k in range(8)) for j in range(64)], [sum(inp[i*8+k]*inp[64+k*8+j] for k in range(8)) for i in range(8) for j in range(8)], sorted(inp[:64]), inp, [zlib.crc32(bytes(inp[:32]))]*4]
 records=[]
 for kind,name in enumerate(NAMES+['coremark']):
  elf=OUT/(name+'.elf'); image=IMG/('bench-'+name)
  if name=='coremark':
   cm=ROOT/'sw/coremark'; provenance=json.loads((cm/'source-manifest.json').read_text())
   for n,h in provenance['files'].items():assert hashlib.sha256((cm/n).read_bytes()).hexdigest()==h
   cmd=[prefix+'gcc',*flags,'-DITERATIONS=1','-DTOTAL_DATA_SIZE=2000','-I'+str(SRC/'coremark_port'),'-I'+str(cm),str(SRC/'start.S'),str(SRC/'coremark_port/core_portme.c'),*[str(cm/n) for n in ['core_main.c','core_list_join.c','core_matrix.c','core_state.c','core_util.c']],'-lgcc','-o',str(elf)]
  else:
   cmd=[prefix+'gcc',*flags,'-DKIND='+str(kind),str(SRC/'start.S'),str(SRC/'kernels.c'),'-o',str(elf)]
  subprocess.run(cmd,check=True,stdout=subprocess.PIPE,stderr=subprocess.PIPE)
  syms={l.split()[2]:int(l.split()[0],16) for l in subprocess.check_output([prefix+'nm','--defined-only',str(elf)],text=True).splitlines() if len(l.split())==3}
  assert syms['_start']==0x80000000
  subprocess.run([prefix+'objcopy','-O','verilog','--change-addresses=-0x80000000',str(elf),str(image)+'.riscv.verilog'],check=True)
  (Path(str(image)+'.dump')).write_text(subprocess.check_output([prefix+'objdump','-d',str(elf)],text=True))
  Path(str(image)+'.tohost').write_text(f"{syms['write_tohost']:08x}\n")
  Path(str(image)+'.signature').write_text(f"{syms['begin_signature']:08x} {syms['end_signature']:08x}\n")
  ref=[0xe714,0x1fd7,0x8e3a,0xe9f5] if name=='coremark' else refs[kind]+[0]*(128-len(refs[kind]))
  Path(str(image)+'.reference').write_text(''.join(f'{w:08x}\n' for w in ref))
  records.append({'name':name,'image':'bench-'+name,'symbols':syms,'command':cmd,'image_sha256':hashlib.sha256(Path(str(image)+'.riscv.verilog').read_bytes()).hexdigest()})
 (OUT/'build-manifest.json').write_text(json.dumps({'gcc':subprocess.check_output([prefix+'gcc','--version'],text=True).splitlines()[0],'tests':records,'source_sha256':{p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in SRC.glob('*') if p.is_file()}},indent=2)+'\n')
 cases=[]
 for r in records:
  n=r['name'];sym=r['symbols'];base=f"+BENCH +BENCH_START={sym['bench_begin']:08x} +BENCH_END={sym['bench_end']:08x} +FRAME_START={sym['frame_begin']:08x} +FRAME_END={sym['frame_end']:08x} +TB_TIMEOUT_NS=10000000"
  for label,mode,scrub in [('single',0,0),('tmr',1,0),('scrub',1,1),('irq-clean',2,0),('watchdog-clean',3,0)]:
   if n=='coremark' and label not in ('single','tmr'):continue
   cases.append(f"bench|{n}-{label}|{r['image']}|{base} +BENCH_MODE={mode} +BENCH_SCRUB={scrub}")
  if n=='coremark':continue
  for label,mode in [('immediate',1),('irq',2),('watchdog',3)]:
   for core in range(3):
    for delay in ([64,4000,8000] if n=='periodic' else [64,128,256]):
     cases.append(f"bench|{n}-{label}-c{core}-t{delay}|{r['image']}|{base} +BENCH_MODE={mode} +BENCH_EXPECT=1 +FI_TARGET=pcout +FI_CORE={core} +FI_BIT=3 +FI_ARM=bench +FI_TIME={delay}")
 (OUT/'cases.txt').write_text('\n'.join(cases)+'\n')
 print(f'Built {len(records)} kernels, {len(cases)} benchmark cases: {OUT}')
if __name__=='__main__':build()
