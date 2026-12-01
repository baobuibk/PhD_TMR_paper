# F-2H storage-preservation check; not a routed timing/power measurement.
set work [file normalize "build/f2-supervisor-synthesis"]
if {[llength $argv]} { set work [file normalize [lindex $argv 0]] }
file mkdir $work
read_verilog -sv rtl/redundancy_cell/safety_supervisor.sv
synth_design -top safety_supervisor -part xc7k325tffg900-2 -mode out_of_context -flatten_hierarchy none
set fh [open [file join $work storage.txt] w]
foreach replica {0 1 2} {
    set cells [get_cells -hier -filter "NAME =~ */q${replica}_reg*"]
    set count [llength $cells]
    puts $fh "replica=$replica flip_flops=$count"
    if {$count != 138} { error "Expected 138 stored bits in replica $replica; got $count" }
    foreach cell $cells {
        if {![string match "FD*" [get_property REF_NAME $cell]]} {
            error "Unexpected storage primitive: $cell"
        }
    }
}
puts $fh "TEST_PASS supervisor storage: three preserved 138-bit banks"
close $fh
report_utilization -file [file join $work utilization.rpt]
write_checkpoint -force [file join $work supervisor.dcp]
puts "TEST_PASS supervisor storage: three preserved 138-bit banks"
