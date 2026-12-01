#!/usr/bin/env python3
"""Build an RV64 Linux userspace deployment bundle; never programs the board."""
import argparse,hashlib,json,shutil,struct,subprocess,tarfile
from pathlib import Path
from common import PORT,hashes

def main():
 p=argparse.ArgumentParser(description=__doc__)
 p.add_argument('--cc',required=True,type=Path)
 p.add_argument('--sysroot',type=Path)
 p.add_argument('--image',required=True,type=Path,help='Raw RV32 binary linked at 0x80000000')
 p.add_argument('--work',required=True,type=Path)
 p.add_argument('--hardware-manifest',type=Path)
 a=p.parse_args();w=a.work.resolve()
 if w.exists():p.error('Use a fresh --work')
 if not 0<a.image.stat().st_size<=65536:p.error('Firmware must fit ITCM')
 w.mkdir(parents=True);dest=w/'tmro';dest.mkdir()
 cmd=[str(a.cc.resolve()),'-O2','-Wall','-Wextra','-Werror','-std=c11','-march=rv64gc','-mabi=lp64d','-static']
 if a.sysroot:cmd+=['--sysroot='+str(a.sysroot.resolve())]
 cmd+=[str(PORT/'linux/tmro_collect.c'),'-o',str(dest/'tmro_collect')]
 with (w/'compiler.log').open('w') as log:subprocess.run(cmd,check=True,stdout=log,stderr=subprocess.STDOUT)
 workload_cmd=cmd[:-3]+[str(PORT/'linux/mss_cache_workload.c'),'-o',str(dest/'mss_cache_workload')]
 subprocess.run(workload_cmd,check=True,capture_output=True)
 elf=(dest/'tmro_collect').read_bytes()
 if elf[:6]!=b'\x7fELF\x02\x01' or struct.unpack_from('<H',elf,18)[0]!=243:raise ValueError('Collector is not little-endian RV64 ELF')
 copy_inputs=[]
 for src in ['linux/run_campaign.py','linux/mss_ecc_campaign.py','linux/mss_cache_workload.c','linux/pi-plan.example.json','linux/csr-plan.example.json','linux/tmro_uio.c','linux/tmro-lab.dts','host/analyze_events.py']:
  copy_inputs.append(PORT/src);shutil.copy2(PORT/src,dest/Path(src).name)
 shutil.copy2(a.image,dest/'critical-control.bin')
 subprocess.run(['dtc','-@','-I','dts','-O','dtb',str(dest/'tmro-lab.dts'),'-o',str(dest/'tmro-lab.dtbo')],check=True,capture_output=True)
 (dest/'Makefile').write_text('obj-m += tmro_uio.o\n')
 if a.hardware_manifest:shutil.copy2(a.hardware_manifest,dest/'hardware-manifest.json')
 (dest/'README.txt').write_text('Install this directory at /opt/tmro on MSS Linux.\n'
  'Build tmro_uio.ko against the exact board kernel; the bundle does not contain a prebuilt module.\n'
  'Apply the DT node/overlay through the BSP boot flow and load that matching module.\n'
  'Select the UIO device named tmro-fi; ensure FIC3 is initialized before accessing it.\n'
  'Create /data/tmro on the mounted persistent filesystem.\n'
  'python3 /opt/tmro/run_campaign.py --collector /opt/tmro/tmro_collect '
  '--verifier /opt/tmro/analyze_events.py --plan /opt/tmro/pi-plan.example.json '
  '--uio /dev/uioN --out /data/tmro/campaign-001\n'
  'Use --hardware-manifest for the actual programmed build and preserve its programming-file hash.\n'
  'This bundle is not HSS, a Linux image, DTB for the entire board, or an FPGA programming job.\n')
 manifest={str(f.relative_to(dest)):hashlib.sha256(f.read_bytes()).hexdigest() for f in dest.iterdir() if f.is_file()}
 (dest/'bundle-sha256.json').write_text(json.dumps(manifest,indent=2)+'\n')
 archive=w/'tmro-linux.tar.gz'
 with tarfile.open(archive,'w:gz') as tf:tf.add(dest,arcname='tmro')
 (w/'result.json').write_text(json.dumps(dict(passed=True,rv64_linux_elf=True,board_executed=False,command=cmd,
  source_sha256=hashes([PORT/'linux/tmro_collect.c',PORT/'linux/mss_cache_workload.c',a.image,Path(__file__),*copy_inputs]),
  artifact_sha256=hashes([archive,dest/'tmro_collect',dest/'tmro-lab.dtbo'])),indent=2)+'\n')
 print('PASS',archive)

if __name__=='__main__':main()
