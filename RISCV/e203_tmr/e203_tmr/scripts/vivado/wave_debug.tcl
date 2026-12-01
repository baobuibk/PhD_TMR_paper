# Debug signal list for tb_top (xsim), sourced after launch (xsim.simulate.tcl.post / run_sim.tcl -gui).
# Dump mode and run length: build/vivado/tmr_sim_cfg.tcl (tmr_dump, tmr_run_mode); set ::wave_debug_run none for a saved .wdb.
set _repo [file normalize [file join [file dirname [info script]] .. ..]]
array set _cfg {tag case dump all run all}
set _cfgf [file join $_repo build vivado tmr_sim_cfg.tcl]
if {[info exists ::env(TMR_SIM_CFG)]} { set _cfgf $::env(TMR_SIM_CFG) }
if {[file exists $_cfgf]} { source $_cfgf ; array set _cfg [array get ::tmr_cfg] }
if {[info exists ::wave_debug_run]} { set _cfg(run) $::wave_debug_run ; set _cfg(dump) none }
if {[info exists ::wave_debug_tag]} { set _cfg(tag) $::wave_debug_tag }

set T   /tb_top
set SOC $T/u_e203_soc_top/u_e203_subsys_top/u_e203_subsys_main
set CPU $SOC/u_e203_cpu_top/u_e203_cpu

proc _grp {name} { if {[catch {add_wave_group $name} g]} { return "" } ; return $g }
proc _w {g path {radix ""}} {
  if {$g eq ""} return
  if {[llength [get_objects -quiet $path]] == 0} { puts "wave_debug: not found $path" ; return }
  if {$radix eq ""} { add_wave -into $g $path } else { add_wave -into $g -radix $radix $path }
}

if {$_cfg(dump) eq "vcd"} {
  file mkdir [file join $_repo build sim]
  open_vcd [file join $_repo build sim $_cfg(tag).vcd]
  log_vcd [get_objects -r $T/*]
}

set g [_grp "1 Clock / reset"]
foreach s {clk rst_n pw_clk} { _w $g $T/$s }

set g [_grp "ISA result / completion (core 0)"]
foreach s {pc tohost_pc x3} { _w $g $T/$s hex }
foreach s {pc_vld pc_write_to_host_cnt cycle_count valid_ir_cycle fi_ok spi_ok} { _w $g $T/$s }

set g [_grp "2 Cores (PC, MIE)"]
foreach s {pw_pc_core0 pw_pc_core1 pw_pc_core2} { _w $g $T/$s hex }
_w $g $T/pw_mstatus_mie
_w $g $T/pw_claim_log_s11 hex

set g [_grp "3 Core voter"]
_w $g $T/pw_voter_error bin

set g [_grp "4 HMR controller"]
foreach s {pw_hmr_state pw_hmr_irq_pend pw_hmr_irq pw_hmr_claim pw_hmr_irq_retract pw_hmr_timeout pw_hmr_wd_cnt pw_hmr_mask} { _w $g $T/$s }

set g [_grp "5 Recovery sequencer"]
foreach s {pw_recover_en pw_cores_quiet pw_restore_active pw_core_rst pw_rf_restore_we pw_rf_restore_idx pw_csr_restore_we pw_pc_reload pw_recover_done} { _w $g $T/$s }
_w $g $T/pw_resume_pc hex

set g [_grp "6 PLIC (GPIOB=16, HMR=15, MEM=14, UART0=3)"]
foreach s {pw_io_irq_in pw_uart_irq_in pw_mem_irq pw_plic_pend_io pw_plic_pend_hmr pw_plic_pend_mem pw_plic_pend_uart pw_plic_meip} { _w $g $T/$s }
_w $g $T/pw_plic_top_id dec
foreach s {pw_plic_claim_io pw_plic_cmpl_io pw_plic_claim_hmr pw_plic_cmpl_hmr pw_plic_claim_mem pw_plic_cmpl_mem pw_plic_claim_uart pw_plic_cmpl_uart} { _w $g $T/$s }

set g [_grp "7 TMR memories"]
foreach s {pw_mem_itcm_err pw_mem_dtcm_err pw_mem_ctrl_err pw_mem_itcm_flag pw_mem_dtcm_flag pw_scrub_read} { _w $g $T/$s bin }
foreach s {pw_mem_itcm_addr pw_mem_dtcm_addr} { _w $g $T/$s hex }
foreach s {itcm_hold itcm_resync dtcm_hold dtcm_resync} { _w $g $CPU/$s bin }

set g [_grp "8 ITCM fetch bus (voted)"]
foreach s {ifu2itcm_icb_cmd_valid ifu2itcm_icb_cmd_ready} { _w $g $CPU/$s }
_w $g $CPU/ifu2itcm_icb_cmd_addr hex
foreach s {ifu2itcm_icb_rsp_valid ifu2itcm_icb_rsp_ready ifu2itcm_icb_rsp_err} { _w $g $CPU/$s }
_w $g $CPU/ifu2itcm_icb_rsp_rdata hex

set g [_grp "9 DTCM bus (voted)"]
foreach s {lsu2dtcm_icb_cmd_valid lsu2dtcm_icb_cmd_ready lsu2dtcm_icb_cmd_read} { _w $g $CPU/$s }
foreach s {lsu2dtcm_icb_cmd_addr lsu2dtcm_icb_cmd_wdata lsu2dtcm_icb_cmd_wmask} { _w $g $CPU/$s hex }
foreach s {lsu2dtcm_icb_rsp_valid lsu2dtcm_icb_rsp_ready lsu2dtcm_icb_rsp_err} { _w $g $CPU/$s }
_w $g $CPU/lsu2dtcm_icb_rsp_rdata hex

if {[llength [get_objects -quiet $T/spi_flash_sck]]} {
  set g [_grp "10 SPI flash (SPI_LOAD)"]
  foreach s {spi_flash_cs_n spi_flash_sck spi_flash_mosi spi_flash_miso} { _w $g $T/$s }
}

puts "wave_debug: case $_cfg(tag), dump $_cfg(dump), run $_cfg(run)"
if {$_cfg(run) eq "all"} { run -all } elseif {$_cfg(run) ne "none"} { run $_cfg(run) }
if {$_cfg(dump) eq "vcd"} { flush_vcd ; close_vcd }
