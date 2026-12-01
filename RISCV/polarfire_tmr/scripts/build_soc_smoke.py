#!/usr/bin/env python3
"""Build the F-5 open-peripheral SoC firmware; source and tool hashes retained."""
import argparse,json,subprocess
from pathlib import Path
from common import SOURCE,hashes
p=argparse.ArgumentParser();p.add_argument('--work',type=Path,required=True);p.add_argument('--prefix',default='riscv64-unknown-elf-');p.add_argument('--variant',choices=['a','b','uart2'],default='a');a=p.parse_args()
w=a.work.resolve();w.mkdir(parents=True,exist_ok=False)
src=SOURCE/'sw/soc/peripheral_smoke.S';link=SOURCE/'sw/riscv-tests/env/p/link.ld';elf=w/'soc-peripheral-smoke.elf'
subprocess.run([a.prefix+'gcc','-march=rv32imc_zicsr_zifencei','-mabi=ilp32','-nostdlib','-nostartfiles','-mno-relax','-Wl,--build-id=none','-T',str(link),*(['-DSOC_BANK_B'] if a.variant=='b' else ['-DSOC_UART2'] if a.variant=='uart2' else []),str(src),'-o',str(elf)],check=True)
subprocess.run([a.prefix+'objcopy','-O','verilog','--change-addresses=-0x80000000',str(elf),str(w/'soc-peripheral-smoke.riscv.verilog')],check=True)
with (w/'firmware.dump').open('w') as f:subprocess.run([a.prefix+'objdump','-d',str(elf)],stdout=f,check=True)
subprocess.run(['python3',str(Path(__file__).with_name('prepare_lab_image.py')),'--input',str(w/'soc-peripheral-smoke.riscv.verilog'),'--out',str(w/'firmware.bin'),'--hex',str(w/'program.hex')],check=True)
(w/'manifest.json').write_text(json.dumps(dict(variant=a.variant,source_sha256=hashes([src,link,Path(__file__)]),compiler=subprocess.check_output([a.prefix+'gcc','--version'],text=True).splitlines()[0]),indent=2)+'\n')
