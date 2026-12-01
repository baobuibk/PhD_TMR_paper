# Batch regression / single-case runner with xvlog-xelab-xsim (no project needed).
#   vivado -mode batch -nojournal -nolog -source scripts/sim/run_sim.tcl -tclargs [options]
#   -group isa|cpu|arch|fi|spi|bench|all   -only <tag glob> [<tag glob> ...]   -seed <n>   -dump none|probes|all   -gui <tag>
#   -images <directory> overrides sw/images (e.g. build/isa/images for rebuilt ISA).
#   -work <directory> isolates snapshots/logs/waves for independent runs.
#   -define <MACRO>... adds Verilog macros (e.g. E203_PLIC_SINGLE).
#   -cases <file> overrides sim/cases.txt; -core tmr|single selects the CPU baseline.
set repo [file normalize [file join [file dirname [info script]] .. ..]]
array set opt {group all only {} seed 1 dump none gui {} images {} work {} cases {} core tmr profile tmro define {}}
set key ""
foreach a $::argv {
  if {[string index $a 0] eq "-" && [info exists opt([string range $a 1 end])]} { set key [string range $a 1 end] ; set opt($key) {} ; continue }
  if {$key eq ""} { error "run_sim: unexpected argument '$a'" }
  if {$key eq "only"} { lappend opt(only) {*}[split $a ,+] } else { set opt($key) $a }
}
if {$opt(profile) ni {tmro e203}} { error "profile must be tmro or e203" }
if {$opt(core) ni {tmr single}} { error "core must be tmr or single" }
if {$opt(seed) eq ""} { set opt(seed) 1 }
if {$opt(images) eq ""} { set opt(images) [file join $repo sw images] }
set opt(images) [file normalize $opt(images)]
if {$opt(gui) ne ""} { set opt(only) [list $opt(gui)] ; set opt(group) all }
proc tag_selected {t} {
  if {[llength $::opt(only)] == 0} { return 1 }
  foreach p $::opt(only) { if {$p ne "" && [string match $p $t]} { return 1 } }
  return 0
}

set bin [file join $::env(XILINX_VIVADO) bin]
set ext [expr {$::tcl_platform(platform) eq "windows" ? ".bat" : ""}]
proc tool {name} { return [file join $::bin $name$::ext] }
set date [clock format [clock seconds] -format %Y%m%d]
if {$opt(work) eq ""} { set opt(work) [file join $repo build sim] }
set work [file normalize $opt(work)]
set logdir [file join $work logs]
file mkdir $logdir

proc read_f {name} {
  set incs {}; set files {}
  set fh [open [file join $::repo filelist $name] r]
  foreach l [split [read $fh] "\n"] {
    set l [string trim $l]
    if {$l eq "" || [string index $l 0] eq "#"} continue
    if {[string match +incdir+* $l]} { lappend incs [file join $::repo [string range $l 8 end]] } else { lappend files [file join $::repo $l] }
  }
  close $fh
  return [list $incs $files]
}

proc write_lines {path lines} { set fh [open $path w] ; puts $fh [join $lines "\n"] ; close $fh }

proc run_tool {log args} {
  set rc [catch {exec {*}$args >& $log} msg]
  return $rc
}

# compile + elaborate one snapshot; returns its directory
proc build {name defs debug} {
  if {$::opt(profile) eq "e203"} { lappend defs TMRO_LEGACY_E203 }
  if {$::opt(core) eq "single"} { lappend defs TRIPLE_CASE TB_NO_FAULT_INJECT }
  foreach d $::opt(define) { lappend defs $d }
  set dir [file join $::work snap_$name]
  file delete -force $dir
  file mkdir $dir
  lassign [read_f rtl.f] incs rtl
  lassign [read_f tb.f] tincs tb
  set common {}
  foreach d $defs { lappend common -d $d }
  foreach i [concat $incs $tincs] { lappend common -i $i }
  set vf {}; set sf {}
  foreach f $rtl { if {[file extension $f] eq ".sv" || [file tail $f] in {e203_cpu.v sirv_sim_ram.v}} { lappend sf $f } else { lappend vf $f } }
  set sf [concat $sf $tb]
  write_lines $dir/xvlog_v.f [concat $common $vf]
  write_lines $dir/xvlog_sv.f [concat -sv $common $sf]
  cd $dir
  puts "run_sim: build $name (defines $defs)"
  if {[run_tool $dir/xvlog_v.log [tool xvlog] -f xvlog_v.f]} { error "xvlog failed, see $dir/xvlog_v.log" }
  if {[run_tool $dir/xvlog_sv.log [tool xvlog] -f xvlog_sv.f]} { error "xvlog -sv failed, see $dir/xvlog_sv.log" }
  set eargs [list tb_top -s tb_top_sim -timescale 1ns/10ps]
  if {$debug} { lappend eargs -debug all }
  if {[run_tool $dir/xelab.log [tool xelab] {*}$eargs]} { error "xelab failed, see $dir/xelab.log" }
  cd $::repo
  return $dir
}

