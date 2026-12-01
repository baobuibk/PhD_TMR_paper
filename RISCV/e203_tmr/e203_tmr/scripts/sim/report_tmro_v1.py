#!/usr/bin/env python3
"""Publish actual V1 runs; retain superseded failures and check PI independently.

No old F-2H campaign is silently attributed to this CPU revision. A corrected
firmware oracle may replace a case only with an explicit, retained rerun record.
"""
import gzip
import hashlib
import json
from pathlib import Path
import re
import shutil
from collections import Counter
from report_f2_followup import oracle, records, digital_wave, control_plot
from run_tmro_validation import snapshot

ROOT = Path(__file__).resolve().parents[2]
DOCS = ROOT.parents[2]/'docs'
BASE = ROOT/'build/tmro-v1'
DEST = DOCS/'data/tmro-v1'
FIG = DOCS/'img/tmro-v1'


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def fields(line):
    return dict(re.findall(r'(\w+)=([^ ]+)', line.strip()))


def preserve(path, target):
    target.parent.mkdir(parents=True, exist_ok=True)
    if path.suffix == '.csv':
        target=target.with_suffix('.csv.gz')
        target.write_bytes(gzip.compress(path.read_bytes(), mtime=0))
    else:
        shutil.copy2(path, target)


def checked_case(directory, case, images, profile, mode):
    group, tag, image, plusargs = case
    logs=list((directory/'logs').glob(tag+'_*.log'))
    if len(logs)!=1: raise RuntimeError(f'Missing/ambiguous log: {directory}/{tag}')
    log=logs[0]; text=log.read_text()
    errors=[]
    if 'TEST_PASS' not in text or 'TEST_FAIL' in text: errors.append('simulator verdict')
    if group=='arch' and '[SIGNATURE] PASS' not in text: errors.append('architectural signature')
    restores=[fields(line) for line in re.findall(r'^\[TMRO-RESTORE\] (.*)$',text,re.M)]
    if profile=='tmro' and mode=='tmr':
        if any(r['csr_writes']!='16' or r['csr_mask']!='ffff' for r in restores): errors.append('restore inventory')
    item=dict(group=group,tag=tag,image=image,plusargs=plusargs,profile=profile,core=mode,
              log_sha256=sha(log),image_sha256=sha(images/(image+'.riscv.verilog')),
              restore_sequences=restores,host_errors=errors,
              fi_results=re.findall(r'^\[FI-RESULT\].*$',text,re.M))
    label=profile+'-'+mode+'/'+directory.parent.name+'-'+directory.name
    preserve(log, DEST/label/log.name)
    if group in {'followup','followup_spi'}:
        base=directory/'followup'
        result=re.findall(r'^\[FOLLOWUP-RESULT\] (.*)$',text,re.M)
        if len(result)!=1: errors.append('follow-up result absent')
        metrics=fields(result[0]) if result else {}
        item['metrics']=metrics
        mutations=[fields(s) for s in re.findall(r'^\[FOLLOWUP-INJECT\] (.*)$',text,re.M)]
        for mutation in mutations:
            if int(mutation['pre'],16)^int(mutation['post'],16)!=1<<int(mutation['bit']):
                errors.append('SEU mutation mismatch')
        item['confirmed_seus']=mutations
        expected,checksum=oracle()
        if metrics.get('signature')=='1':
            sig=(base/(tag+'.sig')).read_text().splitlines()
            if len(sig)!=33: errors.append('PI signature length')
            for i,line in enumerate(sig[:32]):
                words=line.split()
                if int(words[0])!=i or [int(w,16) for w in words[1:]]!=[expected[i]]*3+[0x55aa33cc]*3:
                    errors.append('PI signature '+str(i))
            if sig and [int(w,16) for w in sig[-1].split()[1:]]!=[checksum]*3: errors.append('PI checksum')
            gpio=records(base/(tag+'-gpio.csv'))
            boot=max(int(r['boot']) for r in gpio)
            actual=[r for r in gpio if int(r['boot'])==boot]
            if len(actual)!=32: errors.append('PI pad output count')
            for i,r in enumerate(actual):
                if i>=32 or int(r['index'])!=i or int(r['pad'])!=expected[i] or int(r['command'])!=expected[i]:
                    errors.append('PI actual pad '+str(i))
            if not 0<int(metrics['response'])<=int(metrics['deadline']): errors.append('PI deadline')
            item['independent_pi_oracle']=True
            if profile=='tmro' and tag=='f2-control-rf-single':
                control_plot(FIG/'pi-outputs.svg',expected,[int(r['pad']) for r in actual])
        elif tag!='f2-flash-bad-image': errors.append('required PI signature absent')
        item['evidence_kind']='LATENT_OBSERVATION' if metrics.get('outcome')=='LATENT_CSR' else 'REQUIREMENT_CHECK'
        for suffix in ['.csv','-gpio.csv','.sig']:
            p=base/(tag+suffix)
            if p.exists():
                preserve(p, DEST/label/p.name)
                item.setdefault('artifacts_sha256',{})[p.name]=sha(p)
        if profile=='tmro' and tag in {'f2-control-rf-single','f2-rf-double-gap8'}:
            trace=records(base/(tag+'.csv'))
            events=[r for r in trace if r['critical']=='1' or int(r['injections'])>0]
            if events:
                start=max(float(trace[0]['time_ns']),float(events[0]['time_ns'])-100)
                end=min(float(trace[-1]['time_ns']),start+11000)
                digital_wave(FIG/(tag+'.svg'),trace,'V1 measured control/recovery: '+tag,
                             ['critical','injections','claim','recover','restore','done','safe','reset','state','gpio'],start,end)
            if tag=='f2-rf-double-gap8':
                fatal=next(float(r['time_ns']) for r in trace if r['state']=='1')
                digital_wave(FIG/(tag+'-zoom.svg'),trace,'V1 observable fatal: isolation precedes operational reset',
                             ['critical','injections','pair','suspect','safe','reset','state','gpio'],fatal-80,fatal+180)
    if group=='bench':
        result=re.findall(r'^\[BENCH-RESULT\] (.*)$',text,re.M)
        if len(result)!=1: errors.append('benchmark result')
        item['metrics']=fields(result[0]) if result else {}
        item['frames']=[fields(s) for s in re.findall(r'^\[BENCH-FRAME\] (.*)$',text,re.M)]
        frame_sigs=[fields(s) for s in re.findall(r'^\[BENCH-FRAME-SIG\] (.*)$',text,re.M)]
        if any(s['match']!='1' for s in frame_sigs): errors.append('periodic signature')
        item['deadline_misses']=sum(int(s['miss']) for s in item['frames'])
        item['frame_signature_words']=len(frame_sigs)
        if '+BENCH_FRAME_CRC=' in plusargs:
            expected_words=len(item['frames'])*4*(1 if mode=='single' else 3)
            if len(frame_sigs)!=expected_words: errors.append('periodic signature word count')
    if group=='safety':
        trace=directory/'safety'/(tag+'.csv')
        if not trace.exists(): errors.append('safety trace missing')
        else:
            preserve(trace,DEST/label/trace.name)
            item.setdefault('artifacts_sha256',{})[trace.name]=sha(trace)
    for signature in (directory/'signatures').glob(tag+'_*.sig'):
        preserve(signature,DEST/label/signature.name)
        item.setdefault('artifacts_sha256',{})[signature.name]=sha(signature)
    reference=images/(image+'.reference')
    if reference.exists():
        preserve(reference,DEST/label/reference.name)
        item.setdefault('artifacts_sha256',{})[reference.name]=sha(reference)
    item['verdict']='PASS' if not errors else 'FAIL'
    return item


