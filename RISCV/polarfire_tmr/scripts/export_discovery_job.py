#!/usr/bin/env python3
"""Export a routed Discovery design to FlashPro Express; never program a device.

Refuse a synthesis-only project. Tool state is a prerequisite, not proof that
all board I/O, timing coverage and boot firmware have been reviewed.
"""
import argparse,json,re,subprocess
from pathlib import Path
from common import environment,tool_home,tcl,hashes


GATE='''proc timing_gate {designer {reviewed ""}} {
  set markers [glob -nocomplain -directory $designer */*_has_violations]
  if {[llength $markers] != 1} { error "Expected one timing marker file, found [llength $markers]" }
  set f [open [lindex $markers 0] r]; set text [read $f]; close $f
  foreach key {max_timing_violations_multi_corner min_timing_violations_multi_corner} {
    if {![regexp -line "^_${key} met\\s*$" $text]} { error "Timing not met: $key" }
  }
  if {![regexp -line {^_timing_constraints_coverage 100\.00%\s*$} $text]} {
    # A vendor reference design leaves some of its own endpoints unconstrained.
    # Accept that only when no unconstrained item belongs to the named instance.
    if {$reviewed eq ""} { error "Timing constraint coverage is not 100%" }
    set reports [glob -nocomplain -directory $designer */*_timing_constraints_coverage.xml]
    if {[llength $reports] != 1} { error "Expected one coverage report" }
    set f [open [lindex $reports 0] r]; set coverage [read $f]; close $f
    if {[string first $reviewed $coverage] >= 0} { error "Unconstrained item inside $reviewed" }
    puts "DISCOVERY_COVERAGE_PARTIAL: nothing unconstrained inside $reviewed"
  }
  puts "DISCOVERY_TIMING_GATE_PASS"
}
'''


def job_environment(runtime):
    env=environment()
    if runtime:
        r=runtime.resolve()
        env['LD_LIBRARY_PATH']=':'.join([str(r/'usr/lib/i386-linux-gnu'),str(r/'lib/i386-linux-gnu'),str(tool_home()/'Designer/libfp'),env.get('LD_LIBRARY_PATH','')])
    return env


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--project',type=Path,required=True)
    p.add_argument('--work',type=Path,required=True)
    p.add_argument('--prepare-only',action='store_true',help='Write Tcl/manifest without invoking Libero')
    p.add_argument('--components',default='FABRIC',choices=['FABRIC','FABRIC SNVM'],help='The Linux reference exports "FABRIC SNVM"')
    p.add_argument('--unconstrained-outside',choices=['TMRO'],help='Allow partial coverage if nothing unconstrained is inside this instance')
    p.add_argument('--legacy-runtime',type=Path,help='Private i386 runtime for the 32-bit bitstream tool')
    a=p.parse_args();project=a.project.resolve();work=a.work.resolve()
    if not project.is_file():p.error('Project does not exist')
    text=project.read_text(errors='replace')
    for key,value in [('VendorTechnology_Family','PolarFireSoC'),('VendorTechnology_Die','PA5SOC095T'),('VendorTechnology_Package','fcsg325')]:
        if not re.search(r'(?m)^KEY '+key+r' "'+value+r'"$',text):p.error('Expected Discovery Kit MPFS095T/FCSG325 project: '+key)
    if work.exists():p.error('Use a fresh --work directory')
    work.mkdir(parents=True);out=work/'programming';out.mkdir()
    script=work/'export_job.tcl'
    script.write_text(GATE+'''# Export only: PROGRAMDEVICE is deliberately absent.
if {[catch {
  open_project -file PROJECT_PATH
  set route_state [get_tool_state -name PLACEROUTE]
  puts "DISCOVERY_ROUTE_STATE=$route_state"
  if {![string match {Tool successfully run*} $route_state]} {
    error {Place-and-route has not completed successfully; synthesis alone is insufficient}
  }
  run_tool -name VERIFYTIMING
  set timing_state [get_tool_state -name VERIFYTIMING]
  puts "DISCOVERY_TIMING_STATE=$timing_state"
  # Libero 2026.1 reports "Tool successfully run" for a passing run, so also
  # require the tool's own multi-corner markers and full constraint coverage.
  if {[string match -nocase {*violation*} $timing_state]} {
    error "Timing verification state: $timing_state"
  }
  timing_gate MARKER_DIR {REVIEWED}
  export_pin_reports -export_dir EXPORT_PATH -pin_report_by_name 1 \
    -pin_report_by_pkg_pin 1 -bank_report 1 -io_report 1
  run_tool -name GENERATEPROGRAMMINGDATA
  export_prog_job -export_dir EXPORT_PATH \\
    -bitstream_file_type TRUSTED_FACILITY -bitstream_file_components {COMPONENTS} \\
    -zeroization_likenew_action 0 -zeroization_unrecoverable_action 0 \\
    -program_design 1 -program_spi_flash 0 -include_plaintext_passkey 0 \\
    -design_bitstream_format PPD
  save_project
  close_project
  puts "DISCOVERY_JOB_EXPORT_PASS"
} reason]} {
  puts stderr "DISCOVERY_JOB_EXPORT_FAIL: $reason"
  catch {close_project}
  exit 1
}
exit 0
'''.replace('MARKER_DIR',tcl(project.parent/'designer')).replace('COMPONENTS',a.components).replace('REVIEWED',a.unconstrained_outside or '').replace('PROJECT_PATH',tcl(project)).replace('EXPORT_PATH',tcl(out)))
    manifest=dict(device='MPFS095T-1FCSG325E',project=str(project),components=a.components,unconstrained_outside=a.unconstrained_outside,
        input_sha256=hashes([project,Path(__file__),script]),
        scope='Export a previously implemented design, not a board mapping or a hardware test',
        checks_required=['Board-revision pin map and bank voltage review','Clock/reset and timing coverage review',
                         'Boot firmware and memory initialization review','Place-and-route complete and timing constraints met'],
        programs_hardware=False,programs_spi_flash=False,security_changes_requested=False,zeroization_requested=False)
    (work/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
    if a.prepare_only:
        print('Prepared only:',script);return 0
    log=work/'export.log'
    with log.open('w') as f:
        rc=subprocess.run([str(tool_home()/'Designer/bin/libero'),'SCRIPT:'+str(script)],cwd=work,env=job_environment(a.legacy_runtime),stdout=f,stderr=subprocess.STDOUT).returncode
    content=log.read_text(errors='replace');jobs=sorted(out.rglob('*.job'))
    passed=rc==0 and 'DISCOVERY_JOB_EXPORT_PASS' in content and 'DISCOVERY_JOB_EXPORT_FAIL' not in content and bool(jobs) and all(j.stat().st_size>0 for j in jobs)
    result=dict(passed=passed,exit_code=rc,jobs=[str(j) for j in jobs],
                artifact_sha256=hashes([log,*[j for j in out.rglob('*') if j.is_file()]]),
                manifest=manifest,board_programmed=False)
    (work/'result.json').write_text(json.dumps(result,indent=2)+'\n')
    print('PASS' if passed else 'FAIL',log)
    return int(not passed)
if __name__=='__main__':raise SystemExit(main())
