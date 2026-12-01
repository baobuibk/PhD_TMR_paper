#!/usr/bin/env python3
"""Bounded symbolic stored-state FI on original E203 recovery/control RTL.

No production RTL edits. Yosys lowers/flattens RTL, then this script inserts XORs
on selected FF D bits (after their existing hold mux). At the active edge this
flips the normally stored next value, including when the FF would have held.
CEX inputs are replayed on ORIGINAL RTL with $deposit just after the same edge.
"""
import argparse, copy, hashlib, json, os, re, signal, subprocess, time
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
TOOLS=ROOT/'build/formal/tools/root/usr'
BLOCKS={
 'controller':('csr_triple_controller',['rtl/redundancy_cell/csr_triple_controller.sv'],{'state':'state_q','watchdog':'wd_cnt_q','enable':'hmr_enable_q'}, {'mon_state':'state_q','mon_wd':'wd_cnt_q'}),
 'shadow':('shadow_register',['rtl/redundancy_cell/shadow_reg.sv','rtl/redundancy_cell/e023_rf_shadow.sv','rtl/core/tmro_core_pkg.sv', 'rtl/redundancy_cell/e203_csr_shadow.sv','rtl/redundancy_cell/voter/TMR_voter.sv','rtl/redundancy_cell/voter/TMR_voter_detect.sv','rtl/redundancy_cell/voter/bitwise_TMR_voter.sv','rtl/general/sirv_gnrl_dffs.v'],{'freeze':'freeze_q','reset_count':'crst_cnt_q','restore_go':'restore_go_q','rf_done':'rf_done_seen_q','csr_done':'csr_done_seen_q','pc_issued':'pc_reload_issued_q','rf_index':'u_regfile_shadow.wr_cnt','csr_index':'u_csr_shadow.wr_cnt'}, {'mon_go':'restore_go_q','mon_rf_done':'done_rf','mon_csr_done':'done_csr'}),
 'scrubber':('tcm_scrubber',['rtl/redundancy_cell/tcm_scrubber.sv'],{'state':'state_q','outstanding':'x_outs_q','address':'word_q'}, {'mon_state':'state_q','mon_outs':'x_outs_q'})}
PINS={
 'controller':dict(PCLK='clk',PRESETn='reset_n',PADDR='paddr',PWDATA='pwdata',PWRITE="1'b1",PSEL='psel',PENABLE='penable',enable='enabled',o_hmr_irq='irq',PRDATA='prdata',error="{2'b0,request}",recover_done='done',hmr_claim='claim'),
 'shadow':dict(clk='clk',rst_n='reset_n',recover_en='recovery',i_hmr_quiet='quiet',i_resume_pc="32'h80000100",o_rf_we='rf_we',o_rf_waddr='rf_addr',o_rf_wdata='rf_data',o_csr_we='csr_we',o_csr_waddr='csr_addr',o_csr_wdata='csr_data',o_pc_ena='pc_ena',o_recover_done='done',o_core_rst='core_reset',o_restore_active='restore'),
 'scrubber':dict(clk='clk',rst_n='reset_n',scrub_en="1'b1",interval="16'd2",x_cmd_valid='xv',x_cmd_ready='xready',x_cmd_addr="16'h0040",x_cmd_read="1'b1",x_rsp_valid='xrv',x_rsp_ready='xrr',m_cmd_valid='mv',m_cmd_ready='mready',m_cmd_addr='ma',m_cmd_read='mr',m_rsp_valid='mrv',m_rsp_ready='mrr',scrub_rsp='scrub_rsp')}

def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def call(args,log,timeout=180):
    start=time.monotonic()
    with log.open('w') as f:
        proc=subprocess.Popen([str(x) for x in args],cwd=ROOT,env=ENV,stdout=f,stderr=subprocess.STDOUT,start_new_session=True)
        try:rc=proc.wait(timeout=timeout)
        except subprocess.TimeoutExpired:
            os.killpg(proc.pid,signal.SIGTERM);proc.wait();rc=124
    return rc,round(time.monotonic()-start,3)
def yosys(script,folder,name):
    path=folder/(name+'.ys');path.write_text(script+'\n')
    rc,_=call([TOOLS/'bin/yosys','-Q','-T','-s',path],folder/(name+'.log'))
    if rc:raise RuntimeError(f'Yosys failed: {folder/(name+".log")}')
def prepare(block,out):
    top,files,_,_=BLOCKS[block];raw=out/(block+'.json')
    yosys('read_verilog -sv -Irtl/core '+ ' '.join(files)+f'; hierarchy -check -top {top}; proc; flatten; write_json {raw}',out,block+'-lower')
    return json.loads(raw.read_text())
