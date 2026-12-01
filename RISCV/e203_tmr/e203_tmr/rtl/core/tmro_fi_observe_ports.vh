`ifdef TMRO_BOARD_FI
  output wire lab_clk, lab_reset_n,
  output wire [31:0] lab_monitor, lab_pc, lab_gpio_a, lab_gpio_b,
  // HMR/TMR F-8: voted CPU peripheral endpoint for application IPC.
  output wire [11:0] lab_ipc_addr,
  output wire lab_ipc_sel,lab_ipc_enable,lab_ipc_write,
  output wire [31:0] lab_ipc_wdata,
  input tri0 [31:0] lab_ipc_rdata,
  input tri0 lab_ipc_irq,
`endif
