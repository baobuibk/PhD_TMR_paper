#!/usr/bin/env python3
"""Fetch a completed MSS campaign through SSH/SCP and verify every file hash."""
import argparse,hashlib,json,re,subprocess
from pathlib import Path

def verify(root):
 expected=json.loads((root/'sha256.json').read_text())
 if not expected:raise ValueError('Empty manifest')
 actual={str(p.relative_to(root)) for p in root.rglob('*') if p.is_file() and p.name!='sha256.json'}
 if actual!=set(expected):raise ValueError('Missing or unexpected files')
 for name,digest in expected.items():
  p=root/name
  if Path(name).is_absolute() or '..' in Path(name).parts or p.is_symlink() or not p.resolve().is_relative_to(root.resolve()):raise ValueError('Invalid manifest path')
  if hashlib.sha256(p.read_bytes()).hexdigest()!=digest:raise ValueError('Hash mismatch: '+name)
 return len(expected)

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--host',required=True)
 p.add_argument('--legacy-scp',action='store_true');p.add_argument('--remote',required=True);p.add_argument('--out',type=Path,required=True);a=p.parse_args()
 if not re.fullmatch(r'[A-Za-z0-9_][A-Za-z0-9_.@:-]*',a.host):p.error('Unsupported SSH host')
 if not re.fullmatch(r'/[A-Za-z0-9_./-]+',a.remote) or '..' in Path(a.remote).parts:p.error('Use a simple absolute remote path')
 out=a.out.resolve();out.mkdir(parents=True,exist_ok=False)
 subprocess.run(['scp',*(['-O'] if a.legacy_scp else []),'-r',a.host+':'+a.remote,str(out/'campaign')],check=True)
 print('Verified',verify(out/'campaign'),'files in',out/'campaign')
if __name__=='__main__':main()
