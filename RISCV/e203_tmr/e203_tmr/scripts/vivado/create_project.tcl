# Vivado project for the E203 TMR SoC: synthesis/implementation (sources_1) and behavioural simulation (sim_1).
#   vivado -mode batch -source scripts/vivado/create_project.tcl [-tclargs <synth_top>]   (default top e203_cpu_top)
set repo [file normalize [file join [file dirname [info script]] .. ..]]
set part xc7k325tffg900-2
set synth_top e203_cpu_top
if {[info exists ::argv] && [llength $::argv] > 0} { set synth_top [lindex $::argv 0] }
set proj_dir [file join $repo build vivado]

proc tmr_read_filelist {repo name} {
  set incs {}; set files {}
  set fh [open [file join $repo filelist $name] r]
  foreach l [split [read $fh] "\n"] {
    set l [string trim $l]
    if {$l eq "" || [string index $l 0] eq "#"} continue
    if {[string match +incdir+* $l]} { lappend incs [file join $repo [string range $l 8 end]] } else { lappend files [file join $repo $l] }
  }
  close $fh
  return [list $incs $files]
}

catch {close_project}
create_project e203_tmr $proj_dir -part $part -force
set_property target_language Verilog [current_project]
set_property simulator_language Mixed [current_project]
set_property target_simulator XSim [current_project]

lassign [tmr_read_filelist $repo rtl.f] rtl_incs rtl_files
lassign [tmr_read_filelist $repo rtl_headers.f] _ rtl_hdrs
lassign [tmr_read_filelist $repo tb.f] tb_incs tb_files

add_files -norecurse -fileset sources_1 $rtl_files
set_property file_type SystemVerilog [get_files */e203_cpu.v]
# HMR/TMR: byte SECDED uses SystemVerilog generate declarations.
set_property file_type SystemVerilog [get_files */sirv_sim_ram.v]
add_files -norecurse -fileset sources_1 $rtl_hdrs
set_property file_type {Verilog Header} [get_files $rtl_hdrs]
set_property include_dirs $rtl_incs [get_filesets sources_1]
set_property top $synth_top [get_filesets sources_1]

add_files -norecurse -fileset constrs_1 [file join $repo constraints ooc_50mhz.xdc]
set_property USED_IN {synthesis implementation out_of_context} [get_files ooc_50mhz.xdc]

set synth [get_runs synth_1]
set_property -name {STEPS.SYNTH_DESIGN.ARGS.MORE OPTIONS} -value {-mode out_of_context -verilog_define FPGA_SOURCE} -objects $synth
set_property STEPS.SYNTH_DESIGN.ARGS.FLATTEN_HIERARCHY rebuilt $synth

set impl [get_runs impl_1]
if {$synth_top eq "e203_cpu_top"} {
  # opt_design without the block-RAM power step (Vivado 2022.2 crashes in it on this design)
  set_property -name {STEPS.OPT_DESIGN.ARGS.MORE OPTIONS} -value {-retarget -propconst -sweep -bufg_opt -shift_register_opt} -objects $impl
}
set_property STEPS.PLACE_DESIGN.ARGS.DIRECTIVE ExtraTimingOpt $impl
set_property STEPS.PHYS_OPT_DESIGN.ARGS.DIRECTIVE AggressiveExplore $impl
set_property STEPS.ROUTE_DESIGN.ARGS.DIRECTIVE Explore $impl
set_property STEPS.POST_ROUTE_PHYS_OPT_DESIGN.IS_ENABLED true $impl
set_property STEPS.POST_ROUTE_PHYS_OPT_DESIGN.ARGS.DIRECTIVE AggressiveExplore $impl

set sim [get_filesets sim_1]
add_files -norecurse -fileset sim_1 $tb_files
add_files -norecurse -fileset sim_1 [list [file join $repo tb tb_fault_inject.svh] [file join $repo tb tb_spi_flash.svh]]
set_property file_type SystemVerilog [get_files -of_objects $sim tb_top.v]
set_property file_type {Verilog Header} [get_files -of_objects $sim *.svh]
set_property include_dirs [concat $rtl_incs $tb_incs] $sim
set_property top tb_top $sim
set_property top_lib xil_defaultlib $sim
set_property -name {xsim.elaborate.debug_level} -value all -objects $sim
set_property -name {xsim.elaborate.xelab.more_options} -value {-timescale 1ns/10ps} -objects $sim
set_property -name {xsim.simulate.runtime} -value 0ns -objects $sim
set_property -name {xsim.simulate.log_all_signals} -value true -objects $sim
set_property -name {xsim.simulate.tcl.post} -value [file join $repo scripts vivado wave_debug.tcl] -objects $sim

update_compile_order -fileset sources_1
update_compile_order -fileset sim_1

source [file join $repo scripts vivado tmr_sim.tcl]
tmr_case irq-prio3-rf-c1

puts "Project : [file join $proj_dir e203_tmr.xpr]"
puts "Synth   : $synth_top (out of context, 50 MHz, FPGA_SOURCE)"
puts "Sim     : tb_top, case [tmr_current]; change it with tmr_case <tag> (list: tmr_cases)"
