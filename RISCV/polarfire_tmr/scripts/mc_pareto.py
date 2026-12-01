#!/usr/bin/env python3
"""Paired, stratified RTL Monte Carlo and exploratory recovery-policy Pareto pilot.

No particle rates, AVF=0 hardening assumptions, physical power or area estimates.
"""
import argparse,csv,gzip,hashlib,json,math,random,re,shlex,subprocess,sys
from collections import Counter
from pathlib import Path
from common import PORT,SOURCE,hashes

POLICIES={'immediate':1,'claim':2,'watchdog':3}
GOOD={'clean','detected_recovered','masked_or_overwritten'}
OBJECTIVES=('adverse_probability','deadline_miss_probability','mean_completion_ratio','mean_target_disagreement_cycles')

def write_json(path,value):
 path.parent.mkdir(parents=True,exist_ok=True)
 path.write_text(json.dumps(value,indent=2,sort_keys=True)+'\n')

def binomial_cdf(k,n,p):
 if k<0:return 0.0
 if k>=n:return 1.0
 if p==0:return 1.0
 if p==1:return 0.0
 logs=[math.lgamma(n+1)-math.lgamma(j+1)-math.lgamma(n-j+1)+j*math.log(p)+(n-j)*math.log1p(-p) for j in range(k+1)]
 peak=max(logs)
 return min(1.0,math.exp(peak)*sum(math.exp(x-peak) for x in logs))

def cp_interval(k,n,alpha=.05):
 """Two-sided Clopper-Pearson, inversion of binomial tails (stdlib only)."""
 if n<1 or k<0 or k>n or not 0<alpha<1:raise ValueError('Invalid binomial parameters')
 def inverse_cdf(count,target):
  lo,hi=0.,1.
  for _ in range(70):
   mid=(lo+hi)/2
   if binomial_cdf(count,n,mid)>target:lo=mid
   else:hi=mid
  return (lo+hi)/2
 lower=0. if k==0 else inverse_cdf(k-1,1-alpha/2)
 upper=1. if k==n else inverse_cdf(k,alpha/2)
 return [lower,upper]

def stratified_rate(groups,weights,field,alpha=.05):
 if set(groups)!=set(weights) or not math.isclose(sum(weights.values()),1.):raise ValueError('Invalid strata/weights')
 if any(not rows for rows in groups.values()):raise ValueError('Empty stratum')
 terms={};estimate=lower=upper=0.
 for key,rows in groups.items():
  k=sum(bool(r[field]) for r in rows);n=len(rows)
  ci=cp_interval(k,n,alpha/len(groups)) # Bonferroni across strata, within one endpoint/policy.
  terms[key]=dict(events=k,samples=n,weight=weights[key],estimate=k/n,interval=ci)
  estimate+=weights[key]*k/n;lower+=weights[key]*ci[0];upper+=weights[key]*ci[1]
 return dict(estimate=estimate,interval=[lower,upper],confidence=1-alpha,
             method='Clopper-Pearson per stratum with Bonferroni; weighted interval',strata=terms)

def dominates(a,b,objectives=OBJECTIVES):
 return all(a[k]<=b[k] for k in objectives) and any(a[k]<b[k] for k in objectives)

def pareto_front(rows):
 return sorted(name for name,row in rows.items() if not any(dominates(other,row) for key,other in rows.items() if key!=name))

def benchmark_records(path):
 manifest=json.loads((path/'build-manifest.json').read_text())
 records={r['name']:r for r in manifest['tests'] if r['name'] in ('crc','periodic')}
 if set(records)!={'crc','periodic'}:raise ValueError('Missing pilot workloads')
 for r in records.values():
  f=path/'images'/(r['image']+'.riscv.verilog')
  if hashlib.sha256(f.read_bytes()).hexdigest()!=r['image_sha256']:raise ValueError('Image hash mismatch: '+str(f))
 return records

def base_args(record,bench,policy):
 s=record['symbols']
 args=(f"+BENCH +BENCH_START={s['bench_begin']:08x} +BENCH_END={s['bench_end']:08x} "
       f"+FRAME_START={s['frame_begin']:08x} +FRAME_END={s['frame_end']:08x} "
       f"+BENCH_MODE={POLICIES[policy]} +BENCH_EXPECT=0 +TB_TIMEOUT_NS=1000000")
 if record['name']=='periodic':args+=' +BENCH_FRAME_CRC='+(bench/'images'/(record['image']+'.reference')).read_text().split()[0]
 return args

