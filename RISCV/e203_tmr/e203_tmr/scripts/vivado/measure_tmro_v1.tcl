# Controlled CPU OOC comparison, same part/clock/implementation directives.
# vivado ... -source scripts/vivado/measure_tmro_v1.tcl -tclargs tmro|e203 tmr|single work ?route?
if {[llength $argv] < 3} { error "profile mode fresh-work ?route? required" }
lassign $argv profile mode work routed
if {$profile ni {tmro e203} || $mode ni {tmr single}} { error "invalid profile/mode" }
set work [file normalize $work]
if {[file exists $work]} { error "Use fresh output directory" }
file mkdir $work
create_project -in_memory -part xc7k325tffg900-2
set defs [list FPGA_SOURCE]
if {$profile eq "e203"} { lappend defs TMRO_LEGACY_E203 }
if {$mode eq "single"} { lappend defs TRIPLE_CASE }
set fh [open filelist/rtl.f r]
set files {};set incs {}
foreach line [split [read $fh] "\n"] {
  set line [string trim $line]
  if {$line eq "" || [string index $line 0] eq "#"} continue
  if {[string match +incdir+* $line]} { lappend incs [file normalize [string range $line 8 end]] } else { lappend files [file normalize $line] }
}
close $fh
add_files -norecurse $files
set_property include_dirs $incs [current_fileset]
set_property verilog_define $defs [current_fileset]
set_property file_type SystemVerilog [get_files */e203_cpu.v]
read_xdc constraints/ooc_50mhz.xdc
synth_design -top e203_cpu_top -mode out_of_context -flatten_hierarchy rebuilt
report_utilization -hierarchical -file [file join $work synthesis-hierarchy.rpt]
report_utilization -file [file join $work synthesis-utilization.rpt]
write_checkpoint -force [file join $work synthesized.dcp]
set fh [open [file join $work replicas.txt] w]
set counts [dict create]
foreach cell [get_cells -hier -filter {REF_NAME =~ FD*}] {
  if {[regexp {gen_cores\[([0-9]+)\].*u_e203_core} $cell - index]} {
    dict incr counts $index
  }
}
if {$mode eq "tmr"} {
  if {[dict size $counts]!=3} { error "Missing preserved core replica: $counts" }
  foreach index {0 1 2} { puts $fh "core=$index flip_flops=[dict get $counts $index]" }
}
puts $fh "profile=$profile mode=$mode definitions=$defs"
close $fh
if {$routed eq "route"} {
  opt_design -retarget -propconst -sweep -bufg_opt -shift_register_opt
  place_design -directive ExtraTimingOpt
  phys_opt_design -directive AggressiveExplore
  route_design -directive Explore
  phys_opt_design -directive AggressiveExplore
  report_route_status -file [file join $work route-status.rpt]
  report_utilization -file [file join $work routed-utilization.rpt]
  report_timing_summary -file [file join $work timing.rpt]
  write_checkpoint -force [file join $work routed.dcp]
}
puts "TEST_PASS TMRO measurement completed: $profile $mode"
