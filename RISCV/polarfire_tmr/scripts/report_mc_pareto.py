#!/usr/bin/env python3
"""Publish audited Monte Carlo pilot evidence and a publication figure.

Run with the documentation venv (matplotlib). Raw simulator outputs stay in build/.
"""
import argparse,csv,hashlib,json,re,shutil
from fractions import Fraction
from pathlib import Path
from mc_pareto import analyze,write_json,pareto_front

def exact_front(report,manifest):
 """Cross-check sample dominance with exact rational means from trial counts."""
 vectors={}
 for policy in manifest['policies']:
  groups={h:[x for x in report['trial_results'] if x['policy']==policy and x['workload']+'/'+x['stratum']==h] for h in manifest['weights']}
  weighted=lambda f:sum(Fraction(str(manifest['weights'][h]))*sum(f(x) for x in rows)/len(rows) for h,rows in groups.items())
  periodic=[rows for h,rows in groups.items() if h.startswith('periodic/')]
  vectors[policy]=dict(adverse_probability=weighted(lambda x:int(x['adverse'])),
   deadline_miss_probability=sum(Fraction(sum(x['deadline_miss'] for x in rows),len(rows)) for rows in periodic)/len(periodic),
   mean_completion_ratio=weighted(lambda x:Fraction(x['completion_cycles'],manifest['baselines'][x['workload']+'/'+policy]['cycles'])),
   mean_target_disagreement_cycles=weighted(lambda x:x['exposure_cycles']))
 return pareto_front(vectors)

def result_text(report,manifest):
 rows=report['trial_results'];n=len(rows)
 pairs=len({x['pair'] for x in rows})
 periodic_pairs=len({x['pair'] for x in rows if x['workload']=='periodic'})
 functional=sum(x['functional_pass'] for x in rows)
 latent=sum(x['classification']=='latent_state_error' for x in rows)
 censored=sum(x['exposure_censored'] for x in rows)
 interval=lambda item:f"{100*item['estimate']:.2f}% [{100*item['interval'][0]:.2f}, {100*item['interval'][1]:.2f}]"
 table=['| Policy | Adverse [95% CI] | Periodic miss [95% CI] | Completion/golden | Target disagreement (cycles) | Sample Pareto |',
        '|---|---|---|---|---|---|']
 for name,m in report['metrics'].items():
  table.append(f"| {name} | {interval(m['adverse_interval'])} | {interval(m['deadline_interval'])} | {m['mean_completion_ratio']:.6f} | {m['mean_target_disagreement_cycles']:.2f} | {'Yes' if name in report['pareto'] else 'No'} |")
 table='\n'.join(table)
 front=', '.join(report['pareto'])
 common=[m['classifications'] for m in report['metrics'].values()]
 breakdown=''
 if all(c==common[0] for c in common):
  c=common[0]
  breakdown=(f" Each policy yields {c.get('latent_state_error',0)} latent-state, {c.get('detected_recovered',0)} detected-and-recovered and {c.get('masked_or_overwritten',0)} masked-or-overwritten trials.")
 misses='; '.join(f"{name}: {sum(x['deadline_miss'] for x in rows if x['policy']==name and x['workload']=='periodic')}" for name in report['metrics'])
 paper=(f"All {n} planned policy trials have confirmed stored mutations at the requested relative offsets and complete acquisition/provenance records. Six clean controls pass. There are {pairs} sampled faults per policy ({periodic_pairs} periodic trials), not {n} independent faults per policy. Of the {n} executions, {functional} satisfy the functional oracle; {latent} are classified as latent-state errors. These endpoint counts overlap: output correctness does not establish repaired architectural state. Table VI reports weighted estimates for the declared mixture.\n\n"
  '**TABLE VI. PAIRED MONTE CARLO RECOVERY-POLICY PILOT ON THE SAME TMR-PLUS-ECC RTL.**\n\n'+table+'\n\n'+
  breakdown.strip()+f" Periodic trial deadline-miss counts are {misses}.\n\n"+
  f"The empirical nondominated set is {front}. It is computed using all four objectives, including both probabilities; the projection in Figure 9 does not define dominance by itself. There are {censored} truncated target-observation windows. Adverse and deadline intervals describe one endpoint/policy with stratum-wise Bonferroni correction. Their width reflects the small pilot; zero observed deadline misses would not establish a zero population probability. These data support a reproducible policy comparison and expose latent-state vulnerability, while broader target coverage and additional predeclared samples remain necessary. Area and power are unchanged design inputs rather than measured objectives of this policy sweep.")
 example=[x for x in rows if x['pair']=='crc-rf-0001']
 if len(example)==3:
  costs='; '.join(f"{x['policy']}: {x['completion_cycles']} completion cycles and {x['exposure_cycles']} target-disagreement cycles" for x in example)
  e=example[0]
  paper+=f"\n\nOne illustrative paired RF draw (CRC, core {e['core']}, x{e['reg']} bit {e['bit']}, offset {e['offset']}) yields "+costs+f". The observation horizon caps the last measure at {manifest['horizon']:,} cycles; it must not be interpreted as the complete restoration delay."
 docs=(f"Đã chạy đủ **{n} trial** từ {pairs} draw ghép cặp; **6/6 golden PASS**. Có **{functional}/{n}** execution qua functional oracle; **{latent}** trial có latent-state error. Hai con số có thể chồng lấp: đầu ra đúng vẫn có thể kèm CSR/RF sai. Không loại các trial này khỏi thống kê adverse.\n\n"+table+'\n\n'+
  f"Empirical Pareto: **{front}**. Có {censored} cửa sổ theo dõi bị cắt ngắn. Khoảng tin cậy rộng vì chỉ có 8 draw mỗi tầng; chưa chứng nhận một policy trội ở mức tổng thể.\n\n![Xác suất và Pareto projection](img/monte-carlo-pareto.svg)")
 return paper,docs