def instrument(raw,block,target,folder):
    top,_,targets,monitors=BLOCKS[block];j=copy.deepcopy(raw);m=j['modules'][top]
    path=targets[target];bits=m['netnames'][path]['bits'];width=len(bits)
    allbits=[b for n in m['netnames'].values() for b in n['bits'] if isinstance(b,int)]
    nxt=max(allbits)+1;mask=list(range(nxt,nxt+width));nxt+=width
    m['ports']['fi_mask']={'direction':'input','bits':mask};m['netnames']['fi_mask']={'hide_name':0,'bits':mask,'attributes':{}}
    hits={}
    # proc emits full-width $adff/$dff cells; no enable folding before mutation.
    for name,c in list(m['cells'].items()):
        if c['type'] not in ('$adff','$dff'):continue
        qs=c['connections']['Q'];ds=c['connections']['D']
        for i,q in enumerate(qs):
            if q not in bits:continue
            k=bits.index(q);assert k not in hits,(path,k)
            y=nxt;nxt+=1
            m['cells'][f'fi_xor_{k}']={'hide_name':0,'type':'$xor','parameters':{'A_SIGNED':'0','B_SIGNED':'0','A_WIDTH':format(1,'032b'),'B_WIDTH':format(1,'032b'),'Y_WIDTH':format(1,'032b')},'attributes':{},'port_directions':{'A':'input','B':'input','Y':'output'},'connections':{'A':[ds[i]],'B':[mask[k]],'Y':[y]}}
            ds[i]=y;hits[k]=name
    assert len(hits)==width,(path,width,hits)
    for port,net in monitors.items():m['ports'][port]={'direction':'output','bits':m['netnames'][net]['bits']}
    m['attributes'].pop('top',None);j['modules']={top+'_fi':m}
    mut=folder/'mutated.json';mut.write_text(json.dumps(j))
    yosys(f'read_json {mut}; write_verilog -noattr {folder/"mutated.v"}',folder,'export')
    (folder/'fault-map.json').write_text(json.dumps(dict(target=path,width=width,ff_cells=hits,model='XOR on FF D after hold mux; one active clock edge'),indent=2)+'\n')
    return width,path

def harness(raw,block,folder,width,enabled,mode,first,last):
    top=BLOCKS[block][0];ports=raw['modules'][top]['ports'];pins=PINS[block]
    connects=[]
    for p,s in ports.items():
        val=pins.get(p,"%d'b0"%len(s['bits']) if s['direction']=='input' else '')
        connects.append(f'.{p}({val})')
    orig=top+' dut ('+',\n'.join(connects)+');\n'
    for port,net in BLOCKS[block][3].items():orig+=f'assign {port}=dut.{net};\n'
    mut=top+'_fi dut ('+',\n'.join(connects)+',\n.fi_mask(fi_mask),'+','.join(f'.{p}({p})' for p in BLOCKS[block][3])+');'
    s=(ROOT/'formal'/f'{block}.sv').read_text()
    if block=='scrubber':s=s.replace('`include "common.svh"','`define COVER_CYCLE 28\n`include "common.svh"')
    # Keep a single monitor source for formal and simulator replay.
    definition=f'parameter FI_ENABLE={int(enabled)}, FI_WIDTH={width}, FI_FIRST={first}, FI_LAST={last}, MODE={mode};'
    s=re.sub(r'parameter FI_ENABLE=.*?;',definition,s)
    (folder/'common.svh').write_text((ROOT/'formal/common.svh').read_text())
    s=s.replace('`include "common.svh"', '`include "'+str(folder/'common.svh')+'"')
    (folder/'harness.sv').write_text(s.replace('// @DUT@',mut))
    (folder/'replay-harness.sv').write_text(s.replace('// @DUT@',orig))

def read_trace(path):
    ids={};scope=[];values={};frames=[];current=None
    for line in path.read_text().splitlines():
        t=line.split()
        if not t:continue
        if t[0]=='$scope':scope.append(t[2])
        elif t[0]=='$upscope':scope.pop()
        elif t[0]=='$var':ids[t[3]]='.'.join(scope+[t[4]])
        elif line.startswith('#'):
            if current is not None and current%10==0:frames.append(dict(values))
            current=int(line[1:])
        elif line.startswith('b') and len(t)==2:values[ids.get(t[1],t[1])]=t[0][1:]
        elif line[0] in '01xz' and line[1:] in ids:values[ids[line[1:]]]=line[0]
    if current is not None and current%10==0:frames.append(dict(values))
    return [{k.removeprefix('formal_top.'):v for k,v in f.items() if k.startswith('formal_top.') and '.' not in k.removeprefix('formal_top.')} for f in frames if 'formal_top.cycle' in f]