proc plusargs {group image extra tag} {
  set img $::opt(images)
  set pa [list TESTCASE=$img/$image DUMPWAVE=0 SEED=$::opt(seed)]
  if {[file exists $img/$image.tohost]} { set fh [open $img/$image.tohost r] ; lappend pa TOHOST_PC=[string trim [read $fh]] ; close $fh }
  if {$group in {spi followup_spi}} { lappend pa SPI_LOADER=$img/spi-loader.verilog }
  if {[file exists $img/$image.signature]} {
    set fh [open $img/$image.signature r]
    lassign [split [string trim [read $fh]]] begin end
    close $fh
    file mkdir [file join $::work signatures]
    # Preserve one signature per trial, even when many cases share an image.
    set sig [file join $::work signatures ${tag}_$::opt(seed)_$::date.sig]
    file delete -force $sig
    lappend pa SIG_BEGIN=$begin SIG_END=$end SIG_FILE=$sig
  }
  if {$group eq "safety"} {
    file mkdir [file join $::work safety]
    lappend pa SAFETY_CSV=[file join $::work safety ${tag}.csv]
  }
  if {$group in {followup followup_spi}} {
    file mkdir [file join $::work followup]
    lappend pa FOLLOWUP_CSV=[file join $::work followup ${tag}.csv] \
      FOLLOWUP_GPIO=[file join $::work followup ${tag}-gpio.csv] \
      FOLLOWUP_SIGNATURE=[file join $::work followup ${tag}.sig]
  }
  foreach a $extra { lappend pa [string range $a 1 end] }
  return $pa
}

# ---- select cases ----
set sel {}
if {$opt(cases) eq ""} { set opt(cases) [file join $repo sim cases.txt] }
set fh [open $opt(cases) r]
foreach l [split [read $fh] "\n"] {
  if {[string trim $l] eq "" || [string index $l 0] eq "#"} continue
  lassign [split $l |] g t i p
  if {$opt(group) ne "all" && $g ne $opt(group)} continue
  if {![tag_selected $t]} continue
  # HMR/TMR V1: positive A cases belong only to the legacy ISA profile.
  if {$opt(profile) eq "tmro" && [string match "rv32ua-p-*" $i]} continue
  if {$opt(profile) eq "e203" && $i eq "cpu-tmro-profile"} continue
  lappend sel [list $g $t $i $p]
}
close $fh
if {[llength $sel] == 0} { error "run_sim: no case selected" }
foreach c $sel {
  lassign $c g t i p
  if {$opt(core) eq "single" && [string first "+FI_TARGET=" $p] >= 0} { error "fault injection requires -core tmr" }
  if {![file exists [file join $opt(images) $i.riscv.verilog]]} {
    error "run_sim: missing image $i in $opt(images)"
  }
  if {$g eq "arch"} {
    foreach suffix {signature reference tohost} {
      if {![file exists [file join $opt(images) $i.$suffix]]} {
        error "run_sim: architectural test $i requires .$suffix metadata"
      }
    }
  }
}

# ---- GUI: one case with the debug signal list ----
if {$opt(gui) ne ""} {
  lassign [lindex $sel 0] g t i p
  set defs DISABLE_SV_ASSERTION
  if {$g in {spi followup_spi}} { lappend defs SPI_LOAD }
  if {$g in {followup followup_spi}} { lappend defs TB_FOLLOWUP TB_NO_FAULT_INJECT }
  if {$g eq "safety"} { lappend defs TB_SAFETY TB_NO_FAULT_INJECT }
  set dir [build gui_$g $defs 1]
  set cfg $dir/tmr_sim_cfg.tcl
  write_lines $cfg [list "array set ::tmr_cfg [list [list tag $t dump [expr {$opt(dump) eq "none" ? "all" : $opt(dump)}] run all]]"]
  set ::env(TMR_SIM_CFG) $cfg
  set o {}
  foreach a [plusargs $g $i $p $t] { lappend o "--testplusarg $a" }
  lappend o --gui "--tclbatch [file join $repo scripts vivado wave_debug.tcl]"
  write_lines $dir/xsim_opts.f $o
  cd $dir
  catch {exec [tool xsim] tb_top_sim -f xsim_opts.f}
  return
}

