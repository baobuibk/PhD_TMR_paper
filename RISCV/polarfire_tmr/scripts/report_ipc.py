#!/usr/bin/env python3
"""Export the F-8 evidence after checking actual simulator/build provenance."""
import argparse,csv,hashlib,importlib.util,json,re,shutil,subprocess,sys,unittest
from pathlib import Path
from common import PORT,hashes
ROOT=PORT.parents[1]
def read(path):return json.loads(path.read_text())
def current(entries):
 changed=[p for p,h in entries.items() if hashlib.sha256(Path(p).read_bytes()).hexdigest()!=h]
 if changed:raise ValueError('Evidence source changed: '+str(changed[:5]))
def save(path,data):path.write_text(json.dumps(data,indent=2)+'\n')
def main():
 p=argparse.ArgumentParser(description=__doc__)
 p.add_argument('--soc',type=Path,required=True);p.add_argument('--unit',type=Path,required=True)
 p.add_argument('--synthesis',type=Path,required=True);p.add_argument('--bundle',type=Path,required=True)
 p.add_argument('--firmware',type=Path,required=True);p.add_argument('--overlay',type=Path,required=True)
 p.add_argument('--regression',type=Path,action='append',default=[]);p.add_argument('--out',type=Path,required=True)
 p.add_argument('--update-docs',action='store_true');a=p.parse_args();out=a.out.resolve();out.mkdir(parents=True,exist_ok=True)
 trials={};logs={}
 for label,d in [('soc',a.soc),('unit',a.unit)]+[(f'regression-{i}',d) for i,d in enumerate(a.regression)]:
  d=d.resolve();r=read(d/'results.json');assert r['passed'] and not r.get('inputs_changed')
  current(r['source_sha256']);text=(d/'simulation.log').read_text();assert 'TEST_PASS' in text and 'TEST_FAIL' not in text
  trials[label]=r;logs[label]=text;save(out/(label+'.json'),r)
 soc_match=re.search(r'\[IPC_SOC\] checks=(\d+) responses=(\d+)',logs['soc']);unit_match=re.search(r'\[IPC_UNIT\] checks=(\d+)',logs['unit']);assert soc_match and unit_match
 synthesis=read(a.synthesis/'result.json');assert synthesis['passed'];current(synthesis['manifest']['source_sha256'])
 srr=(a.synthesis/'project/synthesis/tmro_ipc.srr').read_text()
 resources=dict(lut=int(re.search(r'Total LUTs:\s+(\d+)',srr)[1]),sle=int(re.search(r'(?m)^SLE\s+(\d+) uses',srr)[1]),ram64x12=int(re.search(r'Total Block RAMs \(RAM64x12\)\s*:\s*(\d+)',srr)[1]))
 save(out/'synthesis.json',dict(passed=True,scope='Standalone IPC/CDC block, before P&R interface resources; no full-system timing closure',resources=resources,source_sha256=synthesis['manifest']['source_sha256'],evidence_sha256=hashes([a.synthesis/'result.json',a.synthesis/'project/synthesis/tmro_ipc.srr',a.synthesis/'project/synthesis/tmro_ipc.vm'])))
 bundle=read(a.bundle/'results.json');assert bundle['passed'] and bundle['rv64_linux_elf'];current(bundle['source_sha256']);save(out/'linux-bundle.json',bundle)
 firmware=read(a.firmware/'manifest.json');current(firmware['source_sha256']);current(firmware['image_sha256']);save(out/'firmware.json',firmware)
 overlay=read(a.overlay/'overlay-result.json');assert overlay['passed'] and overlay['vendor_interfaces_stubbed'];current(overlay['inputs_sha256']);save(out/'smartdesign-api.json',overlay)
 native=a.firmware/'tmro_ipc_client-native'
 assert subprocess.check_output([native,'--selftest'],text=True).strip()=='IPC_SELFTEST_PASS'
 suite=unittest.TestLoader().discover(str(PORT/'tests'),pattern='test_ipc_protocol.py')
 result=unittest.TextTestRunner(verbosity=1).run(suite);assert result.wasSuccessful()
 shutil.copy2(a.soc/'messages.csv',out/'messages.csv')
 with (out/'messages.csv').open() as stream:messages=list(csv.DictReader(stream))
 assert len(messages)==int(soc_match[2]) and len({m['epoch'] for m in messages})==2
 times=[float(m['time_ns']) for m in messages];assert all(x<y for x,y in zip(times,times[1:])) and times[-1]<1e6
 summary=dict(passed=True,board_executed=False,rtl_runs=len(trials),module_checks=int(unit_match[1]),soc_checks=int(soc_match[1]),responses=len(messages),epochs=sorted({int(m['epoch']) for m in messages}),
  protocol_unit_tests=result.testsRun,independent_crc_frames=512,single_bit_mutation_frames=288,invalid_header_frames=3,native_client_selftest=True,rv64_linux_build=True,
  ipc_synthesis=resources,full_system_current_route_or_timing=False,vendor_mss_stubbed_in_api_check=True,
  source_sha256=hashes([PORT/'rtl/tmro_ipc.sv',PORT/'rtl/tmro_mss_lab_top.sv',PORT/'rtl/tmro_apb_router.sv',PORT/'include/tmro_ipc_protocol.h',PORT/'linux/tmro_ipc_client.c',PORT/'linux/tmro_uio.c',PORT/'linux/tmro-lab.dts',PORT/'sw/ipc_service.c',PORT/'sw/ipc_start.S',PORT/'sw/ipc.ld',PORT/'tb/tb_ipc.sv',PORT/'tb/tb_ipc_soc.sv',PORT/'tests/test_ipc_protocol.py',Path(__file__)]))
 summary['published_sha256']={f.name:hashlib.sha256(f.read_bytes()).hexdigest() for f in out.iterdir() if f.is_file() and f.name!='validation.json'}
 save(out/'validation.json',summary)
 if a.update_docs:
  doc=(f"Đã PASS **{len(trials)} run RTL** gồm module IPC, SoC chạy firmware thật, router và các kiểm tra tương thích lab/PI. Module có **{summary['module_checks']}** kiểm tra; SoC có **{summary['soc_checks']}** kiểm tra, **{len(messages)} phản hồi** qua hai epoch, bao gồm mutation RF được xác nhận và full operational reset.\n\n"
   f"Software: **{result.testsRun} unit test** so với CRC độc lập `zlib` (512 frame, 288 single-bit mutation và 3 invalid header), native client self-test PASS; static RV64 Linux client build PASS. SmartDesign API với vendor stubs PASS. Synthesis riêng IPC/CDC: **{resources['lut']:,} LUT, {resources['sle']:,} SLE, {resources['ram64x12']} RAM64x12** trước P&R interface logic; không dùng số này làm overhead toàn MSS system. Chưa chạy kit hoặc xác nhận timing toàn hệ thống.")
  paper=(f"The separate F-8 evidence comprises {len(trials)} passing RTL runs, including {summary['module_checks']} mailbox-module checks and {summary['soc_checks']} integration checks with {len(messages)} verified replies from firmware executing on all three cores. The SoC test confirms a stored RF mutation and subsequent recovery without an epoch change, then an operational reset that invalidates an unconsumed reply and permits a fresh synchronized session. CRC/sequence/opcode/length rejection and bounded backpressure are checked independently of reply signatures. The {result.testsRun} software unit tests include comparison of the shared C protocol code with an independent CRC implementation over 512 frames, 288 one-bit frame mutations and three invalid-header cases; additional software checks reject wrong hardware identity/ABI, an already owned endpoint and a missing loader argument without changing mapped state. These are software fixtures, not CPU fault trials. Native client self-test and static RV64 Linux compilation pass. Libero/Synplify maps the standalone IPC/CDC block to {resources['lut']:,} LUTs, {resources['sle']:,} SLEs and {resources['ram64x12']} RAM64x12 blocks before P&R interface logic. This result is not a matched full-system overhead measurement or timing signoff. SmartDesign API checks use vendor stubs, and physical U54 Linux/UIO execution remains unverified. These checks have independent denominators from the earlier architectural, PI and Monte Carlo campaigns.")
  for f,tag,text in [(ROOT/'docs/linux-tmr-ipc.md','IPC_RESULTS',doc),(ROOT/'docs/paper/draft.md','IPC_PAPER_RESULTS',paper)]:
   content=f.read_text();pattern=f'<!-- {tag}_START -->.*?<!-- {tag}_END -->';assert len(re.findall(pattern,content,re.S))==1
   f.write_text(re.sub(pattern,lambda m:f'<!-- {tag}_START -->\n{text}\n<!-- {tag}_END -->',content,flags=re.S))
 print(json.dumps(summary,indent=2))
if __name__=='__main__':main()
