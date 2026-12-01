// TMR unit: core output voter, shadow registers and HMR controller.

// HMR/TMR portability: each compilation unit owns its configuration macros.
`include "e203_defines.v"

import e203_in_out_pkg::*;

`default_nettype none

module triple_unit(
    input  wire e203_output_t        i_core0_outputs_core,
    input  wire e203_output_t        i_core1_outputs_core,
    input  wire e203_output_t        i_core2_outputs_core,
    output e203_output_t             o_majority_output,
    output wire  [2:0]               i_core_sel     ,
    output wire                      i_csr_ena      ,
    output wire                      i_csr_wr_en    ,
    output wire                      i_csr_rd_en    ,
    output wire  [11:0]              i_csr_idx      ,
    output wire  [31:0]              i_wbck_csr_dat ,
    input  wire  [31:0]              o_read_csr_dat ,

    input  wire                      clk,
    input  wire                      rst_n,

    input  wire                      enable,
    input  wire  [31:0]              icb_rd_addr,
    input  wire  [11:0]              csr_idx,

    output wire                      busy,
    output wire                      done,
    output wire                      error,
    output wire [2:0]                 safety_pair_diff,
    output wire                      safety_compare_valid,
    output wire                      safety_recover_done,

    input  wire                      lsu2dtcm_icb_cmd_valid,
    output wire                      lsu2dtcm_icb_cmd_ready,
    input  wire  [31:0]              lsu2dtcm_icb_cmd_addr,
    input  wire                      lsu2dtcm_icb_cmd_read,
    input  wire  [31:0]              lsu2dtcm_icb_cmd_wdata,
    input  wire  [3:0]               lsu2dtcm_icb_cmd_wmask,
    input  wire                      lsu2dtcm_icb_cmd_lock,
    input  wire                      lsu2dtcm_icb_cmd_excl,
    input  wire  [1:0]               lsu2dtcm_icb_cmd_size,

    output wire                      lsu2dtcm_icb_rsp_valid,
    input  wire                      lsu2dtcm_icb_rsp_ready,
    output wire                      lsu2dtcm_icb_rsp_err,
    output wire                      lsu2dtcm_icb_rsp_excl_ok,
    output wire  [31:0]              lsu2dtcm_icb_rsp_rdata,

    output wire                      o_rf_we,
    output wire  [`E203_RFIDX_WIDTH-1:0] o_rf_waddr,
    output wire  [31:0]              o_rf_wdata,
    output wire                      o_csr_we,
    output wire  [11:0]              o_csr_waddr,
    output wire  [31:0]              o_csr_wdata,
    input  wire  [`E203_ADDR_SIZE-1:0] HMR_apb_paddr,
    input  wire                      HMR_apb_pwrite,
    input  wire                      HMR_apb_pselx,
    input  wire                      HMR_apb_penable,
    input  wire  [`E203_XLEN-1:0]    HMR_apb_pwdata,
    output wire  [`E203_XLEN-1:0]    HMR_apb_prdata,

    output wire  [`E203_PC_SIZE-1:0] o_pc_shadow,
    output wire                      o_pc_ena,

    output wire                      o_hmr_drain,

    output wire                      o_hmr_irq,

    output wire                      o_core_rst,
    input  wire                      i_hmr_claim,
    output wire                      o_hmr_irq_retract,

    input  wire  [2:0]               i_itcm_err_ev,
    input  wire  [2:0]               i_dtcm_err_ev,
    input  wire                      i_tcm_ctrl_err_ev,
    input  wire                      i_itcm_scrub_hit,
    input  wire  [15:0]              i_itcm_err_addr,
    input  wire  [15:0]              i_dtcm_err_addr,
    input  wire                      i_scrub_pass_ev,
    input  wire                      i_dtcm_resync_ev,
    output wire                      o_scrub_en,
    output wire  [15:0]              o_scrub_interval,
    output wire                      o_hmr_mem_irq
);

logic [2:0] error_o;

voter_logic u_voter_logic (
    .i_core0_outputs_core(i_core0_outputs_core),
    .i_core1_outputs_core(i_core1_outputs_core),
    .i_core2_outputs_core(i_core2_outputs_core),
    .o_majority_output   (o_majority_output),
    .error_o             (error_o),
    .pair_diff           (safety_pair_diff)
);

logic        recover_en;
logic        recover_done;
logic [2:0]  error_mask;

logic        restore_active;
logic        drain_tmo;
assign i_core_sel  = {3{restore_active}};
assign o_hmr_drain = recover_en;
assign i_csr_rd_en = 1'b0;

assign busy  = recover_en;
assign done  = recover_done;
assign safety_recover_done = recover_done;
assign safety_compare_valid = !restore_active;
assign error = |error_o;

csr_triple_controller #(
    .APB_ADDR_WIDTH (12)
) u_csr_triple_controller (
    .PCLK        (clk),
    .PRESETn     (rst_n),
    .PADDR       (HMR_apb_paddr[11:0]),
    .PWDATA      (HMR_apb_pwdata),
    .PWRITE      (HMR_apb_pwrite),
    .PSEL        (HMR_apb_pselx),
    .PENABLE     (HMR_apb_penable),
    .PRDATA      (HMR_apb_prdata),

    .PREADY      (),
    .PSLVERR     (),
    .error       (error_o),
    .enable      (recover_en),
    .error_mask  (error_mask),
    .recover_done(recover_done),
    .hmr_claim   (i_hmr_claim),
    .o_hmr_irq   (o_hmr_irq),
    .o_hmr_irq_retract(o_hmr_irq_retract),
    .drain_tmo   (drain_tmo),
    .itcm_err_ev     (i_itcm_err_ev),
    .dtcm_err_ev     (i_dtcm_err_ev),
    .tcm_ctrl_err_ev (i_tcm_ctrl_err_ev),
    .itcm_scrub_hit  (i_itcm_scrub_hit),
    .itcm_err_addr   (i_itcm_err_addr),
    .dtcm_err_addr   (i_dtcm_err_addr),
    .scrub_pass_ev   (i_scrub_pass_ev),
    .dtcm_resync_ev  (i_dtcm_resync_ev),
    .o_scrub_en      (o_scrub_en),
    .o_scrub_interval(o_scrub_interval),
    .o_hmr_mem_irq   (o_hmr_mem_irq)
);

logic [31:0]                   rd_data;
logic                          rd_data_valid;
logic [`E203_RFIDX_WIDTH-1:0]  shadow_rf_waddr;
logic                          shadow_csr_we;
logic [11:0]                   shadow_csr_waddr;
logic [31:0]                   shadow_csr_wdata;

shadow_register u_shadow_register (
    .clk           (clk),
    .rst_n         (rst_n),
    .o_pc_shadow   (o_pc_shadow),
    .o_pc_ena      (o_pc_ena),

    .pc_we         (1'b1),
    .pc_wdata      (o_majority_output.inspect_pc),

    .i_rf_we       (o_majority_output.o_wbck_ena),
    .i_rf_waddr    (o_majority_output.o_wbck_rdidx),
    .i_rf_wdata    (o_majority_output.o_wbck_wdat),

    .csr_ena       (o_majority_output.csr_ena),
    .csr_idx       (o_majority_output.csr_idx),
    .csr_rd_en     (o_majority_output.csr_rd_en),
    .csr_wr_en     (o_majority_output.csr_wr_en),
    .read_csr_dat  (),
    .wbck_csr_dat  (o_majority_output.wbck_csr_dat),

    .rd_sel        (2'b00),
    .rd_rf_addr    ('0),
    .rd_csr_addr   ('0),

    .r_data        (rd_data),
    .r_data_valid  (rd_data_valid),

    .single_err    (),
    .double_err    (),

    .o_rf_we       (o_rf_we),
    .o_rf_waddr    (shadow_rf_waddr),
    .o_rf_wdata    (o_rf_wdata),
    .o_csr_we      (shadow_csr_we),
    .o_csr_waddr   (shadow_csr_waddr),
    .o_csr_wdata   (shadow_csr_wdata),

    .recover_en    (recover_en),

    .i_hmr_quiet   (o_majority_output.hmr_quiet),
    .i_resume_pc   (o_majority_output.hmr_resume_pc),
    .o_restore_active(restore_active),
    .o_core_rst      (o_core_rst),
    .o_drain_tmo     (drain_tmo),

    .i_cmt_badaddr     (o_majority_output.cmt_badaddr),
    .i_cmt_badaddr_ena (o_majority_output.cmt_badaddr_ena),
    .i_cmt_epc         (o_majority_output.cmt_epc),
    .i_cmt_epc_ena     (o_majority_output.cmt_epc_ena),
    .i_cmt_cause       (o_majority_output.cmt_cause),
    .i_cmt_cause_ena   (o_majority_output.cmt_cause_ena),
    .i_cmt_instret_ena (o_majority_output.cmt_instret_ena),
    .i_cmt_status_ena  (o_majority_output.cmt_status_ena),
    .i_cmt_mret_ena    (o_majority_output.cmt_mret_ena),
    .o_recover_done(recover_done)
);

assign o_rf_waddr     = shadow_rf_waddr;

assign i_csr_ena      = shadow_csr_we;
assign i_csr_wr_en    = shadow_csr_we;
assign i_csr_idx      = shadow_csr_waddr;
assign i_wbck_csr_dat = shadow_csr_wdata;

assign o_csr_we       = shadow_csr_we;
assign o_csr_waddr    = shadow_csr_waddr;
assign o_csr_wdata    = shadow_csr_wdata;

endmodule : triple_unit

`default_nettype wire