# ---- batch ----
set snaps [dict create]
set sum [file join $work summary_[clock format [clock seconds] -format %Y%m%d_%H%M%S].txt]
set sfh [open $sum w]
puts $sfh [format "# run_sim %s  seed %s  dump %s" $date $opt(seed) $opt(dump)]
puts $sfh "# images: $opt(images)"
puts $sfh [format "%-4s %-32s %-18s %-8s %s" group tag image result "detail | log"]
set npass 0; set nfail 0
foreach c $sel {
  lassign $c g t i p
  set key [expr {$g in {followup followup_spi} ? $g : ($g eq "spi" ? "spi" : ($g eq "safety" ? "safety" : "base"))}]
  if {![dict exists $snaps $key]} {
    set defs DISABLE_SV_ASSERTION
    if {$key in {spi followup_spi}} { lappend defs SPI_LOAD }
    if {$key in {followup followup_spi}} { lappend defs TB_FOLLOWUP TB_NO_FAULT_INJECT }
    if {$key eq "safety"} { lappend defs TB_SAFETY TB_NO_FAULT_INJECT }
    dict set snaps $key [build $key $defs [expr {$opt(dump) ne "none"}]]
  }
  set dir [dict get $snaps $key]
  set log [file join $logdir ${t}_$opt(seed)_$date.log]
  set o {}
  foreach a [plusargs $g $i $p $t] { lappend o "--testplusarg $a" }
  if {$opt(dump) eq "none"} {
    lappend o -R
  } else {
    file mkdir [file join $work waves]
    set tcl $dir/dump_$t.tcl
    set what [expr {$opt(dump) eq "all" ? "log_wave -r /" : "log_wave \[get_objects /tb_top/pw_*\]"}]
    if {$g in {followup followup_spi}} {
      write_lines $tcl [list $what "open_vcd [file join $work waves ${t}.vcd]" \
        "log_vcd \[get_objects /tb_top/pw_fu_*\]" "run -all" close_vcd quit]
    } elseif {$g eq "safety"} {
      write_lines $tcl [list $what "open_vcd [file join $work waves ${t}.vcd]"         "log_vcd \[get_objects /tb_top/pw_safety_*\]" "run -all" close_vcd quit]
    } else {
      write_lines $tcl [list $what "run -all" quit]
    }
    lappend o "--tclbatch $tcl" "--wdb [file join $work waves ${t}_$opt(seed)_$date.wdb]"
  }
  write_lines $dir/xsim_opts.f $o
  cd $dir
  puts "run_sim: \[$g\] $t ..."
  run_tool $log [tool xsim] tb_top_sim -f xsim_opts.f
  cd $repo
  if {[file exists [file join $opt(images) $i.signature]]} {
    set sig [file join $work signatures ${t}_$opt(seed)_$date.sig]
    set checker [file join $repo scripts sim check_signature.py]
    set copies [expr {$opt(core) eq "single" ? 1 : 3}]
    set python python3
    # Vivado owns PYTHON and may set it to a directory, not an executable.
    if {[info exists ::env(E203_PYTHON)]} { set python $::env(E203_PYTHON) }
    set sig_rc [catch {exec $python $checker $sig [file join $opt(images) $i.reference] [file join $opt(images) $i.signature] --copies $copies 2>@1} sig_result]
    set fh [open $log a]
    puts $fh $sig_result
    if {$sig_rc} { puts $fh "TEST_FAIL \[SIGNATURE\] host comparison failed" }
    close $fh
  }
  set fh [open $log r] ; set txt [read $fh] ; close $fh
  set detail ""
  if {[regexp -line {^\[FI-RESULT\].*} $txt r]} { regexp {reason=(\S+)} $r -> detail }
  if {[string first TEST_PASS $txt] >= 0 && [string first TEST_FAIL $txt] < 0} { set res PASS ; incr npass } else { set res FAIL ; incr nfail }
  if {$res eq "FAIL" && [string first TEST_FAIL $txt] < 0} { set detail "not finished" }
  puts "run_sim:   => $res $detail"
  puts $sfh [format "%-4s %-32s %-18s %-8s %s | %s" $g $t $i $res $detail [string map [list $repo/ ""] $log]]
  flush $sfh
}
puts $sfh "# total: $npass PASS, $nfail FAIL"
close $sfh
puts "run_sim: $npass PASS, $nfail FAIL  (summary $sum)"
if {$nfail > 0} { exit 1 }
