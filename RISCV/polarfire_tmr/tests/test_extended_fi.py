"""MSS debugger protocol/validation tests use mocks, not a physical U54."""
import importlib.util,json,os,shutil,socket,struct,tempfile,threading,unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
def module(name,path):
 spec=importlib.util.spec_from_file_location(name,ROOT/path);m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m);return m
debug=module('mss_debug','host/mss_debug_inject.py')
ecc=module('mss_ecc','linux/mss_ecc_campaign.py')
oracle=module('extended_oracle','host/analyze_events.py')

class MockRpc:
 def __init__(self,reject_write=False):self.value=0x55aa33cc;self.commands=[];self.reject=reject_write
 def command(self,command):
  self.commands.append(command)
  if command.startswith('dict get'):return hex(self.value)
  if command.startswith('set_reg') and not self.reject:self.value=int(command.split()[-1].strip('}'),0)
  return ''

class ExtendedFI(unittest.TestCase):
 def test_mss_mutation_readback_resume(self):
  rpc=MockRpc();r=debug.inject(rpc,'mpfs.u54.1','x21',8)
  self.assertTrue(r['mutation_confirmed']);self.assertTrue(r['resumed']);self.assertEqual(r['post'],r['pre']^8)
  self.assertEqual(rpc.commands[-1],'resume');self.assertIsNone(r['dut_functional_pass'])
 def test_mss_warl_or_cached_write_not_confirmed(self):
  rpc=MockRpc(True);r=debug.inject(rpc,'mpfs.u54.1','mscratch',8)
  self.assertFalse(r['mutation_confirmed']);self.assertTrue(r['resumed'])
 def test_bad_target_and_x0_issue_no_commands(self):
  for target,register in [('target;shutdown','x21'),('mpfs.u54.1','x0'),('mpfs.u54.1','misa')]:
   rpc=MockRpc()
   with self.assertRaises(ValueError):debug.inject(rpc,target,register,8)
   self.assertEqual(rpc.commands,[])
 def test_debugger_error_still_attempts_resume(self):
  class Failure(MockRpc):
   def command(self,command):
    if command.startswith('set_reg'):raise RuntimeError('transport write failed')
    return super().command(command)
  rpc=Failure();r=debug.inject(rpc,'mpfs.u54.1','x21',8)
  self.assertFalse(r['mutation_confirmed']);self.assertTrue(r['resumed']);self.assertIn('error',r)
 def test_tcl_rpc_partial_frames(self):
  server=socket.socket();server.bind(('127.0.0.1',0));server.listen(1);port=server.getsockname()[1]
  def respond():
   with server.accept()[0] as sock:
    data=b''
    while not data.endswith(b'\x1a'):data+=sock.recv(4096)
    sock.sendall(b'OK:0x');sock.sendall(b'1234\x1a')
  thread=threading.Thread(target=respond);thread.start();client=debug.TclRpc('127.0.0.1',port)
  try:self.assertEqual(client.command('test command'),'0x1234')
  finally:client.close();thread.join(timeout=5);server.close()
 def test_ecc_counter_evidence_and_reset(self):
  self.assertEqual(ecc.deltas({'ce':3},{'ce':4}),{'ce':1})
  self.assertEqual(ecc.deltas({'ce':3},{'ce':3}),{'ce':0})
  with self.assertRaises(ValueError):ecc.deltas({'ce':3},{'ce':0})

@unittest.skipUnless(os.environ.get('TMRO_CSR_TRIAL'),'Supply actual verified CSR RTL acquisition')
class CsrRecords(unittest.TestCase):
 def corrupt(self,change):
  with tempfile.TemporaryDirectory() as directory:
   target=Path(directory);source=Path(os.environ['TMRO_CSR_TRIAL'])
   for name in ['metadata.json','events.bin','memory.csv']:shutil.copy2(source/name,target/name)
   data=bytearray((target/'events.bin').read_bytes())
   for offset in range(0,len(data),32):
    flags=struct.unpack_from('<I',data,offset)[0]
    if flags&3:
     struct.pack_into('<I',data,offset,change(flags));break
   else:self.fail('CSR fixture has no ACK')
   (target/'events.bin').write_bytes(data)
   result=oracle.evaluate(target,True,'single')
   self.assertFalse(result['acquisition_valid']);self.assertIsNone(result['dut_functional_pass'])
 def test_wrong_domain_rejected(self):self.corrupt(lambda flags:flags&~(3<<8))
 def test_wrong_csr_address_rejected(self):self.corrupt(lambda flags:flags^(1<<18))

if __name__=='__main__':unittest.main()