def replay(block,folder,path):
    frames=read_trace(folder/'trace.vcd')
    assert frames
    events=[];lines=[]
    for i,f in enumerate(frames):
        fire=int(f.get('fi_fire','0'),2);bit=int(f.get('fi_index','0'),2);env=int(f.get('env','0'),2)
        lines.append(f'env=8\'d{env}; fi_fire=1\'b{fire}; fi_index=8\'d{bit}; #4;')
        # At this point state and current inputs match the formal sample, before edge.
        expected=int(f.get('bad','0'),2)
        lines.append(f'if (bad !== 8\'d{expected}) $fatal(1,"replay mismatch at step {i}: bad=%h expected={expected:02x}",bad);')
        lines.append('clk=1; #1;')
        if fire:
            events.append(dict(step=i,bit=bit,target=path))
            lines.append(f'pre=top.dut.{path}; if (^pre === 1\'bx) $fatal(1,"unknown target"); $deposit(top.dut.{path}, pre ^ (32\'h1 << {bit})); #0.1; if (top.dut.{path} !== (pre ^ (32\'h1 << {bit}))) $fatal(1,"injection readback failed"); $display("REPLAY_INJECT step={i} target={path} bit={bit} pre=%h post=%h",pre,top.dut.{path});')
        lines.append('#5; clk=0;')
    expected_count=int('parameter FI_ENABLE=1,' in (folder/'replay-harness.sv').read_text())
    assert len(events)==expected_count,events
    lines.append('$display("REPLAY_PASS counterexample reproduced on original RTL"); $finish;')
    tb='''`timescale 1ns/1ps
module replay_tb;
reg clk=0,fi_fire=0;reg[7:0] fi_index=0,env=0;wire[7:0] bad;reg[31:0] pre;
formal_top top(.clk(clk),.fi_fire(fi_fire),.fi_index(fi_index),.env(env),.bad(bad));
initial begin $dumpfile("'''+str(folder/'replay.vcd')+'''");$dumpvars(0,replay_tb);
'''+ '\n'.join(lines)+'\nend\nendmodule\n'
    (folder/'replay_tb.sv').write_text(tb)
    files=list(BLOCKS[block][1])
    if block=='controller':
        # Icarus 11 rejects enum-valued ternaries; equivalent if/else only.
        original=(ROOT/files[0]).read_text()
        old='state_d = rcv_mode_q ? ST_WAIT_CLAIM : ST_RECOVER;'
        assert original.count(old)==1
        compat=folder/'controller-iverilog.sv'
        compat.write_text(original.replace(old,'if (rcv_mode_q) state_d = ST_WAIT_CLAIM; else state_d = ST_RECOVER;'))
        files=[compat]
    if block=='shadow':
        rf=ROOT/'rtl/redundancy_cell/e023_rf_shadow.sv'
        compat=folder/'rf-iverilog.sv'
        compat.write_text(rf.read_text().replace('localparam int unsigned WR_LAST_INT','localparam integer WR_LAST_INT'))
        files=[compat if str(f)=='rtl/redundancy_cell/e023_rf_shadow.sv' else f for f in files]
    ivl=TOOLS/'lib/x86_64-linux-gnu/ivl'  
    args=[TOOLS/'bin/iverilog','-B',ivl,'-g2012','-DDISABLE_SV_ASSERTION','-s','replay_tb','-I',ROOT/'formal','-I',ROOT/'rtl/core','-o',folder/'replay.vvp',folder/'replay-harness.sv',folder/'replay_tb.sv',*files]
    rc,_=call(args,folder/'replay-compile.log')
    if not rc:rc,_=call([TOOLS/'bin/vvp','-M',ivl,folder/'replay.vvp'],folder/'replay.log')
    return dict(status='PASS' if rc==0 else 'ERROR',events=events,returncode=rc,violation_mask=int(frames[-1].get('bad','0'),2))

