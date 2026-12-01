# Import Microchip CPZ packages into the current user's configured Libero vault.
# Run with Libero SCRIPT:, not tclsh. No FPGA programming is performed.
set ip_dir [file normalize [file join [file dirname [info script]] .. build vendor-ip incoming]]
if {[info exists ::env(TMRO_IP_DIR)] && $::env(TMRO_IP_DIR) ne ""} {
    set ip_dir [file normalize $::env(TMRO_IP_DIR)]
}
set packages [lsort [glob -nocomplain -types f -directory $ip_dir *.cpz]]
if {[llength $packages] == 0} {
    error "No .cpz packages found in $ip_dir"
}
puts "IMPORT_IP_DIRECTORY $ip_dir"
set passed 0
set failed 0
foreach package $packages {
    puts "IMPORT_IP_BEGIN [file tail $package]"
    if {[catch {import_core -core $package} message]} {
        incr failed
        puts "IMPORT_IP_FAIL [file tail $package]: $message"
    } else {
        incr passed
        puts "IMPORT_IP_OK [file tail $package]"
    }
}
puts "IMPORT_IP_SUMMARY passed=$passed failed=$failed"
if {$failed != 0} {
    error "Some IP imports failed; inspect the per-package results above"
}
puts "IMPORT_IP_PASS"
exit
