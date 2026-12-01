"""Host orchestration tests replay explicitly supplied RTL data, never a board."""
import importlib.util,json,os,shutil,subprocess,sys,tempfile,unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('oracle',ROOT/'host/analyze_events.py')
oracle=importlib.util.module_from_spec(spec);spec.loader.exec_module(oracle)

@unittest.skipUnless(all(os.environ.get('TMRO_PI_'+s) for s in ('BASELINE','SINGLE','DOUBLE')),
 'Supply TMRO_PI_BASELINE/SINGLE/DOUBLE directories containing actual verified RTL acquisitions')
class LinuxCampaign(unittest.TestCase):
 def setUp(self):
  self.temp=tempfile.TemporaryDirectory();self.root=Path(self.temp.name)
  self.runs={s:Path(os.environ['TMRO_PI_'+s.upper()]) for s in ('baseline','single','double')}
 def tearDown(self):self.temp.cleanup()
 def trial(self,scenario):
  target=self.root/scenario;target.mkdir()
  for name in ('events.bin','metadata.json','memory.csv'):shutil.copy2(self.runs[scenario]/name,target/name)
  return target
 def test_actual_rtl_scenarios(self):
  for scenario in self.runs:
   result=oracle.evaluate(self.trial(scenario),True,scenario)
   self.assertTrue(result['acquisition_valid'],result)
   self.assertTrue(result['dut_functional_pass'],result)
 def test_reboot_job_is_required(self):
  target=self.trial('double');meta=json.loads((target/'metadata.json').read_text())
  meta['fresh_job_triggered']=False;(target/'metadata.json').write_text(json.dumps(meta))
  result=oracle.evaluate(target,True,'double')
  self.assertTrue(result['acquisition_valid']);self.assertFalse(result['dut_functional_pass'])
 def test_missing_recovery_is_functional_failure(self):
  import struct
  target=self.trial('single');rows=list(struct.iter_unpack('<8I',(target/'events.bin').read_bytes()))
  output=[]
  for row in rows:
   words=list(row);words[3]&=~32;output.extend(words)
  (target/'events.bin').write_bytes(struct.pack('<'+'I'*len(output),*output))
  result=oracle.evaluate(target,True,'single')
  self.assertTrue(result['acquisition_valid']);self.assertFalse(result['dut_functional_pass'])
 def test_campaign_and_hashed_verifications(self):
  # Fake only the UIO transport: the payloads are the actual three RTL runs.
  collector=self.root/'replay_collector'
  collector.write_text('#!'+sys.executable+'\nimport pathlib,shutil,sys\n'
   +'runs='+repr({k:str(v) for k,v in self.runs.items()})+'\n'
   +'args=sys.argv;scenario="baseline" if "-N" in args else "double" if "-C" in args else "single"\n'
   +'out=pathlib.Path(args[args.index("-o")+1]);out.mkdir()\n'
   +'for name in ("events.bin","metadata.json","memory.csv"):shutil.copy2(pathlib.Path(runs[scenario])/name,out/name)\n')
  collector.chmod(0o700)
  plan=self.root/'plan.json';plan.write_text(json.dumps({'trials':[{'expect':'baseline'},{'expect':'single'},{'expect':'double','second_core':1}]}))
  out=self.root/'campaign'
  result=subprocess.run([sys.executable,ROOT/'linux/run_campaign.py','--collector',collector,'--plan',plan,'--verifier',ROOT/'host/analyze_events.py','--out',out],capture_output=True)
  self.assertEqual(result.returncode,0,result.stderr)
  manifest=json.loads((out/'sha256.json').read_text())
  statuses=json.loads((out/'campaign.json').read_text())['trials']
  self.assertEqual(len(statuses),3)
  for index,status in enumerate(statuses,1):
   self.assertEqual(status['verification_exit_code'],0)
   self.assertIn(f'trial-{index:04d}/verification.json',manifest)

if __name__=='__main__':unittest.main()