def main():
    global ENV
    a=argparse.ArgumentParser();a.add_argument('--only',default='*');a.add_argument('--timeout',type=int,default=180);a.add_argument('--out',type=Path);a.add_argument('--replay-only',type=Path);args=a.parse_args()
    import fnmatch
    ENV=dict(os.environ,PATH=str(TOOLS/'bin')+os.pathsep+os.environ['PATH'],PYTHONPATH=str(TOOLS/'share/yosys'))
    if args.replay_only:
        out=args.replay_only.resolve();results=json.loads((out/'results.json').read_text())
        for row in results:
            if row['status']=='COUNTEREXAMPLE':
                row['replay']=replay(row['block'],out/row['tag'],row['target']);print(row['tag'],row['replay'],flush=True)
        (out/'results.json').write_text(json.dumps(results,indent=2)+'\n')
        (out/'replay-provenance.json').write_text(json.dumps({'runner_sha256':sha(Path(__file__))},indent=2)+'\n')
        return int(any(r.get('replay',{}).get('status')=='ERROR' for r in results))
    out=(args.out or ROOT/'build/formal/runs'/time.strftime('%Y%m%d_%H%M%S')).resolve();out.mkdir(parents=True,exist_ok=True)
    cases=[]
    for block,(_,_,targets,_) in BLOCKS.items():
        modes=range(3) if block=='controller' else [0]
        for mode in modes:
            cases.append((f'{block}-m{mode}-clean',block,next(iter(targets)),False,mode))
            for target in targets:cases.append((f'{block}-m{mode}-{target}',block,target,True,mode))
    cases=[c for c in cases if fnmatch.fnmatchcase(c[0],args.only)]
    if not cases:a.error('no cases selected')
    sources=set(['formal/common.svh',*['formal/'+b+'.sv' for b in BLOCKS],str(Path(__file__).relative_to(ROOT)),'rtl/core/e203_defines.v','rtl/core/config.v'])
    for b in BLOCKS:sources.update(BLOCKS[b][1])
    provenance={'sources':{s:sha(ROOT/s) for s in sorted(sources)},'tools':{},'cases':cases,'scope':'bounded, reset reachable, one edge-aligned SEU; no monolithic SoC proof'}
    for tool in ('yosys','z3'):
        provenance['tools'][tool]=subprocess.check_output([str(TOOLS/'bin'/tool),'-V' if tool=='yosys' else '--version'],text=True).strip()
    (out/'provenance.json').write_text(json.dumps(provenance,indent=2)+'\n')
    raws={};results=[]
    for tag,block,target,enabled,mode in cases:
        folder=out/tag;folder.mkdir();print('RUN',tag,flush=True)
        if block not in raws:raws[block]=prepare(block,out)
        width,path=instrument(raws[block],block,target,folder)
        harness(raws[block],block,folder,width,enabled,mode,7 if block=='controller' else 4,20 if block=='controller' else 40 if block=='shadow' else 24)
        yosys(f'read_verilog -formal -sv -I{ROOT/"formal"} {folder/"mutated.v"} {folder/"harness.sv"}; prep -top formal_top; flatten; opt -full; async2sync; dffunmap; opt_clean; write_smt2 -wires {folder/"model.smt2"}',folder,'model')
        depth=32 if block=='scrubber' else 64
        cmd=[TOOLS/'bin/yosys-smtbmc','-s','z3','--unroll','--noprogress','-t',str(depth),'--dump-vcd',folder/'trace.vcd','--dump-vlogtb',folder/'trace_tb.v',folder/'model.smt2']
        rc,elapsed=call(cmd,folder/'bmc.log',args.timeout);txt=(folder/'bmc.log').read_text()
        status='COUNTEREXAMPLE' if 'Status: FAILED' in txt else 'BOUNDED_PASS' if 'Status: PASSED' in txt else 'TIMEOUT' if rc==124 else 'ERROR'
        row=dict(tag=tag,block=block,target=path,fault=enabled,width=width,status=status,depth=depth,seconds=elapsed,log=str((folder/'bmc.log').relative_to(ROOT)))
        if status=='COUNTEREXAMPLE':row['replay']=replay(block,folder,path)
        # Reachability check independent of the assertion outcome; one cover only.
        covercmd=[TOOLS/'bin/yosys-smtbmc','-s','z3','--unroll','--noprogress','-c','-t',str(depth),'--dump-vcd',folder/'cover.vcd',folder/'model.smt2']
        crc,ct=call(covercmd,folder/'cover.log',args.timeout)
        row['cover']='REACHED' if 'Status: PASSED' in (folder/'cover.log').read_text() else 'TIMEOUT' if crc==124 else 'UNREACHED_OR_ERROR'
        results.append(row);(out/'results.json').write_text(json.dumps(results,indent=2)+'\n');print(json.dumps(row),flush=True)
    print('RESULTS',out,flush=True)
    return int(any(r['status']!='BOUNDED_PASS' or r['cover']!='REACHED' or r.get('replay',{}).get('status')=='ERROR' for r in results))
if __name__=='__main__':raise SystemExit(main())
