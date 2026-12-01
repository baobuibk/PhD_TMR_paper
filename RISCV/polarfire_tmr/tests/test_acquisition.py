"""Data-path validation; RTL fixtures are supplied explicitly, never board results."""
import csv,hashlib,importlib.util,json,os,struct,subprocess,tempfile,unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
def module(name):
 spec=importlib.util.spec_from_file_location(name,ROOT/'host'/f'{name}.py');m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m);return m
analyze=module('analyze_events');fetch=module('fetch_results')
class Acquisition(unittest.TestCase):
 def setUp(self):
  self.temp=tempfile.TemporaryDirectory();self.root=Path(self.temp.name)
 def tearDown(self):self.temp.cleanup()
 def fixture(self):
  source=Path(os.environ['TMRO_RTL_EVENTS']);words=[int(v,16) for v in source.read_text().split()]
  data=struct.pack('<'+'I'*len(words),*words);(self.root/'events.bin').write_bytes(data)
  meta=dict(records=len(words)//8,requested_count=2,core=0,register=21,bit=3,second_core=1,second_bit=4,dropped=0,acquisition_valid=True)
  (self.root/'metadata.json').write_text(json.dumps(meta));return data
 def test_real_rtl_events(self):
  self.fixture();r=analyze.evaluate(self.root);self.assertTrue(r['acquisition_valid'],r);self.assertEqual(r['confirmed_mutations'],2);self.assertTrue(r['fail_safe_observed'])
 def test_truncated_and_reordered(self):
  data=self.fixture()
  with self.assertRaises(ValueError):analyze.decode(data[:-1])
  with self.assertRaises(ValueError):analyze.decode(data[:32]+data[:32])
 def test_missing_ack(self):
  data=self.fixture();rows=analyze.decode(data);index=next(i for i,r in enumerate(rows) if r['flags']&1)
  words=list(struct.unpack_from('<8I',data,index*32));words[0]&=~1
  corrupt=data[:index*32]+struct.pack('<8I',*words)+data[(index+1)*32:];(self.root/'events.bin').write_bytes(corrupt)
  self.assertFalse(analyze.evaluate(self.root)['acquisition_valid'])
 def test_pi_oracle_independent_of_acquisition(self):
  self.fixture();integral=0;values=[]
  for i in range(32):
   error=220-(180+7*i%50);integral=max(-128,min(128,integral+error));values.append(max(0,min(255,3*error+integral)))
  mem={0x100+4*i:v for i,v in enumerate(values)};mem.update({0x300+4*i:0x55aa33cc for i in range(32)});mem.update({0x200:sum((i+1)*v for i,v in enumerate(values)),0x204:1})
  def save():
   with (self.root/'memory.csv').open('w') as f:
    writer=csv.writer(f);writer.writerow(['offset','value']);writer.writerows((f'{a:x}',f'{v:x}') for a,v in mem.items())
  save();self.assertTrue(analyze.evaluate(self.root,True)['pi_majority_signature_pass'])
  mem[0x104]^=1;save();result=analyze.evaluate(self.root,True);self.assertTrue(result['acquisition_valid']);self.assertFalse(result['pi_majority_signature_pass'])
 def test_manifest_corruption_and_missing_file(self):
  f=self.root/'events.bin';f.write_bytes(b'known payload');(self.root/'sha256.json').write_text(json.dumps({'events.bin':hashlib.sha256(f.read_bytes()).hexdigest()}));self.assertEqual(fetch.verify(self.root),1)
  f.write_bytes(b'corrupt')
  with self.assertRaises(ValueError):fetch.verify(self.root)
  f.unlink()
  with self.assertRaises(ValueError):fetch.verify(self.root)
 def test_unsafe_dut_output_is_valid_measurement(self):
  data=self.fixture();rows=analyze.decode(data);index=next(i for i,r in enumerate(rows) if r['safe'])
  words=list(struct.unpack_from('<8I',data,index*32));words[5]=1
  (self.root/'events.bin').write_bytes(data[:index*32]+struct.pack('<8I',*words)+data[(index+1)*32:])
  result=analyze.evaluate(self.root);self.assertTrue(result['acquisition_valid']);self.assertFalse(result['sampled_safe_output_pass']);self.assertIn('Unsafe sampled actuator output',result['errors'])
 def test_cli_keeps_invalid_report(self):
  self.fixture();(self.root/'events.bin').write_bytes(b'truncated');output=self.root/'analysis.json'
  result=subprocess.run(['python3',ROOT/'host/analyze_events.py',self.root,'--out',output],capture_output=True)
  self.assertEqual(result.returncode,1);self.assertFalse(json.loads(output.read_text())['acquisition_valid'])
 def test_collector_wrong_abi_does_not_write(self):
  collector=Path(os.environ['TMRO_COLLECTOR']);registers=self.root/'fake-uio';before=bytes(4096);registers.write_bytes(before)
  p=subprocess.run([collector,'-u',registers,'-o',self.root/'trial'],capture_output=True)
  self.assertEqual(p.returncode,2);self.assertIn(b'wrong TMR lab ID/ABI',p.stderr);self.assertEqual(registers.read_bytes(),before);self.assertFalse((self.root/'trial').exists())
 def test_collector_old_capabilities_does_not_write(self):
  collector=Path(os.environ['TMRO_COLLECTOR']);registers=self.root/'fake-uio'
  before=bytearray(4096);struct.pack_into('<II',before,0,0x54464931,0x10000);struct.pack_into('<I',before,0xcc,3);before=bytes(before);registers.write_bytes(before)
  p=subprocess.run([collector,'-u',registers,'-o',self.root/'trial'],capture_output=True)
  self.assertEqual(p.returncode,2);self.assertIn(b'capabilities absent',p.stderr)
  self.assertEqual(registers.read_bytes(),before);self.assertFalse((self.root/'trial').exists())
if __name__=='__main__':unittest.main()
