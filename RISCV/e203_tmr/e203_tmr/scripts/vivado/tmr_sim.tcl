# Simulation case selection for the Vivado project (Tcl console):
#   tmr_cases ?pattern?   tmr_case <tag> ?seed?   tmr_dump all|probes|vcd   tmr_run_mode all|<time>   tmr_run
set ::tmr_repo [file normalize [file join [file dirname [info script]] .. ..]]

proc tmr_cfg_file {} { return [file join $::tmr_repo build vivado tmr_sim_cfg.tcl] }

proc tmr_cfg_load {} {
  array set c {tag {} dump all run all}
  if {[file exists [tmr_cfg_file]]} { source [tmr_cfg_file] ; array set c [array get ::tmr_cfg] }
  return [array get c]
}

proc tmr_cfg_save {args} {
  array set c [tmr_cfg_load]
  array set c $args
  file mkdir [file dirname [tmr_cfg_file]]
  set fh [open [tmr_cfg_file] w]
  puts $fh "array set ::tmr_cfg [list [array get c]]"
  close $fh
}

proc tmr_case_list {} {
  set rows {}
  set fh [open [file join $::tmr_repo sim cases.txt] r]
  foreach l [split [read $fh] "\n"] {
    if {[string trim $l] eq "" || [string index $l 0] eq "#"} continue
    lappend rows [split $l |]
  }
  close $fh
  return $rows
}

proc tmr_cases {{pattern *}} {
  foreach r [tmr_case_list] {
    lassign $r g t i p
    if {[string match $pattern $t] || [string match $pattern $g]} { puts [format "%-4s %-32s %-18s %s" $g $t $i $p] }
  }
}

proc tmr_plusargs {group image extra seed} {
  set img [file join $::tmr_repo sw images]
  set pa [list TESTCASE=$img/$image DUMPWAVE=0 SEED=$seed]
  if {[file exists $img/$image.tohost]} {
    set fh [open $img/$image.tohost r]; lappend pa TOHOST_PC=[string trim [read $fh]]; close $fh
  }
  if {$group eq "spi"} { lappend pa SPI_LOADER=$img/spi-loader.verilog }
  foreach a $extra { lappend pa [string range $a 1 end] }
  return $pa
}

proc tmr_case {tag {seed 1}} {
  foreach r [tmr_case_list] {
    lassign $r g t i p
    if {$t ne $tag} continue
    set defs DISABLE_SV_ASSERTION
    if {$g eq "spi"} { lappend defs SPI_LOAD }
    set opts {}
    foreach a [tmr_plusargs $g $i $p $seed] { append opts " -testplusarg $a" }
    set sim [get_filesets sim_1]
    set_property verilog_define $defs $sim
    set_property -name {xsim.simulate.xsim.more_options} -value [string trim $opts] -objects $sim
    tmr_cfg_save tag $tag
    puts "tmr_case: $tag ($g, image $i, defines $defs)"
    return $tag
  }
  error "tmr_case: unknown case '$tag' (tmr_cases lists them)"
}

proc tmr_dump {mode} {
  if {$mode ni {all probes vcd}} { error "tmr_dump: use all, probes or vcd" }
  set_property -name {xsim.simulate.log_all_signals} -value [expr {$mode eq "all"}] -objects [get_filesets sim_1]
  tmr_cfg_save dump $mode
  puts "tmr_dump: $mode"
}

proc tmr_run_mode {t} { tmr_cfg_save run $t ; puts "tmr_run_mode: $t" }

proc tmr_current {} { array set c [tmr_cfg_load] ; return $c(tag) }

proc tmr_run {} { launch_simulation -simset sim_1 -mode behavioral }
