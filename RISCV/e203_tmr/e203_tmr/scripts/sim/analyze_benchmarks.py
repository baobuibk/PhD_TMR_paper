#!/usr/bin/env python3
"""Validate and summarize deterministic G5 trials (not statistical fault coverage)."""
import argparse
import csv
import json
import re
from pathlib import Path
from statistics import median

MODES = ('immediate', 'irq', 'watchdog')
NAMES = ('crc', 'fir', 'matrix', 'sort', 'copy', 'periodic', 'coremark')

def span(values):
    return dict(min=min(values), median=median(values), max=max(values))

def write_csv(path, rows):
    if rows:
        with path.open('w', newline='') as stream:
            writer = csv.DictWriter(stream, fieldnames=list(rows[0]))
            writer.writeheader()
            writer.writerows(rows)

def analyze(report):
    tests = report['tests']
    invalid = [r['tag'] for r in tests if r['result'] != 'PASS']
    if report['cases'] != len(tests) or report['passed'] != len(tests):
        raise ValueError('Campaign counters disagree with trial records')
    if invalid or any(report['statuses']):
        raise ValueError(f'Incomplete/failed campaign: {invalid}; runner statuses={report["statuses"]}')
    if len({r['period_ns'] for r in tests}) != 1 or any(r['period_ns'] <= 0 or r['cycles'] <= 0 for r in tests):
        raise ValueError('Invalid or inconsistent CPU clock/region timing')
    by_tag = {r['tag']: r for r in tests}
    if len(by_tag) != len(tests):
        raise ValueError('Duplicate trial tags')
    for r in tests:
        if abs(r['elapsed_ns'] - r['cycles'] * r['period_ns']) > 0.01:
            raise ValueError(f'Clock/time mismatch: {r["tag"]}')
        frames = r['frames_detail']
        if r['frames'] != len(frames):
            raise ValueError(f'Frame counter mismatch: {r["tag"]}')
        if r['workload'] == 'periodic' and [f['index'] for f in frames] != list(range(5)):
            raise ValueError(f'Invalid frame sequence: {r["tag"]}')
        for f in frames:
            if f['response'] != f['cycles'] + f['jitter'] or f['jitter'] < 0 or f['miss'] != int(f['response'] > f['deadline']):
                raise ValueError(f'Inconsistent frame timing: {r["tag"]}')
    clean, trials, periodic = [], [], []
    for name in NAMES:
        if name+'-single' not in by_tag:
            continue
        single = by_tag[name+'-single']['cycles']
        tmr = by_tag[name+'-tmr']['cycles']
        for config in ('single', 'tmr', 'scrub', 'irq-clean', 'watchdog-clean'):
            r = by_tag.get(name+'-'+config)
            if r:
                clean.append(dict(workload=name, config=config, cycles=r['cycles'], elapsed_ns=r['elapsed_ns'], vs_single_pct=100*(r['cycles']/single-1), vs_tmr_pct=100*(r['cycles']/tmr-1)))
    for r in tests:
        tag = r['tag']
        matched = re.search(r'-(immediate|irq|watchdog)-c[012]-t[0-9]+$', tag)
        mode = matched[1] if matched else None
        if mode:
            baseline = by_tag[r['workload'] + ('-tmr' if mode == 'immediate' else '-'+mode+'-clean')]['cycles']
            fi = r['fi']
            inj, det, start, done = [int(fi[k]) for k in ('inj_cyc', 'det_cyc', 'rcv_start', 'rcv_done')]
            if not inj <= det <= start <= done or int(fi['rcv_count']) != 1:
                raise ValueError(f'Invalid recovery timestamps: {tag}')
            trials.append(dict(tag=tag, workload=r['workload'], mode=mode, cycles=r['cycles'], baseline_cycles=baseline, delta_cycles=r['cycles']-baseline, overhead_pct=100*(r['cycles']/baseline-1), detection_cycles=det-inj, wait_cycles=start-det, recovery_cycles=done-start, unrepaired_cycles=done-inj))
        for f in r['frames_detail']:
            periodic.append(dict(tag=tag, config=mode or tag.removeprefix('periodic-'), **f))
    if len({r['deadline'] for r in periodic}) > 1:
        raise ValueError('Mixed deadlines in one campaign')
    groups=[]
    for name in NAMES:
        for mode in MODES:
            rows=[r for r in trials if r['workload']==name and r['mode']==mode]
            if rows:
                groups.append(dict(workload=name, mode=mode, trials=len(rows), **{key:span([r[key] for r in rows]) for key in ('delta_cycles','overhead_pct','detection_cycles','wait_cycles','recovery_cycles','unrepaired_cycles')}))
    frames=[]
    for config in dict.fromkeys(r['config'] for r in periodic):
        rows=[r for r in periodic if r['config']==config]
        frames.append(dict(config=config, jobs=len(rows), misses=sum(r['miss'] for r in rows), **{key:span([r[key] for r in rows]) for key in ('cycles','response','jitter')}, deadline=rows[0]['deadline']))
    return dict(cases=len(tests), passed=len(tests), clock_period_ns=sorted(set(r['period_ns'] for r in tests)), clean=clean, recovery=groups, periodic=frames), trials, periodic

