"""Independent wire-format checks against zlib; these are software, not board tests."""
import fcntl,hashlib,os,random,struct,subprocess,tempfile,unittest,zlib
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
class Protocol(unittest.TestCase):
 @classmethod
 def setUpClass(cls):
  cls.tmp=tempfile.TemporaryDirectory();d=Path(cls.tmp.name);cls.exe=d/'crc'
  source=d/'crc.c';source.write_text('#include <stdio.h>\n#include "tmro_ipc_protocol.h"\nint main(void){tmro_ipc_message m;unsigned e;while(scanf("%u",&e)==1){for(unsigned i=0;i<9;i++)if(scanf("%x",&m.word[i])!=1)return 2;printf("%08x %d\\n",tmro_ipc_crc(&m),tmro_ipc_valid(&m,e));}return 0;}\n')
  subprocess.run(['gcc','-O2','-Wall','-Wextra','-Werror','-std=c11','-I'+str(ROOT/'include'),source,'-o',cls.exe],check=True)
 @classmethod
 def tearDownClass(cls):cls.tmp.cleanup()
 def check_packets(self,records):
  text=''.join(str(epoch)+' '+' '.join(f'{w:08x}' for w in words)+'\n' for epoch,words in records)
  output=subprocess.check_output([self.exe],input=text,text=True).splitlines();self.assertEqual(len(output),len(records))
  for (epoch,words),line in zip(records,output):
   expected=zlib.crc32(struct.pack('<8I',*words[:8]));crc,valid=line.split()
   self.assertEqual(int(crc,16),expected)
   self.assertEqual(int(valid),int(words[0]==epoch and words[3]<=16 and words[8]==expected))
 def test_512_seeded_frames_against_independent_crc(self):
  rng=random.Random(20261123);records=[]
  for _ in range(512):
   words=[rng.getrandbits(32) for i in range(8)];words[3]=rng.randrange(17)
   words.append(zlib.crc32(struct.pack('<8I',*words)));records.append((words[0],words))
  self.check_packets(records)
 def test_every_single_bit_mutation_of_one_36_byte_frame(self):
  words=[7,123,1,16,0x12345678,0x90000000,0xffffffff,5];words.append(zlib.crc32(struct.pack('<8I',*words)))
  records=[]
  for bit in range(288):
   corrupted=words.copy();corrupted[bit//32]^=1<<(bit%32);records.append((7,corrupted))
  self.check_packets(records)
 def test_crc_valid_but_stale_epoch_or_oversized_length(self):
  records=[]
  for epoch,length in [(8,16),(7,17),(7,0xffffffff)]:
   words=[epoch,1,1,length,0,0,0,0];words.append(zlib.crc32(struct.pack('<8I',*words)));records.append((7,words))
  self.check_packets(records)
class ClientContracts(unittest.TestCase):
 @classmethod
 def setUpClass(cls):
  cls.tmp=tempfile.TemporaryDirectory();cls.exe=Path(cls.tmp.name)/'client'
  subprocess.run(['gcc','-O2','-Wall','-Wextra','-Werror','-std=c11','-I'+str(ROOT/'include'),ROOT/'linux/tmro_ipc_client.c','-o',cls.exe],check=True)
 @classmethod
 def tearDownClass(cls):cls.tmp.cleanup()
 def attempt(self,identity=0x54495043,abi=0x10000,extra=(),locked=False):
  with tempfile.TemporaryDirectory() as tmp:
   path=Path(tmp)/'uio-fixture';data=bytearray(4096);struct.pack_into('<II',data,0,identity,abi);path.write_bytes(data)
   with path.open('r+b') as stream:
    if locked:fcntl.flock(stream.fileno(),fcntl.LOCK_EX|fcntl.LOCK_NB)
    p=subprocess.run([self.exe,'--uio',path,*extra],capture_output=True,text=True,timeout=2)
   self.assertNotEqual(p.returncode,0);self.assertEqual(path.read_bytes(),data,'Rejected operation changed mapped state')
   return p.stderr
 def test_wrong_identity_rejected_before_any_write(self):
  self.assertIn('wrong IPC ID/ABI',self.attempt(identity=0))
 def test_wrong_abi_rejected_before_any_write(self):
  self.assertIn('wrong IPC ID/ABI',self.attempt(abi=0x20000))
 def test_cooperating_owner_lock_precedes_mmio(self):
  self.assertIn('already owned',self.attempt(locked=True))
 def test_missing_loader_argument_cannot_invalidate_session(self):
  self.assertIn('requires --lab-uio',self.attempt(extra=('--firmware','not-read.bin')))

if __name__=='__main__':unittest.main()