def publish(plan,run,out,figure,update_docs=False):
 out.mkdir(parents=True,exist_ok=True)
 report=analyze(plan,run,out/'results.json')
 if not report['analysis_valid']:raise ValueError('Incomplete or changed-source campaign; no publication')
 manifest=json.loads((plan/'manifest.json').read_text())
 rational_front=exact_front(report,manifest)
 if rational_front!=report['pareto']:raise ValueError('Floating-point sensitivity in Pareto ranking; inspect exact means')
 for name in ['manifest.json','populations.json.gz','cases.txt']:shutil.copy2(plan/name,out/name)
 columns=['tag','pair','workload','stratum','policy','target','reg','core','bit','offset','valid','classification','adverse','functional_pass','deadline_miss','completion_cycles','completion_ratio','exposure_cycles','exposure_censored','unknown_samples','detection_cycle','restore_start','restore_done','log_sha256']
 with (out/'trials.csv').open('w',newline='') as stream:
  writer=csv.DictWriter(stream,fieldnames=columns,extrasaction='ignore');writer.writeheader();writer.writerows(report['trial_results'])
 # Retain per-trial mutation/signature/frame evidence and acquisition provenance.
 details={}
 for row in report['trial_results']:
  details[row['tag']]=json.loads((run/row['tag']/'state-classification.json').read_text())
 write_json(out/'trial-evidence.json',details)
 signatures={row['tag']:(run/row['tag']/'signature.sig').read_text() for row in report['trial_results']}
 write_json(out/'signatures.json',signatures)
 bench=Path(manifest['benchmarks'])
 write_json(out/'reference-signatures.json',{w:(bench/'images'/('bench-'+w+'.reference')).read_text() for w in manifest['workloads']})
 for prefix,path in [('run',run),('golden',Path(manifest['golden']))]:
  for filename in ['manifest.json','results.json']:shutil.copy2(path/filename,out/(prefix+'-'+filename))
 write_json(out/'validation.json',dict(analysis_valid=True,counts=report['counts'],
  golden_passed=json.loads((out/'golden-results.json').read_text())['passed'],
  empirical_pareto=report['pareto'],exact_rational_pareto=rational_front,
  reporter_sha256=hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
  publication_sha256={p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(out.iterdir()) if p.is_file() and p.name!='validation.json'},
  scope=f"{len(report['trial_results'])} RTL policy trials / {len({x['pair'] for x in report['trial_results']})} paired draws, not radiation measurements or mission reliability"))
 import matplotlib
 matplotlib.use('Agg')
 import matplotlib.pyplot as plt
 plt.rcParams.update({'font.size':12,'svg.hashsalt':'mc-pareto-v1','font.family':'DejaVu Sans'})
 names=list(report['metrics']);colors=['#0072B2','#D55E00','#009E73']
 fig,axes=plt.subplots(1,3,figsize=(12,4.4),layout='constrained')
 for i,(name,color) in enumerate(zip(names,colors)):
  m=report['metrics'][name]
  for ax,key,title in [(axes[0],'adverse_interval','Adverse outcome probability'),(axes[1],'deadline_interval','Periodic deadline-miss probability')]:
   item=m[key];v=item['estimate'];lo,hi=item['interval']
   ax.errorbar(i,v,yerr=[[v-lo],[hi-v]],fmt='o',capsize=5,color=color)
   ax.set(title=title,ylim=(-.04,1.04),xticks=range(3),xticklabels=names)
   ax.grid(axis='y',alpha=.25)
  axes[2].scatter(m['mean_target_disagreement_cycles'],m['mean_completion_ratio'],color=color,s=75,label=name,
    marker='o' if name in report['pareto'] else 'x')
 axes[2].set(title='Four-objective Pareto projection',xlabel='Mean target disagreement (cycles)',ylabel='Mean completion / own golden')
 axes[2].ticklabel_format(axis='both',style='plain',useOffset=False)
 from matplotlib.ticker import FormatStrFormatter
 axes[2].yaxis.set_major_formatter(FormatStrFormatter('%.4f'))
 axes[2].grid(alpha=.25);axes[2].legend(fontsize=11)
 fig.suptitle(f"Seed {manifest['seed']}; {len({x['pair'] for x in report['trial_results']})} paired faults × 3 policies; conservative 95% intervals",fontsize=13)
 figure.parent.mkdir(parents=True,exist_ok=True)
 fig.savefig(figure,metadata={'Date':None});fig.savefig(figure.with_suffix('.pdf'),metadata={'CreationDate':None});plt.close(fig)
 if update_docs:
  root=Path(__file__).resolve().parents[3]
  paper,docs=result_text(report,manifest)
  for path,start,end,content in [(root/'docs/paper/draft.md','MC_PAPER_RESULTS_START','MC_PAPER_RESULTS_END',paper),
                                (root/'docs/monte-carlo-pareto-testing.md','MC_RESULTS_START','MC_RESULTS_END',docs)]:
   source=path.read_text();pattern=f'<!-- {start} -->.*?<!-- {end} -->'
   if len(re.findall(pattern,source,re.S))!=1:raise ValueError('Missing/duplicate publication markers: '+str(path))
   path.write_text(re.sub(pattern,lambda m:f'<!-- {start} -->\n{content}\n<!-- {end} -->',source,flags=re.S))
 print(json.dumps({'counts':report['counts'],'pareto':report['pareto'],'metrics':report['metrics']},indent=2))

if __name__=='__main__':
 p=argparse.ArgumentParser(description=__doc__)
 for flag in ['plan','run','out','figure']:p.add_argument('--'+flag,type=Path,required=True)
 p.add_argument('--update-docs',action='store_true',help='Replace marked results sections in the repository docs/paper')
 a=p.parse_args();publish(a.plan.resolve(),a.run.resolve(),a.out.resolve(),a.figure.resolve(),a.update_docs)