def golden(bench,work,first,last):
 if work.exists():raise ValueError('Use fresh --work')
 work.mkdir(parents=True);rows=[]
 for w,r in benchmark_records(bench).items():
  for p in POLICIES:
   rows.append(['bench',f'state-mc-golden-{w}-{p}',r['image'],base_args(r,bench,p)+f' +MC_FIRST={first} +MC_LAST={last} +MC_GOLDEN=mc-golden.csv'])
 cases=work/'cases.txt';cases.write_text('\n'.join('|'.join(r) for r in rows)+'\n')
 return subprocess.run([sys.executable,PORT/'scripts/run_questa.py','--cases',cases,'--images',bench/'images','--fpga-model','--work',work/'run']).returncode

def make_plan(bench,golden_work,out,samples,seed,first,last,horizon):
 if out.exists() or samples<1 or first<1 or last<first or horizon<1:raise ValueError('Invalid plan or existing output directory')
 records=benchmark_records(bench);results=json.loads((golden_work/'results.json').read_text())
 if results['completed']!=6 or results['passed']!=6:raise ValueError('All six golden policies/workloads must pass')
 provenance=json.loads((golden_work/'manifest.json').read_text())
 if provenance['source_sha256']!=hashes([Path(p) for p in provenance['source_sha256']]):raise ValueError('Golden source changed')
 out.mkdir(parents=True);populations={};inputs=[bench/'build-manifest.json',golden_work/'manifest.json',golden_work/'results.json'];baselines={}
 for workload in records:
  common=None
  for policy in POLICIES:
   tag=f'state-mc-golden-{workload}-{policy}';folder=golden_work/tag
   state=json.loads((folder/'state-classification.json').read_text())
   b=state['benchmark'];frames=state['frames']
   if int(b['cycles'])<=last+horizon:raise ValueError('Golden observation window too short')
   if float(b['period_ns'])!=4.:raise ValueError('Unexpected simulation clock')
   if any(int(f['miss']) for f in frames):raise ValueError('Golden deadline failure')
   baselines[workload+'/'+policy]=dict(cycles=int(b['cycles']),frames=frames)
   csvfile=folder/'mc-golden.csv';inputs.extend([csvfile,folder/'simulation.log'])
   with csvfile.open() as f:
    rows={(int(x['offset']),int(x['core']),x['target'],x['reg']) for x in csv.DictReader(f) if x['known']=='1' and first<=int(x['offset'])<=last}
   common=rows if common is None else common & rows
  for stratum,target in [('rf','rf'),('csr','csr')]:
   pop=sorted(x for x in common if x[2]==target)
   if not pop:raise ValueError('Empty common eligible population')
   populations[workload+'/'+stratum]=pop
 trials=[];case_rows=[]
 for key,pop in sorted(populations.items()):
  workload,stratum=key.split('/');rng=random.Random(f'mc-pareto-v1:{seed}:{key}')
  for sample in range(samples):
   offset,core,target,reg=rng.choice(pop);bit=rng.randrange(32);pair=f'{workload}-{stratum}-{sample:04d}'
   for policy in POLICIES:
    r=records[workload];tag='state-mc-'+pair+'-'+policy
    args=base_args(r,bench,policy)+(f' +FI_STATE_AUDIT +FI_TARGET={target} +FI_REG={reg} +FI_BIT={bit} +FI_CORE={core} +FI_ARM=bench +FI_TIME={offset} +FI_EXPECT=any +MC_OBSERVE +MC_HORIZON={horizon}')
    if target=='csr':args+=f" +FI_CSR_GOLD={0 if reg=='mscratch' else r['symbols']['trap_entry']:08x}"
    case_rows.append(['bench',tag,r['image'],args])
    trials.append(dict(tag=tag,pair=pair,workload=workload,stratum=stratum,policy=policy,target=target,reg=reg,core=core,bit=bit,offset=offset))
 compressed=out/'populations.json.gz'
 with compressed.open('wb') as stream:
  with gzip.GzipFile(fileobj=stream,mode='wb',mtime=0) as gz:gz.write(json.dumps(populations,sort_keys=True,separators=(',',':')).encode())
 cases=out/'cases.txt';cases.write_text('\n'.join('|'.join(r) for r in case_rows)+'\n')
 imagefiles=[]
 for r in records.values():
  imagefiles.extend((bench/'images').glob(r['image']+'.*'))
 manifest=dict(schema=1,seed=seed,samples_per_stratum=samples,policies=POLICIES,workloads=list(records),
  design='Same TMR+ECC RTL; firmware recovery policy varies; no area/power objectives',
  distribution='Equal workload and RF/CSR weights; uniform common initialized target-core-cycle tuple and uniform bit; with replacement',
  weights={k:1/len(populations) for k in populations},first=first,last=last,horizon=horizon,
  population_sizes={k:len(v)*32 for k,v in populations.items()},
  unique_draws={key:len({(x['core'],x['reg'],x['offset'],x['bit']) for x in trials if x['policy']=='immediate' and key==x['workload']+'/'+x['stratum']}) for key in populations},
  trials=trials,baselines=baselines,benchmarks=str(bench),golden=str(golden_work),
  provenance_sha256=hashes(inputs+imagefiles+[compressed,Path(__file__)]),cases_sha256=hashes([cases]))
 write_json(out/'manifest.json',manifest)
 return manifest

