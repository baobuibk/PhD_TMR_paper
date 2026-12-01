# Open an existing WDB without rebuilding or rerunning simulation.
# vivado -mode gui -source scripts/vivado/open_isa_wave.tcl -tclargs <file.wdb>
if {[llength $::argv] != 1} {
  error "Usage: open_isa_wave.tcl <file.wdb>"
}
set wdb [file normalize [lindex $::argv 0]]
if {![file isfile $wdb]} { error "Waveform database file not found: $wdb" }
open_wave_database $wdb
if {[current_wave_config] eq ""} { create_wave_config }
set ::wave_debug_run none
set ::wave_debug_tag [file rootname [file tail $wdb]]
source [file join [file dirname [info script]] wave_debug.tcl]
puts "Opened saved waveform: $wdb (no simulation rerun)"
