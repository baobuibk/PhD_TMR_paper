#!/usr/bin/env python3
"""Summarize all stored-state FI outcomes, including latent/failed/invalid trials."""
import argparse
from collections import Counter,defaultdict
import csv
import json
from pathlib import Path
from statistics import median


def target(row):
    inj=row.get('injection',{})
    return inj.get('target','missing')+'-'+inj.get('reg','missing')


def summarize(report):
    tests=report['tests']
    assert report['cases']==len(tests)==len({r['tag'] for r in tests})
    counts=Counter(r['classification'] for r in tests)
    assert dict(counts)==report['counts']
    by_target=defaultdict(Counter);by_workload=defaultdict(Counter)
    timing=[];faults=[]
    for row in tests:
        by_workload[row['workload']][row['classification']]+=1
        if not row['fault']:continue
        label=target(row);by_target[label][row['classification']]+=1
        fi=row.get('fi',{});inj=row.get('injection',{})
        rec=dict(tag=row['tag'],workload=row['workload'],target=label,classification=row['classification'],
                 functional_pass=row['functional_pass'],testbench_pass=row['testbench_pass'],
                 confirmed=inj.get('confirmed','0'),core=inj.get('core',''),bit=inj.get('bit',''),
                 injection_cycle=inj.get('cycle',''),pre=inj.get('pre',''),post=inj.get('post',''),observed=inj.get('observed',''),
                 cycles=row.get('benchmark',{}).get('cycles',''),detection_cycles='',recovery_cycles='',recoveries=fi.get('rcv_count',''),
                 final_agreement=fi.get('agree',''),periodic_misses=sum(int(f['miss']) for f in row.get('frames',[])),log=row.get('log',''))
        if int(fi.get('det_cyc',-1))>=0:
            rec['detection_cycles']=int(fi['det_cyc'])-int(fi['inj_cyc'])
            assert rec['detection_cycles']>=0
        if int(fi.get('rcv_done',-1))>=0:
            rec['recovery_cycles']=int(fi['rcv_done'])-int(fi['rcv_start'])
            assert rec['recovery_cycles']>=0
        faults.append(rec)
    for key in ('detection_cycles','recovery_cycles'):
        values=[r[key] for r in faults if r[key]!='']
        timing.append(dict(metric=key,samples=len(values),min=min(values) if values else None,median=median(values) if values else None,max=max(values) if values else None))
    return dict(cases=len(tests),fault_trials=len(faults),counts=dict(counts),by_target=dict(by_target),by_workload=dict(by_workload),timing=timing,
                confirmed=sum(r['confirmed']=='1' for r in faults),functional_pass=report['functional_pass'],testbench_pass=report['testbench_pass']),faults


def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('results',type=Path,nargs='+');p.add_argument('--plots',action='store_true');a=p.parse_args()
    reports=[json.loads(path.read_text()) for path in a.results]
    tests=[row for report in reports for row in report['tests']]
    report=dict(cases=len(tests),counts=dict(Counter(r['classification'] for r in tests)),
                functional_pass=sum(r['functional_pass'] for r in tests),testbench_pass=sum(r['testbench_pass'] for r in tests),
                tests=tests,sources=[str(path) for path in a.results])
    summary,rows=summarize(report)
    summary['sources']=report['sources']
    out=a.results[0].parent/'analysis';out.mkdir(exist_ok=True)
    (out/'combined-results.json').write_text(json.dumps(report,indent=2)+'\n')
    (out/'summary.json').write_text(json.dumps(summary,indent=2)+'\n')
    with (out/'trials.csv').open('w',newline='') as stream:
        writer=csv.DictWriter(stream,fieldnames=list(rows[0]) if rows else ['tag']);writer.writeheader();writer.writerows(rows)
    if a.plots and rows:
        import matplotlib
        matplotlib.use('Agg')
        import matplotlib.pyplot as plt
        plt.rcParams.update({'font.size':10,'svg.fonttype':'none'})
        labels=list(summary['by_target'])
        categories=list(dict.fromkeys(r['classification'] for r in rows))
        fig,ax=plt.subplots(figsize=(10,5));bottom=[0]*len(labels)
        colors={'detected_recovered':'#2ca02c','masked_or_overwritten':'#4c78a8','latent_state_error':'#f2a541','invalid':'#808080','silent_output_failure':'#d62728','detected_failure':'#c44e52','timeout':'#8c564b'}
        for cat in categories:
            vals=[summary['by_target'][label].get(cat,0) for label in labels]
            ax.bar(labels,vals,bottom=bottom,label=cat,color=colors.get(cat))
            bottom=[b+v for b,v in zip(bottom,vals)]
        ax.set(ylabel='Directed fault trials (count)',title='G5 stored-state fault outcomes — all trials retained')
        ax.legend(loc='upper left',bbox_to_anchor=(1,1));ax.tick_params(axis='x',rotation=25)
        fig.tight_layout()
        for ext in ('svg','png'):fig.savefig(out/('state-outcomes.'+ext),dpi=180)
        plt.close(fig)
    print(json.dumps(summary,indent=2))

if __name__=='__main__':main()