def fields(text,marker):
 m=re.search(r'^\['+re.escape(marker)+r'\] (.*)$',text,re.M)
 return dict(re.findall(r'(\w+)=(\S+)',m[1])) if m else {}

def analyze(plan,run,out):
 m=json.loads((plan/'manifest.json').read_text());r=json.loads((run/'results.json').read_text())
 run_manifest=json.loads((run/'manifest.json').read_text())
 source_ok=run_manifest['source_sha256']==hashes([Path(p) for p in run_manifest['source_sha256']])
 plan_ok=m['provenance_sha256']==hashes([Path(p) for p in m['provenance_sha256']]) and m['cases_sha256']==hashes([Path(p) for p in m['cases_sha256']])
 records={x['tag']:x for x in r['tests']};trials=[];invalid=[]
 for expected in m['trials']:
  row=dict(expected);record=records.get(row['tag']);issues=[]
  if record is None:row.update(valid=False,issues=['not run']);trials.append(row);invalid.append(row['tag']);continue
  path=Path(record['log']);text=path.read_text();state=record.get('state_classification') or {}
  inject=state.get('injection',{});fi=state.get('fi',{});b=state.get('benchmark',{})
  armed=re.search(r"\[FI\] armed at .*?\(cycle (\d+), event 'bench'\)",text)
  try:
   identity=(inject['target']==row['target'] and int(inject['core'])==row['core'] and int(inject['bit'])==row['bit'] and inject['reg']==('x'+row['reg'] if row['target']=='rf' else row['reg']))
   if not identity or inject.get('confirmed')!='1' or inject.get('bench_active')!='1':issues.append('injection identity/confirmation')
   if not armed or int(inject['cycle'])-int(armed[1])!=row['offset']:issues.append('requested/actual cycle mismatch')
  except (KeyError,ValueError):issues.append('missing injection evidence')
  if record['exit_code']!=0:issues.append('tool failure')
  if state.get('classification','invalid')=='invalid':issues.append('classifier invalid')
  obs=fields(text,'MC-OBS')
  try:
   observed=int(obs['samples']);disagree=int(obs['disagreement_cycles']);unknown=int(obs['unknown_samples'])
   if not 0<=disagree<=observed<=m['horizon']:issues.append('invalid exposure counts')
  except (KeyError,ValueError):observed=disagree=unknown=0;issues.append('missing observation monitor')
  classification=state.get('classification','invalid');adverse=classification not in GOOD
  # Incomplete exposure due to a DUT early exit is conservatively scored H,
  # never discarded. Valid injection + tool execution remain prerequisites.
  exposure=disagree if observed==m['horizon'] else m['horizon']
  frames=state.get('frames',[]);deadline=row['workload']=='periodic' and (len(frames)!=5 or any(int(f['miss']) for f in frames))
  cycles=int(b['cycles']) if b else 250000 # declared simulated watchdog budget
  base=m['baselines'][row['workload']+'/'+row['policy']]['cycles']
  row.update(valid=not issues,issues=issues,classification=classification,adverse=adverse,
   functional_pass=state.get('functional_pass',False),deadline_miss=deadline,
   completion_cycles=cycles,completion_ratio=cycles/base,exposure_cycles=exposure,
   exposure_censored=observed<m['horizon'],unknown_samples=unknown,
   detection_cycle=int(fi.get('det_cyc',-1)),restore_start=int(fi.get('rcv_start',-1)),restore_done=int(fi.get('rcv_done',-1)),
   log_sha256=hashes([path])[str(path)],log=str(path),frames=frames)
  if issues:invalid.append(row['tag'])
  trials.append(row)
 complete=source_ok and plan_ok and not invalid and len(records)==len(m['trials']) and r['completed']==r['total']==len(m['trials'])
 metrics={}
 if complete:
  for policy in POLICIES:
   selected=[x for x in trials if x['policy']==policy]
   groups={key:[x for x in selected if key==x['workload']+'/'+x['stratum']] for key in m['weights']}
   adverse=stratified_rate(groups,m['weights'],'adverse')
   periodic={k:v for k,v in groups.items() if k.startswith('periodic/')}
   miss=stratified_rate(periodic,{k:1/len(periodic) for k in periodic},'deadline_miss')
   mean=lambda field:sum(m['weights'][k]*sum(x[field] for x in rows)/len(rows) for k,rows in groups.items())
   metrics[policy]=dict(adverse_probability=adverse['estimate'],deadline_miss_probability=miss['estimate'],
    mean_completion_ratio=mean('completion_ratio'),mean_target_disagreement_cycles=mean('exposure_cycles'),
    adverse_interval=adverse,deadline_interval=miss,classifications=dict(Counter(x['classification'] for x in selected)),
    sampled_faults=len(selected),exposure_censored=sum(x['exposure_censored'] for x in selected))
 report=dict(analysis_valid=complete,source_current=source_ok,plan_current=plan_ok,invalid=invalid,
  counts=dict(attempted=len(m['trials']),recorded=len(records),valid=sum(x['valid'] for x in trials),adverse=sum(x.get('adverse',False) for x in trials)),
  metrics=metrics,pareto=pareto_front(metrics) if complete else [],objectives=OBJECTIVES,
  pareto_scope='Empirical sample front only, not statistically certified dominance or mission reliability',
  trial_results=trials,manifest_sha256=hashes([plan/'manifest.json',Path(__file__)])
 )
 write_json(out,report);return report

