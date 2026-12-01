#!/usr/bin/env python3
"""Apply the Linux/host oracle to an actual completed RTL PI acquisition."""
import argparse,json,struct,sys
from pathlib import Path
from common import PORT
sys.path.insert(0,str(PORT/'host'))
from analyze_events import evaluate

def main():
 p=argparse.ArgumentParser(description=__doc__)
 p.add_argument('--trial',required=True,type=Path)
 p.add_argument('--expect',required=True,choices=['baseline','single','double'])
 a=p.parse_args();root=a.trial.resolve()
 if not json.loads((root/'results.json').read_text())['passed']:p.error('RTL run did not pass')
 words=[int(w,16) for w in (root/'events.hex').read_text().split()]
 (root/'events.bin').write_bytes(struct.pack('<'+'I'*len(words),*words))
 result=evaluate(root,pi=True,expect=a.expect)
 result['origin']='Questa RTL records and actual majority-read DTCM, not Linux/board acquisition'
 (root/'verification.json').write_text(json.dumps(result,indent=2)+'\n')
 print('PASS' if not result['errors'] else 'FAIL',a.expect,result['errors'])
 return int(bool(result['errors']))

if __name__=='__main__':raise SystemExit(main())
