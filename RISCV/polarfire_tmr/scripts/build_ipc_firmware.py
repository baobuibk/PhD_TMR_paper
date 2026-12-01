#!/usr/bin/env python3
"""Build the deterministic RV32 IPC service; keep outputs in a fresh build/ dir."""
import argparse,json,os,subprocess
from pathlib import Path
from common import PORT,hashes
p=argparse.ArgumentParser(description=__doc__)
p.add_argument('--prefix',default=os.environ.get('RISCV_PREFIX','riscv64-unknown-elf-'))
p.add_argument('--work',type=Path,required=True);a=p.parse_args();w=a.work.resolve();w.mkdir(parents=True,exist_ok=False)
cmd=[a.prefix+'gcc','-march=rv32imc_zicsr_zifencei','-mabi=ilp32','-Os','-ffreestanding','-fno-builtin','-fno-pic','-ffixed-s5','-ffixed-s6','-ffixed-s8','-ffixed-s9','-ffixed-s10','-msmall-data-limit=0','-nostdlib','-nostartfiles','-Wall','-Wextra','-Werror','-I'+str(PORT/'include'),'-Wl,-T,'+str(PORT/'sw/ipc.ld'),'-Wl,--build-id=none',str(PORT/'sw/ipc_start.S'),str(PORT/'sw/ipc_service.c'),'-o',str(w/'ipc.elf')]
subprocess.run(cmd,check=True)
symbols=subprocess.check_output([a.prefix+'nm','-n',w/'ipc.elf'],text=True)
assert any(line.split()==['80000000','T','_start'] for line in symbols.splitlines()),'Incorrect reset entry'
subprocess.run([a.prefix+'objcopy','-O','binary',w/'ipc.elf',w/'ipc.bin'],check=True)
b=(w/'ipc.bin').read_bytes();assert 0<len(b)<=65536;b+=bytes((-len(b))%4)
(w/'ipc.hex').write_text(''.join(f'{int.from_bytes(b[i:i+4],"little"):08x}\n' for i in range(0,len(b),4)))
(w/'manifest.json').write_text(json.dumps(dict(command=cmd,bytes=len(b),source_sha256=hashes([PORT/'include/tmro_ipc_protocol.h',PORT/'sw/ipc_start.S',PORT/'sw/ipc_service.c',PORT/'sw/ipc.ld',Path(__file__)]),image_sha256=hashes([w/'ipc.bin',w/'ipc.hex'])),indent=2)+'\n')
print('Built',w)
