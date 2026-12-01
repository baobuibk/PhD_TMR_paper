#!/usr/bin/env python3
"""Convert shared byte-addressed objcopy Verilog ITCM image into a Linux loader binary."""
import argparse,hashlib,json
from pathlib import Path

def main():
 p=argparse.ArgumentParser();p.add_argument('--input',type=Path,required=True);p.add_argument('--out',type=Path,required=True);p.add_argument('--hex',type=Path);a=p.parse_args()
 data=bytearray(65536);seen=set();address=None
 for token in a.input.read_text().split():
  if token.startswith('@'):address=int(token[1:],16);continue
  if address is None or not 0<=address<65536 or len(token)!=2 or address in seen:p.error('Expected unique byte-addressed ITCM offsets within 64 KiB')
  data[address]=int(token,16);seen.add(address);address+=1
 if not seen:p.error('Empty image')
 n=(max(seen)+4)&~3;data=data[:n];a.out.parent.mkdir(parents=True,exist_ok=True)
 with a.out.open('xb') as f:f.write(data)
 if a.hex:
  with a.hex.open('x') as f:f.write(''.join(f'{int.from_bytes(data[i:i+4],"little"):08x}\n' for i in range(0,len(data),4)))
 a.out.with_suffix(a.out.suffix+'.json').write_text(json.dumps(dict(input=str(a.input.resolve()),input_sha256=hashlib.sha256(a.input.read_bytes()).hexdigest(),binary_sha256=hashlib.sha256(data).hexdigest(),bytes=n,entry='0x80000000',format='little-endian RV32 ITCM; sparse gaps zero-filled'),indent=2)+'\n')
 print(n,'bytes',n//4,'words',a.out)
if __name__=='__main__':main()