def main():
 p=argparse.ArgumentParser(description=__doc__);sub=p.add_subparsers(dest='command',required=True)
 g=sub.add_parser('golden');g.add_argument('--benchmarks',type=Path,required=True);g.add_argument('--work',type=Path,required=True);g.add_argument('--first',type=int,default=64);g.add_argument('--last',type=int,default=512)
 q=sub.add_parser('plan');q.add_argument('--benchmarks',type=Path,required=True);q.add_argument('--golden',type=Path,required=True);q.add_argument('--out',type=Path,required=True);q.add_argument('--samples',type=int,default=8);q.add_argument('--seed',type=int,default=20261122);q.add_argument('--first',type=int,default=64);q.add_argument('--last',type=int,default=512);q.add_argument('--horizon',type=int,default=12000)
 q=sub.add_parser('run');q.add_argument('--plan',type=Path,required=True);q.add_argument('--work',type=Path,required=True)
 q=sub.add_parser('analyze');q.add_argument('--plan',type=Path,required=True);q.add_argument('--run',type=Path,required=True);q.add_argument('--out',type=Path,required=True)
 a=p.parse_args()
 if a.command=='golden':return golden(a.benchmarks.resolve(),a.work.resolve(),a.first,a.last)
 if a.command=='plan':
  m=make_plan(a.benchmarks.resolve(),a.golden.resolve(),a.out.resolve(),a.samples,a.seed,a.first,a.last,a.horizon);print('Planned',len(m['trials']),'paired policy trials');return 0
 if a.command=='run':
  plan=a.plan.resolve();m=json.loads((plan/'manifest.json').read_text())
  rc=subprocess.run([sys.executable,PORT/'scripts/run_questa.py','--cases',plan/'cases.txt','--images',Path(m['benchmarks'])/'images','--fpga-model','--work',a.work.resolve()]).returncode
  if rc not in (0,1):return rc
  report=analyze(plan,a.work.resolve(),a.work.resolve()/'mc-results.json')
 else:report=analyze(a.plan.resolve(),a.run.resolve(),a.out.resolve())
 print('ANALYSIS_VALID',report['analysis_valid'],'counts',report['counts'],'empirical Pareto',report['pareto'])
 return int(not report['analysis_valid'])
if __name__=='__main__':raise SystemExit(main())
