// HMR/TMR: optional synthesizable laboratory RF fault interface.
`ifdef TMRO_BOARD_FI
  input wire lab_hold, lab_resume, lab_irq, lab_started,
  input wire [31:0] lab_entry,
  output wire lab_quiet,
  input wire [2:0] lab_fire,
  input wire [1:0] lab_domain,
  input wire [31:0] lab_address,
  input wire [4:0] lab_reg,
  input wire [31:0] lab_mask,
  output wire [2:0] lab_ack, lab_error,
  output wire [95:0] lab_pre, lab_post,
  output wire [2:0] lab_critical,
  output wire [31:0] lab_boot, lab_ready,
`endif
