// HMR/TMR: optional synthesizable laboratory RF fault interface.
`ifdef TMRO_BOARD_FI
  input wire lab_fire,
  input wire [1:0] lab_domain,
  input wire [31:0] lab_address,
  input wire [4:0] lab_reg,
  input wire [31:0] lab_mask,
  output wire lab_ack, lab_error,
  output wire [31:0] lab_pre, lab_post,
  output wire lab_critical,
  output wire [31:0] lab_boot, lab_ready,
`endif
