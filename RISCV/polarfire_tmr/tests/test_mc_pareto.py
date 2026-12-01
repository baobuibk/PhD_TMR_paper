"""Statistical and acquisition-contract tests; fixtures are not DUT evidence."""
import csv,hashlib,json,math,sys,tempfile,unittest
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'scripts'))
from mc_pareto import cp_interval,stratified_rate,pareto_front,dominates,make_plan,analyze,POLICIES,OBJECTIVES

class StatisticsTests(unittest.TestCase):
 def test_exact_zero_and_all_event_bounds(self):
  lo,hi=cp_interval(0,10);self.assertEqual(lo,0);self.assertAlmostEqual(hi,1-.025**.1,places=12)
  lo,hi=cp_interval(10,10);self.assertEqual(hi,1);self.assertAlmostEqual(lo,.025**.1,places=12)
 def test_reference_binomial_interval(self):
  lo,hi=cp_interval(5,10);self.assertAlmostEqual(lo,.187086028447,places=10);self.assertAlmostEqual(hi,.812913971553,places=10)
 def test_weights_not_raw_pooling(self):
  g={'a':[{'bad':True}],'b':[{'bad':False}]*9}
  r=stratified_rate(g,{'a':.75,'b':.25},'bad');self.assertEqual(r['estimate'],.75)
  self.assertLessEqual(r['interval'][0],.75);self.assertGreaterEqual(r['interval'][1],.75)
 def test_degenerate_inputs_rejected(self):
  for args in [(-1,2),(3,2),(0,0)]:
   with self.assertRaises(ValueError):cp_interval(*args)
  with self.assertRaises(ValueError):stratified_rate({'a':[]},{'a':1},'bad')
 def test_pareto_tradeoff_ties_and_dominated_design(self):
  row=lambda a,b,c,d:dict(zip(OBJECTIVES,[a,b,c,d]))
  rows={'fast':row(.1,.1,1,2),'safe':row(.01,0,2,1),'dominated':row(.2,.2,3,3),'tied':row(.1,.1,1,2)}
  self.assertEqual(pareto_front(rows),['fast','safe','tied']);self.assertFalse(dominates(rows['fast'],rows['tied']))

class PlanTests(unittest.TestCase):
 def test_reproducible_pairing_and_golden_intersection(self):
  with tempfile.TemporaryDirectory() as tmp:
   root=Path(tmp);bench=root/'bench';(bench/'images').mkdir(parents=True);gold=root/'gold';gold.mkdir()
   tests=[]
   for w in ['crc','periodic']:
    data=b'fixture-not-executable';image='bench-'+w
    (bench/'images'/(image+'.riscv.verilog')).write_bytes(data)
    (bench/'images'/(image+'.reference')).write_text('12345678\n')
    tests.append(dict(name=w,image=image,image_sha256=hashlib.sha256(data).hexdigest(),symbols={k:i for i,k in enumerate(['bench_begin','bench_end','frame_begin','frame_end','trap_entry'])}))
    for policy in POLICIES:
     d=gold/f'state-mc-golden-{w}-{policy}';d.mkdir()
     (d/'state-classification.json').write_text(json.dumps(dict(benchmark=dict(cycles='100',period_ns='4.0'),frames=[])))
     (d/'simulation.log').write_text('fixture golden')
     with (d/'mc-golden.csv').open('w') as f:
      wr=csv.writer(f);wr.writerow(['offset','core','target','reg','known'])
      for offset in range(1,4):
       wr.writerow([offset,0,'rf','10',1]);wr.writerow([offset,1,'rf','14',int(policy!='claim')]);wr.writerow([offset,0,'csr','mscratch',1])
   (bench/'build-manifest.json').write_text(json.dumps(dict(tests=tests)))
   (gold/'results.json').write_text(json.dumps(dict(completed=6,passed=6)))
   (gold/'manifest.json').write_text(json.dumps(dict(source_sha256={})))
   a=make_plan(bench,gold,root/'plan1',5,42,1,3,3);b=make_plan(bench,gold,root/'plan2',5,42,1,3,3)
   self.assertEqual(a['trials'],b['trials']);self.assertEqual(len(a['trials']),60)
   self.assertEqual(a['population_sizes']['crc/rf'],3*32)
   pairs={}
   for row in a['trials']:pairs.setdefault(row['pair'],[]).append(row)
   for rows in pairs.values():
    self.assertEqual(len(rows),3)
    self.assertEqual(len({tuple(x[k] for k in ['target','reg','core','bit','offset']) for x in rows}),1)
   c=make_plan(bench,gold,root/'plan3',5,43,1,3,3);self.assertNotEqual(a['trials'],c['trials'])

class AcquisitionTests(unittest.TestCase):
 def fixture(self,root,confirmed='1',actual=105,classification='latent_state_error'):
  plan=root/'plan';run=root/'run';plan.mkdir();run.mkdir()
  trial=dict(tag='fixture',pair='p',workload='crc',stratum='csr',policy='immediate',target='csr',reg='mscratch',core=1,bit=2,offset=5)
  manifest=dict(trials=[trial],provenance_sha256={},cases_sha256={},horizon=3,
   baselines={'crc/immediate':dict(cycles=100)},weights={'crc/csr':1})
  (plan/'manifest.json').write_text(json.dumps(manifest))
  (run/'manifest.json').write_text(json.dumps(dict(source_sha256={})))
  log=run/'simulation.log';log.write_text("[FI] armed at bench (cycle 100, event 'bench')\n[MC-OBS] horizon=3 samples=3 disagreement_cycles=3 unknown_samples=0\n")
  state=dict(classification=classification,injection=dict(target='csr',core='1',bit='2',reg='mscratch',confirmed=confirmed,bench_active='1',cycle=str(actual)),benchmark=dict(cycles=100),functional_pass=True)
  results=dict(tests=[dict(tag='fixture',log=str(log),state_classification=state,exit_code=0)],completed=1,total=2)
  (run/'results.json').write_text(json.dumps(results));return plan,run,results
 def test_incomplete_run_withholds_pareto_and_retains_latent_error(self):
  with tempfile.TemporaryDirectory() as tmp:
   root=Path(tmp);plan,run,_=self.fixture(root)
   report=analyze(plan,run,root/'report.json')
   self.assertFalse(report['analysis_valid']);self.assertEqual(report['pareto'],[])
   self.assertTrue(report['trial_results'][0]['adverse']);self.assertTrue(report['trial_results'][0]['functional_pass'])
 def test_unconfirmed_or_wrong_cycle_injection_is_invalid(self):
  for confirmed,cycle in [('0',105),('1',106)]:
   with self.subTest(confirmed=confirmed,cycle=cycle),tempfile.TemporaryDirectory() as tmp:
    root=Path(tmp);plan,run,_=self.fixture(root,confirmed,cycle)
    report=analyze(plan,run,root/'report.json')
    self.assertFalse(report['trial_results'][0]['valid']);self.assertEqual(report['pareto'],[])

if __name__=='__main__':unittest.main()