def plot(out, summary, trials, periodic):
    import matplotlib
    matplotlib.use('Agg')
    import matplotlib.pyplot as plt
    plt.rcParams.update({'font.size':10, 'svg.fonttype':'none'})
    def save(fig, name):
        fig.tight_layout()
        for ext in ('svg','png'):
            fig.savefig(out/(name+'.'+ext), dpi=180)
        plt.close(fig)
    fig, ax = plt.subplots(figsize=(8,4))
    names=[n for n in NAMES[:5] if any(r['workload']==n for r in summary['clean'])]; width=.25
    for j,config in enumerate(('single','tmr','scrub')):
        values=[next(r for r in summary['clean'] if r['workload']==n and r['config']==config)['vs_single_pct']+100 for n in names]
        ax.bar([i+(j-1)*width for i in range(len(names))],values,width,label=config)
    ax.set(xticks=range(len(names)),xticklabels=names,ylabel='Cycles / single-core cycles (%)',title='Identical kernel images; initialization excluded')
    ax.legend(); save(fig,'clean-cycles')
    fig,ax=plt.subplots(figsize=(9,4))
    names=[n for n in NAMES[:6] if any(r['workload']==n for r in summary['recovery'])]
    for j,mode in enumerate(MODES):
        rows=[next(r for r in summary['recovery'] if r['workload']==n and r['mode']==mode)['delta_cycles'] for n in names]
        centers=[r['median'] for r in rows]
        ax.errorbar([i+(j-1)*.18 for i in range(len(names))],centers,yerr=[[r['median']-r['min'] for r in rows],[r['max']-r['median'] for r in rows]],fmt='o',capsize=4,label=mode)
    ax.set(xticks=range(len(names)),xticklabels=names,ylabel='Completion overhead (cycles; symlog)',title='Median and range of 9 deterministic trials per mode/kernel')
    ax.set_yscale('symlog',linthresh=20)
    if trials:
        low=min(r['delta_cycles'] for r in trials)
        high=max(r['delta_cycles'] for r in trials)
        ax.set_ylim(min(0,low*1.5),max(20,high*1.5))
    ax.legend(); ax.axhline(0,color='gray',lw=.5);save(fig,'recovery-overhead')
    fig,ax=plt.subplots(figsize=(9,4))
    configs=('single','tmr','scrub','immediate','irq','watchdog')
    configs=[c for c in configs if any(r['config']==c for r in periodic)]
    for i,c in enumerate(configs):
        values=[r['response'] for r in periodic if r['config']==c]
        ax.scatter([i+(j%5-2)*.035 for j in range(len(values))],values,alpha=.55,s=22)
    if summary['periodic']:
        deadline=summary['periodic'][0]['deadline']
        ax.axhline(deadline,color='red',ls='--',label=f'Deadline ({deadline} cycles)')
    ax.set(xticks=range(len(configs)),xticklabels=configs,ylabel='Release-to-completion response (cycles)',title='Periodic CRC: individual jobs in selected configurations')
    ax.legend();save(fig,'periodic-response')

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('results',type=Path)
    parser.add_argument('--out',type=Path)
    parser.add_argument('--plots',action='store_true')
    args=parser.parse_args()
    out=args.out or args.results.parent/'analysis';out.mkdir(parents=True,exist_ok=True)
    report=json.loads(args.results.read_text())
    summary,trials,periodic=analyze(report)
    summary['source_report']=str(args.results)
    summary['build']=report['build']
    (out/'summary.json').write_text(json.dumps(summary,indent=2)+'\n')
    write_csv(out/'clean.csv',summary['clean'])
    write_csv(out/'recovery-trials.csv',trials)
    write_csv(out/'periodic-jobs.csv',periodic)
    if args.plots:plot(out,summary,trials,periodic)
    print(json.dumps({k:v for k,v in summary.items() if k not in ('build','source_report')},indent=2))

if __name__=='__main__':main()