def util(path):
    txt=path.read_text()
    def get(name):
        m=re.search(r'^\|\s*'+re.escape(name)+r'\*?\s*\|\s*([\d.]+)',txt,re.M)
        if not m: raise RuntimeError(f'{name} missing: {path}')
        return float(m[1])
    return dict(lut=get('Slice LUTs'),ff=get('Slice Registers'),bram=get('Block RAM Tile'),dsp=get('DSPs'))


def main():
    DEST.mkdir(parents=True,exist_ok=True);FIG.mkdir(parents=True,exist_ok=True)
    work=BASE/'validation'
    provenance=json.loads((work/'provenance.json').read_text())
    driver=json.loads((work/'driver-result.json').read_text())
    if driver['source_changed_during_run']: raise RuntimeError(driver['source_changed_during_run'])
    all_cases=[]
    for job in provenance['jobs']:
        directory=work/job['name']
        summaries=list(directory.glob('summary_*.txt'))
        if len(summaries)!=1 or '# total:' not in summaries[0].read_text(): raise RuntimeError('incomplete '+job['name'])
        for case in job['cases']:
            all_cases.append(checked_case(directory,case,Path(job['images']),job['profile'],job['core']))
    # Preserve initial oracle mismatch, with the exact independent corrected run.
    corrections=[]
    for mode in ['single','tmr']:
        directory=BASE/'csr-id-rerun'/mode
        if directory.exists():
            revised=checked_case(directory,['cpu','cpu-csr-id','cpu-csr-id','+TB_TIMEOUT_NS=1000000'],
                                 BASE/'csr-id-images/images','tmro',mode)
            original=next(r for r in all_cases if r['profile']=='tmro' and r['core']==mode and r['tag']=='cpu-csr-id')
            corrections.append(dict(reason='Old test expected RV32IMAC misa 0x40001105; V1 requires 0x40001104.',
                                    original=original,rerun=revised))
            all_cases[all_cases.index(original)]=revised
    allowed_oracle_failures={'single/shard-0','tmr/shard-0'} if len(corrections)==2 else set()
    for status in driver['statuses']:
        if status['exit_code'] and (status['exit_code']!=1 or status['name'] not in allowed_oracle_failures):
            raise RuntimeError('Unexplained validation exit: '+str(status))
    benchmarks=[]
    bwork=BASE/'benchmarks'
    bprov=json.loads((bwork/'provenance.json').read_text())
    bdriver=json.loads((bwork/'driver-result.json').read_text())
    if any(j['exit_code'] for j in bdriver): raise RuntimeError('benchmark tool/test failure')
    immutable=('rtl/','tb/','filelist/')
    changed=[name for name,h in provenance['source_sha256'].items()
             if name.startswith(immutable) and sha(ROOT/name)!=h]
    if changed: raise RuntimeError('Hardware changed since campaign: '+str(changed))
    for job in bprov['jobs']:
        for case in job['cases']:
            benchmarks.append(checked_case(Path(job['directory']),case,BASE/'bench-images/images',job['profile'],job['core']))
    implementations=[]
    for profile in ['e203','tmro']:
        for mode in ['single','tmr']:
            d=BASE/'implementation'/(profile+'-'+mode)
            route=(d/'route-status.rpt').read_text()
            def net_count(label):
                match=re.search(re.escape(label)+r'\.+\s*:\s*(\d+)',route)
                if not match: raise RuntimeError('route status absent: '+label)
                return int(match[1])
            if net_count('# of nets with routing errors')!=0 or net_count('# of routable nets')!=net_count('# of fully routed nets'):
                raise RuntimeError('routing incomplete '+str(d))
            timing=(d/'timing.rpt').read_text()
            m=re.search(r'WNS\(ns\)\s+TNS\(ns\).*?\n\s*-+.*?\n\s*([\d.-]+)\s+([\d.-]+)\s+\d+\s+\d+\s+([\d.-]+)',timing,re.S)
            if not m: raise RuntimeError('timing summary missing '+str(d))
            row=dict(profile=profile,core=mode,top='e203_cpu_top',part='xc7k325tffg900-2',clock_ns=20,
                     synthesis=util(d/'synthesis-utilization.rpt'),routed=util(d/'routed-utilization.rpt'),
                     wns_ns=float(m[1]),tns_ns=float(m[2]),whs_ns=float(m[3]),replicas=(d/'replicas.txt').read_text())
            for name in ['synthesis-utilization.rpt','synthesis-hierarchy.rpt','routed-utilization.rpt','route-status.rpt','timing.rpt','replicas.txt']:
                preserve(d/name,DEST/'implementation'/(profile+'-'+mode)/name)
            row['reports_sha256']={p.name:sha(p) for p in d.glob('*.rpt')}
            implementations.append(row)
    inventory=Counter((r['profile'],r['core']) for r in all_cases)
    result=dict(scope='New V1 regression, matched benchmarks and CPU OOC implementation; no board/power/radiation claims.',
                cases=all_cases,counts={p+'-'+m:n for (p,m),n in inventory.items()},
                group_counts=dict(Counter(r['group'] for r in all_cases if r['profile']=='tmro' and r['core']=='tmr')),
                oracle_corrections=corrections,benchmarks=benchmarks,implementations=implementations,
                source_sha256=provenance['source_sha256'],excluded_positive_atomic=provenance['excluded_v1_atomic'],
                initial_driver=driver,benchmark_driver=bdriver,
                final_source_sha256=snapshot(),
                post_campaign_source_changes=[name for name,h in provenance['source_sha256'].items() if sha(ROOT/name)!=h],
                v1_restoration_sequences=sum(len(r['restore_sequences']) for r in all_cases if r['profile']=='tmro' and r['core']=='tmr'))
    (DEST/'results.json').write_text(json.dumps(result,indent=2)+'\n')
    (DEST/'validation.json').write_text(json.dumps(dict(cases=all_cases,counts=result['counts'],
        oracle_corrections=corrections,initial_driver=driver),indent=2)+'\n')
    (DEST/'benchmarks.json').write_text(json.dumps(dict(cases=benchmarks,driver=bdriver),indent=2)+'\n')
    for source,name in [(work/'provenance.json','validation-provenance.json'),(bwork/'provenance.json','benchmark-provenance.json'),
                        (BASE/'isa/build-manifest-all.json','firmware-build.json'),
                        (BASE/'bench-images/build-manifest.json','benchmark-build.json'),
                        (BASE/'csr-id-images/build-manifest.json','corrected-csr-id-build.json'),
                        (BASE/'csr-id-rerun-provenance.json','corrected-csr-id-provenance.json'),
                        (BASE/'rebuild-equivalence.json','rebuild-equivalence.json'),
                        (BASE/'rebuilt/images-manifest.json','rebuilt-images.json'),
                        (BASE/'rebuilt/isa/build-manifest.json','rebuilt-firmware.json'),
                        (BASE/'tooling-smoke/provenance.json','tooling-provenance.json'),
                        (BASE/'tooling-smoke/results.json','tooling-driver.json')]: preserve(source,DEST/name)
    smoke=[]
    smoke_cases=[line.split('|') for line in (ROOT/'sim/cases.txt').read_text().splitlines()
                 if line.startswith(('cpu|cpu-csr-id|','cpu|cpu-tmro-profile|'))]
    for mode in ['single','tmr']:
        directory=BASE/'tooling-smoke'/mode
        summaries=list(directory.glob('summary_*.txt'))
        if len(summaries)!=1 or '# total: 2 PASS, 0 FAIL' not in summaries[0].read_text():
            raise RuntimeError('profile smoke incomplete: '+mode)
        smoke += [checked_case(directory,case,BASE/'rebuilt/images','tmro',mode) for case in smoke_cases]
    if len(smoke)!=4 or any(row['verdict']!='PASS' for row in smoke): raise RuntimeError('profile smoke failure')
    (DEST/'tooling-results.json').write_text(json.dumps(dict(cases=smoke,passed=4),indent=2)+'\n')
    errors=[(r['profile'],r['core'],r['tag'],r['host_errors']) for r in all_cases+benchmarks if r['verdict']!='PASS']
    print(json.dumps(dict(counts=result['counts'],groups=result['group_counts'],restore_sequences=result['v1_restoration_sequences'],errors=errors),indent=2))
    return bool(errors)


if __name__=='__main__': raise SystemExit(main())
