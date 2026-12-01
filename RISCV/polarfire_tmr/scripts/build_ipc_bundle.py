#!/usr/bin/env python3
"""Build a deployable RV64 Linux client + RV32 service package, without board programming."""
import argparse,json,hashlib,shutil,struct,subprocess,tarfile
from pathlib import Path
from common import PORT,hashes
p=argparse.ArgumentParser(description=__doc__);p.add_argument('--cc',type=Path,required=True);p.add_argument('--sysroot',type=Path);p.add_argument('--firmware',type=Path,required=True);p.add_argument('--work',type=Path,required=True)
a=p.parse_args();w=a.work.resolve();w.mkdir(parents=True,exist_ok=False);d=w/'tmro-ipc';d.mkdir()
if not 0<a.firmware.stat().st_size<=65536:raise ValueError('Raw firmware must fit ITCM')
cmd=[str(a.cc.resolve()),'-O2','-Wall','-Wextra','-Werror','-std=c11','-march=rv64gc','-mabi=lp64d','-static','-I'+str(PORT/'include')]
if a.sysroot:cmd+=['--sysroot='+str(a.sysroot.resolve())]
cmd+=[str(PORT/'linux/tmro_ipc_client.c'),'-o',str(d/'tmro_ipc_client')]
subprocess.run(cmd,check=True)
b=(d/'tmro_ipc_client').read_bytes();assert b[:6]==b'\x7fELF\x02\x01' and struct.unpack_from('<H',b,18)[0]==243
for source in ['linux/tmro_uio.c','linux/tmro-lab.dts','include/tmro_ipc_protocol.h']:shutil.copy2(PORT/source,d/Path(source).name)
shutil.copy2(a.firmware,d/'ipc.bin');(d/'Makefile').write_text('obj-m += tmro_uio.o\n')
subprocess.run(['dtc','-@','-I','dts','-O','dtb',d/'tmro-lab.dts','-o',d/'tmro-lab.dtbo'],check=True)
(d/'README.txt').write_text('Install at /opt/tmro-ipc on the MSS Linux filesystem.\nBuild tmro_uio.ko against the exact board kernel; apply both DT nodes through the matching BSP.\nSelect /dev/uioN named tmro-fi and /dev/uioM named tmro-ipc.\nExample: ./tmro_ipc_client --lab-uio /dev/uioN --firmware /opt/tmro-ipc/ipc.bin --uio /dev/uioM --op sum --data 1,2,3,4 --count 10\nEach client invocation explicitly starts a new session. Do not automatically replay timed-out commands.\nRequires the matching F-8 full-MSS FPGA image with FIC3 clock/reset initialized.\nCompilation is not evidence of board execution or timing closure.\n')
manifest={f.name:hashlib.sha256(f.read_bytes()).hexdigest() for f in d.iterdir() if f.is_file()}
(d/'sha256.json').write_text(json.dumps(manifest,indent=2)+'\n')
with tarfile.open(w/'tmro-ipc-linux.tar.gz','w:gz') as tf:tf.add(d,arcname='tmro-ipc')
(w/'results.json').write_text(json.dumps(dict(passed=True,rv64_linux_elf=True,board_executed=False,command=cmd,source_sha256=hashes([Path(__file__),PORT/'linux/tmro_ipc_client.c',PORT/'linux/tmro_uio.c',PORT/'linux/tmro-lab.dts',PORT/'include/tmro_ipc_protocol.h',a.firmware]),artifact_sha256=hashes([w/'tmro-ipc-linux.tar.gz',d/'tmro_ipc_client'])),indent=2)+'\n')
print('PASS',w/'tmro-ipc-linux.tar.gz')
