#!/usr/bin/env python3
"""Host-side hard-MSS architectural register mutation through OpenOCD Tcl RPC.

Requires an already configured/debug-enabled hard U54 target. Halt scope follows
the OpenOCD SMP configuration; the Linux collector must not be on the target.
"""
import argparse,json,os,re,socket,time
from pathlib import Path

class TclRpc:
 def __init__(self,host,port,timeout=10):
  self.sock=socket.create_connection((host,port),timeout);self.sock.settimeout(timeout)
 def command(self,command):
  script='if {[catch {'+command+'} result]} {format "ERR:%s" $result} else {format "OK:%s" $result}'
  self.sock.sendall(script.encode()+b'\x1a');data=bytearray()
  while b'\x1a' not in data:
   chunk=self.sock.recv(4096)
   if not chunk:raise ConnectionError('OpenOCD disconnected')
   data.extend(chunk)
   if len(data)>1024*1024:raise ValueError('Oversized RPC response')
  answer=data.split(b'\x1a',1)[0].decode()
  if not answer.startswith('OK:'):raise RuntimeError(answer)
  return answer[3:].strip()
 def close(self):self.sock.close()

def inject(client,target,register,mask):
 if not re.fullmatch(r'[A-Za-z0-9_.:-]+',target):raise ValueError('Invalid OpenOCD target name')
 if not re.fullmatch(r'x(?:[1-9]|[12][0-9]|3[01])|mstatus|mie|mtvec|mscratch|mepc|mcause|mtval',register):raise ValueError('Unsupported writable register')
 if not 0<mask<1<<64:raise ValueError('Mask must fit RV64 and be nonzero')
 result=dict(target=target,register=register,mask=mask,method='debug-assisted halt/read/XOR/write/forced-read/resume',
  mutation_confirmed=False,resumed=False,dut_functional_pass=None,halt_scope='Defined by external OpenOCD configuration; not inferred by this tool')
 client.command('targets '+target);started=time.monotonic_ns()
 halted=False
 try:
  client.command('halt 5000');halted=True
  def read():return int(client.command('dict get [get_reg -force {'+register+'}] '+register),0)
  pre=read();expected=pre^mask
  result.update(pre=pre,expected=expected,write_requested=True)
  client.command('set_reg {'+register+' '+hex(expected)+'}')
  post=read();result.update(post=post,mutation_confirmed=post==expected)
  if post!=expected:result['error']='Forced readback differs; CSR WARL or debugger write caching may apply'
 except Exception as error:result['error']=str(error)
 finally:
  if halted:
   try:client.command('resume');result['resumed']=True
   except Exception as error:result['resume_error']=str(error)
  result['host_halt_sequence_ns']=time.monotonic_ns()-started
 return result

def main():
 p=argparse.ArgumentParser(description=__doc__)
 p.add_argument('--host',default='127.0.0.1');p.add_argument('--port',type=int,default=6666)
 p.add_argument('--target',required=True);p.add_argument('--register',required=True)
 p.add_argument('--mask',type=lambda x:int(x,0),required=True);p.add_argument('--out',type=Path,required=True)
 a=p.parse_args()
 try:report=a.out.open('x')
 except OSError as error:p.error('Cannot create report before injection: '+str(error))
 report.write(json.dumps(dict(target=a.target,register=a.register,mask=a.mask,mutation_confirmed=False,phase='planned'))+'\n');report.flush();os.fsync(report.fileno())
 client=None
 try:
  client=TclRpc(a.host,a.port);result=inject(client,a.target,a.register,a.mask)
 except Exception as error:result=dict(mutation_confirmed=False,resumed=False,error=str(error))
 finally:
  if client:client.close()
 report.seek(0);report.write(json.dumps(result,indent=2)+'\n');report.truncate();report.flush();os.fsync(report.fileno());report.close()
 print('CONFIRMED' if result['mutation_confirmed'] else 'UNCONFIRMED',a.out)
 return int(not(result['mutation_confirmed'] and result['resumed']))

if __name__=='__main__':raise SystemExit(main())
