# Batch regression / single-case runner with xvlog-xelab-xsim (no project needed).
#   vivado -mode batch -nojournal -nolog -source scripts/sim/run_sim.tcl -tclargs [options]
#   -group isa|fi|spi|all   -only <tag glob> [<tag glob> ...]   -seed <n>   -dump none|probes|all   -gui <tag>
set repo [file normalize [file join [file dirname [info script]] .. ..]]
array set opt {group all only {} seed 1 dump none gui {}}
set key ""
foreach a $::argv {
  if {[string index $a 0] eq "-" && [info exists opt([string range $a 1 end])]} { set key [string range $a 1 end] ; set opt($key) {} ; continue }
  if {$key eq ""} { error "run_sim: unexpected argument '$a'" }
  if {$key eq "only"} { lappend opt(only) {*}[split $a ,+] } else { set opt($key) $a }
}
if {$opt(seed) eq ""} { set opt(seed) 1 }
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
set work [file join $repo build sim]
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
  set dir [file join $::work snap_$name]
  file delete -force $dir
  file mkdir $dir
  lassign [read_f rtl.f] incs rtl
  lassign [read_f tb.f] tincs tb
  set common {}
  foreach d $defs { lappend common -d $d }
  foreach i [concat $incs $tincs] { lappend common -i $i }
  set vf {}; set sf {}
  foreach f $rtl { if {[file extension $f] eq ".sv"} { lappend sf $f } else { lappend vf $f } }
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

proc plusargs {group image extra} {
  set img [file join $::repo sw images]
  set pa [list TESTCASE=$img/$image DUMPWAVE=0 SEED=$::opt(seed)]
  if {[file exists $img/$image.tohost]} { set fh [open $img/$image.tohost r] ; lappend pa TOHOST_PC=[string trim [read $fh]] ; close $fh }
  if {$group eq "spi"} { lappend pa SPI_LOADER=$img/spi-loader.verilog }
  foreach a $extra { lappend pa [string range $a 1 end] }
  return $pa
}

# ---- select cases ----
set sel {}
set fh [open [file join $repo sim cases.txt] r]
foreach l [split [read $fh] "\n"] {
  if {[string trim $l] eq "" || [string index $l 0] eq "#"} continue
  lassign [split $l |] g t i p
  if {$opt(group) ne "all" && $g ne $opt(group)} continue
  if {![tag_selected $t]} continue
  lappend sel [list $g $t $i $p]
}
close $fh
if {[llength $sel] == 0} { error "run_sim: no case selected" }

# ---- GUI: one case with the debug signal list ----
if {$opt(gui) ne ""} {
  lassign [lindex $sel 0] g t i p
  set defs DISABLE_SV_ASSERTION
  if {$g eq "spi"} { lappend defs SPI_LOAD }
  set dir [build gui_$g $defs 1]
  set cfg $dir/tmr_sim_cfg.tcl
  write_lines $cfg [list "array set ::tmr_cfg [list [list tag $t dump [expr {$opt(dump) eq "none" ? "all" : $opt(dump)}] run all]]"]
  set ::env(TMR_SIM_CFG) $cfg
  set o {}
  foreach a [plusargs $g $i $p] { lappend o "--testplusarg $a" }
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
puts $sfh [format "%-4s %-32s %-18s %-8s %s" group tag image result "detail | log"]
set npass 0; set nfail 0
foreach c $sel {
  lassign $c g t i p
  set key [expr {$g eq "spi" ? "spi" : "base"}]
  if {![dict exists $snaps $key]} {
    set defs DISABLE_SV_ASSERTION
    if {$key eq "spi"} { lappend defs SPI_LOAD }
    dict set snaps $key [build $key $defs [expr {$opt(dump) ne "none"}]]
  }
  set dir [dict get $snaps $key]
  set log [file join $logdir ${t}_$opt(seed)_$date.log]
  set o {}
  foreach a [plusargs $g $i $p] { lappend o "--testplusarg $a" }
  if {$opt(dump) eq "none"} {
    lappend o -R
  } else {
    file mkdir [file join $work waves]
    set tcl $dir/dump_$t.tcl
    set what [expr {$opt(dump) eq "all" ? "log_wave -r /" : "log_wave \[get_objects /tb_top/pw_*\]"}]
    write_lines $tcl [list $what "run -all" quit]
    lappend o "--tclbatch $tcl" "--wdb [file join $work waves ${t}_$opt(seed)_$date.wdb]"
  }
  write_lines $dir/xsim_opts.f $o
  cd $dir
  puts "run_sim: \[$g\] $t ..."
  run_tool $log [tool xsim] tb_top_sim -f xsim_opts.f
  cd $repo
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
