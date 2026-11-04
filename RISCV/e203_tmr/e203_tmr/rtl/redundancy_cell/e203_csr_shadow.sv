// Triplicated shadow CSR file with restore FSM for TMR recovery.

`include "e203_defines.v"

module e203_csr_shadow(
  input nonflush_cmt_ena,
`ifdef E203_HAS_NICE
  output nice_xs_off,
`endif

  input csr_ena,
  input csr_wr_en,
  input csr_rd_en,
  input [12-1:0] csr_idx,

  output csr_access_ilgl,
  output tm_stop,
  output core_cgstop,
  output tcm_cgstop,
  output itcm_nohold,
  output mdv_nob2b,

  output [`E203_XLEN-1:0] read_csr_dat,
  input  [`E203_XLEN-1:0] wbck_csr_dat,

  input  [`E203_HART_ID_W-1:0] core_mhartid,
  input  ext_irq_r,
  input  sft_irq_r,
  input  tmr_irq_r,

  output status_mie_r,
  output mtie_r,
  output msie_r,
  output meie_r,

  output wr_dcsr_ena    ,
  output wr_dpc_ena     ,
  output wr_dscratch_ena,

  input [`E203_XLEN-1:0] dcsr_r    ,
  input [`E203_PC_SIZE-1:0] dpc_r     ,
  input [`E203_XLEN-1:0] dscratch_r,

  output [`E203_XLEN-1:0] wr_csr_nxt    ,

  input  dbg_mode,
  input  dbg_stopcycle,

  output u_mode,
  output s_mode,
  output h_mode,
  output m_mode,

  input [`E203_ADDR_SIZE-1:0] cmt_badaddr,
  input cmt_badaddr_ena,
  input [`E203_PC_SIZE-1:0] cmt_epc,
  input cmt_epc_ena,
  input [`E203_XLEN-1:0] cmt_cause,
  input cmt_cause_ena,
  input cmt_status_ena,
  input cmt_instret_ena,

  input                      cmt_mret_ena,
  output[`E203_PC_SIZE-1:0]  csr_epc_r,
  output[`E203_PC_SIZE-1:0]  csr_dpc_r,
  output[`E203_XLEN-1:0]     csr_mtvec_r,

  input  clk_aon,
  input  clk,
  input  rst_n,

  input   start,
  output reg  done,
  output reg  busy,

  output reg  rf_we,
  output reg [12-1:0] rf_waddr,
  output reg [`E203_XLEN-1:0] rf_wdata,

  output csr_vote_error,
  output [2:0] csr_vote_error_cba
  );
parameter int NUM_WRITE   = 32;
parameter int ADDR_STRIDE = 4;

assign csr_access_ilgl = 1'b0
                ;

wire wbck_csr_wen = csr_wr_en & csr_ena & (~csr_access_ilgl);
wire read_csr_ena = csr_rd_en & csr_ena & (~csr_access_ilgl);

wire [1:0] priv_mode = u_mode ? 2'b00 :
                       s_mode ? 2'b01 :
                       h_mode ? 2'b10 :
                       m_mode ? 2'b11 :
                                2'b11;

wire sel_ustatus = (csr_idx == 12'h000);
wire sel_mstatus = (csr_idx == 12'h300);

wire rd_ustatus = sel_ustatus & csr_rd_en;
wire rd_mstatus = sel_mstatus & csr_rd_en;
wire wr_ustatus = sel_ustatus & csr_wr_en;
wire wr_mstatus = sel_mstatus & csr_wr_en;

wire status_mpie_r_a, status_mpie_r_b, status_mpie_r_c;

wire status_mpie_ena  =

        (wr_mstatus & wbck_csr_wen) |

        cmt_mret_ena |

        cmt_status_ena;

wire status_mpie_nxt    =

    cmt_status_ena ? status_mie_r :

    cmt_mret_ena  ? 1'b1 :

    (wr_mstatus & wbck_csr_wen) ? wbck_csr_dat[7] :
                  status_mpie_r_a;

(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(1) status_mpie_dfflr_a (status_mpie_ena, status_mpie_nxt, status_mpie_r_a, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(1) status_mpie_dfflr_b (status_mpie_ena, status_mpie_nxt, status_mpie_r_b, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(1) status_mpie_dfflr_c (status_mpie_ena, status_mpie_nxt, status_mpie_r_c, clk, rst_n);

wire status_mie_ena  = status_mpie_ena;
wire status_mie_nxt    =

     cmt_status_ena ? 1'b0 :

    cmt_mret_ena ? status_mpie_r_a :

    (wr_mstatus & wbck_csr_wen) ? wbck_csr_dat[3] :
                  status_mie_r;

wire status_mie_r_a, status_mie_r_b, status_mie_r_c;
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(1) status_mie_dfflr_a (status_mie_ena, status_mie_nxt, status_mie_r_a, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(1) status_mie_dfflr_b (status_mie_ena, status_mie_nxt, status_mie_r_b, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(1) status_mie_dfflr_c (status_mie_ena, status_mie_nxt, status_mie_r_c, clk, rst_n);
assign status_mie_r = status_mie_r_a;

wire [1:0] status_fs_r;
wire [1:0] status_xs_r;
wire status_sd_r = (status_fs_r == 2'b11) | (status_xs_r == 2'b11);

assign status_xs_r = 2'b0;

`ifdef E203_HAS_NICE

assign nice_xs_off = 1'b0;
`endif

`ifndef E203_HAS_FPU

assign status_fs_r = 2'b0;
`endif

wire [`E203_XLEN-1:0] status_r;
assign status_r[31]    = status_sd_r;
assign status_r[30:23] = 8'b0;
assign status_r[22:17] = 6'b0;
assign status_r[16:15] = status_xs_r;
assign status_r[14:13] = status_fs_r;
assign status_r[12:11] = 2'b11;
assign status_r[10:9]  = 2'b0;
assign status_r[8]     = 1'b0;
assign status_r[7]     = status_mpie_r_a;
assign status_r[6]     = 1'b0;
assign status_r[5]     = 1'b0;
assign status_r[4]     = 1'b0;
assign status_r[3]     = status_mie_r_a;
assign status_r[2]     = 1'b0;
assign status_r[1]     = 1'b0;
assign status_r[0]     = 1'b0;

wire [`E203_XLEN-1:0] status_r_b = {status_r[31:8], status_mpie_r_b, 3'b0, status_mie_r_b, 3'b0};
wire [`E203_XLEN-1:0] status_r_c = {status_r[31:8], status_mpie_r_c, 3'b0, status_mie_r_c, 3'b0};

wire [`E203_XLEN-1:0] csr_mstatus = status_r;
wire [`E203_XLEN-1:0] csr_mstatus_b = status_r_b;
wire [`E203_XLEN-1:0] csr_mstatus_c = status_r_c;

wire sel_mie = (csr_idx == 12'h304);
wire rd_mie = sel_mie & csr_rd_en;
wire wr_mie = sel_mie & csr_wr_en;
wire mie_ena = wr_mie & wbck_csr_wen;
wire [`E203_XLEN-1:0] mie_r_a, mie_r_b, mie_r_c;
wire [`E203_XLEN-1:0] mie_nxt;
assign mie_nxt[31:12] = 20'b0;
assign mie_nxt[11] = wbck_csr_dat[11];
assign mie_nxt[10:8] = 3'b0;
assign mie_nxt[ 7] = wbck_csr_dat[ 7];
assign mie_nxt[6:4] = 3'b0;
assign mie_nxt[ 3] = wbck_csr_dat[ 3];
assign mie_nxt[2:0] = 3'b0;
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) mie_dfflr_a (mie_ena, mie_nxt, mie_r_a, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) mie_dfflr_b (mie_ena, mie_nxt, mie_r_b, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) mie_dfflr_c (mie_ena, mie_nxt, mie_r_c, clk, rst_n);
wire [`E203_XLEN-1:0] csr_mie = mie_r_a;
wire [`E203_XLEN-1:0] csr_mie_b = mie_r_b;
wire [`E203_XLEN-1:0] csr_mie_c = mie_r_c;

assign meie_r = csr_mie[11];
assign mtie_r = csr_mie[ 7];
assign msie_r = csr_mie[ 3];

wire sel_mip = (csr_idx == 12'h344);
wire rd_mip = sel_mip & csr_rd_en;

wire meip_r_a, meip_r_b, meip_r_c;
wire msip_r_a, msip_r_b, msip_r_c;
wire mtip_r_a, mtip_r_b, mtip_r_c;
(* DONT_TOUCH = "true" *) sirv_gnrl_dffr #(1) meip_dffr_a (ext_irq_r, meip_r_a, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dffr #(1) meip_dffr_b (ext_irq_r, meip_r_b, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dffr #(1) meip_dffr_c (ext_irq_r, meip_r_c, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dffr #(1) msip_dffr_a (sft_irq_r, msip_r_a, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dffr #(1) msip_dffr_b (sft_irq_r, msip_r_b, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dffr #(1) msip_dffr_c (sft_irq_r, msip_r_c, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dffr #(1) mtip_dffr_a (tmr_irq_r, mtip_r_a, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dffr #(1) mtip_dffr_b (tmr_irq_r, mtip_r_b, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dffr #(1) mtip_dffr_c (tmr_irq_r, mtip_r_c, clk, rst_n);

wire [`E203_XLEN-1:0] ip_r;
assign ip_r[31:12] = 20'b0;
assign ip_r[11] = meip_r_a;
assign ip_r[10:8] = 3'b0;
assign ip_r[ 7] = mtip_r_a;
assign ip_r[6:4] = 3'b0;
assign ip_r[ 3] = msip_r_a;
assign ip_r[2:0] = 3'b0;
wire [`E203_XLEN-1:0] csr_mip = ip_r;

wire [`E203_XLEN-1:0] ip_r_b = {20'b0, meip_r_b, 3'b0, mtip_r_b, 3'b0, msip_r_b, 3'b0};
wire [`E203_XLEN-1:0] ip_r_c = {20'b0, meip_r_c, 3'b0, mtip_r_c, 3'b0, msip_r_c, 3'b0};
wire [`E203_XLEN-1:0] csr_mip_b = ip_r_b;
wire [`E203_XLEN-1:0] csr_mip_c = ip_r_c;

wire sel_mtvec = (csr_idx == 12'h305);
wire rd_mtvec = csr_rd_en & sel_mtvec;
`ifdef E203_SUPPORT_MTVEC
wire wr_mtvec = sel_mtvec & csr_wr_en;
wire mtvec_ena = (wr_mtvec & wbck_csr_wen);
wire [`E203_XLEN-1:0] mtvec_r_a, mtvec_r_b, mtvec_r_c;
wire [`E203_XLEN-1:0] mtvec_nxt = wbck_csr_dat;
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) mtvec_dfflr_a (mtvec_ena, mtvec_nxt, mtvec_r_a, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) mtvec_dfflr_b (mtvec_ena, mtvec_nxt, mtvec_r_b, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) mtvec_dfflr_c (mtvec_ena, mtvec_nxt, mtvec_r_c, clk, rst_n);
wire [`E203_XLEN-1:0] csr_mtvec = mtvec_r_a;
wire [`E203_XLEN-1:0] csr_mtvec_b = mtvec_r_b;
wire [`E203_XLEN-1:0] csr_mtvec_c = mtvec_r_c;
`else

wire [`E203_XLEN-1:0] csr_mtvec = `E203_MTVEC_TRAP_BASE;

wire [`E203_XLEN-1:0] csr_mtvec_b = csr_mtvec;
wire [`E203_XLEN-1:0] csr_mtvec_c = csr_mtvec;
`endif
assign csr_mtvec_r = csr_mtvec;

wire sel_mscratch = (csr_idx == 12'h340);
wire rd_mscratch = sel_mscratch & csr_rd_en;
`ifdef E203_SUPPORT_MSCRATCH
wire wr_mscratch = sel_mscratch & csr_wr_en;
wire mscratch_ena = (wr_mscratch & wbck_csr_wen);
wire [`E203_XLEN-1:0] mscratch_r_a, mscratch_r_b, mscratch_r_c;
wire [`E203_XLEN-1:0] mscratch_nxt = wbck_csr_dat;
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) mscratch_dfflr_a (mscratch_ena, mscratch_nxt, mscratch_r_a, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) mscratch_dfflr_b (mscratch_ena, mscratch_nxt, mscratch_r_b, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) mscratch_dfflr_c (mscratch_ena, mscratch_nxt, mscratch_r_c, clk, rst_n);
wire [`E203_XLEN-1:0] csr_mscratch = mscratch_r_a;
wire [`E203_XLEN-1:0] csr_mscratch_b = mscratch_r_b;
wire [`E203_XLEN-1:0] csr_mscratch_c = mscratch_r_c;
`else
wire [`E203_XLEN-1:0] csr_mscratch = `E203_XLEN'b0;
wire [`E203_XLEN-1:0] csr_mscratch_b = `E203_XLEN'b0;
wire [`E203_XLEN-1:0] csr_mscratch_c = `E203_XLEN'b0;
`endif

wire sel_mcycle    = (csr_idx == 12'hB00);
wire sel_mcycleh   = (csr_idx == 12'hB80);
wire sel_minstret  = (csr_idx == 12'hB02);
wire sel_minstreth = (csr_idx == 12'hB82);

wire sel_counterstop = (csr_idx == 12'hBFF);

wire sel_mcgstop = (csr_idx == 12'hBFE);

wire sel_itcmnohold = (csr_idx == 12'hBFD);

wire sel_mdvnob2b = (csr_idx == 12'hBF0);

wire rd_mcycle     = csr_rd_en & sel_mcycle   ;
wire rd_mcycleh    = csr_rd_en & sel_mcycleh  ;
wire rd_minstret   = csr_rd_en & sel_minstret ;
wire rd_minstreth  = csr_rd_en & sel_minstreth;

wire rd_itcmnohold   = csr_rd_en & sel_itcmnohold;
wire rd_mdvnob2b   = csr_rd_en & sel_mdvnob2b;
wire rd_counterstop  = csr_rd_en & sel_counterstop;
wire rd_mcgstop       = csr_rd_en & sel_mcgstop;

`ifdef E203_SUPPORT_MCYCLE_MINSTRET
wire wr_mcycle     = csr_wr_en & sel_mcycle   ;
wire wr_mcycleh    = csr_wr_en & sel_mcycleh  ;
wire wr_minstret   = csr_wr_en & sel_minstret ;
wire wr_minstreth  = csr_wr_en & sel_minstreth;

wire wr_itcmnohold   = csr_wr_en & sel_itcmnohold ;
wire wr_mdvnob2b   = csr_wr_en & sel_mdvnob2b ;
wire wr_counterstop  = csr_wr_en & sel_counterstop;
wire wr_mcgstop       = csr_wr_en & sel_mcgstop     ;

wire mcycle_wr_ena    = (wr_mcycle    & wbck_csr_wen);
wire mcycleh_wr_ena   = (wr_mcycleh   & wbck_csr_wen);
wire minstret_wr_ena  = (wr_minstret  & wbck_csr_wen);
wire minstreth_wr_ena = (wr_minstreth & wbck_csr_wen);

wire itcmnohold_wr_ena  = (wr_itcmnohold  & wbck_csr_wen);
wire mdvnob2b_wr_ena  = (wr_mdvnob2b  & wbck_csr_wen);
wire counterstop_wr_ena = (wr_counterstop & wbck_csr_wen);
wire mcgstop_wr_ena      = (wr_mcgstop      & wbck_csr_wen);

wire [`E203_XLEN-1:0] mcycle_r_a, mcycle_r_b, mcycle_r_c;
wire [`E203_XLEN-1:0] mcycleh_r_a, mcycleh_r_b, mcycleh_r_c;
wire [`E203_XLEN-1:0] minstret_r_a, minstret_r_b, minstret_r_c;
wire [`E203_XLEN-1:0] minstreth_r_a, minstreth_r_b, minstreth_r_c;

wire cy_stop;
wire ir_stop;

wire stop_cycle_in_dbg = dbg_stopcycle & dbg_mode;

wire mcycle_ena    = mcycle_wr_ena    |
                     ((~cy_stop) & (~stop_cycle_in_dbg) & (1'b1));
wire mcycleh_ena   = mcycleh_wr_ena   |
                     ((~cy_stop) & (~stop_cycle_in_dbg) & ((mcycle_r_a == (~(`E203_XLEN'b0)))));
wire minstret_ena  = minstret_wr_ena  |
                     ((~ir_stop) & (~stop_cycle_in_dbg) & (cmt_instret_ena));
wire minstreth_ena = minstreth_wr_ena |
                     ((~ir_stop) & (~stop_cycle_in_dbg) & ((cmt_instret_ena & (minstret_r_a == (~(`E203_XLEN'b0))))));

wire [`E203_XLEN-1:0] mcycle_nxt    = mcycle_wr_ena    ? wbck_csr_dat : (mcycle_r_a    + 1'b1);
wire [`E203_XLEN-1:0] mcycleh_nxt   = mcycleh_wr_ena   ? wbck_csr_dat : (mcycleh_r_a   + 1'b1);
wire [`E203_XLEN-1:0] minstret_nxt  = minstret_wr_ena  ? wbck_csr_dat : (minstret_r_a  + 1'b1);
wire [`E203_XLEN-1:0] minstreth_nxt = minstreth_wr_ena ? wbck_csr_dat : (minstreth_r_a + 1'b1);

(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) mcycle_dfflr_a (mcycle_ena, mcycle_nxt, mcycle_r_a   , clk_aon, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) mcycle_dfflr_b (mcycle_ena, mcycle_nxt, mcycle_r_b   , clk_aon, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) mcycle_dfflr_c (mcycle_ena, mcycle_nxt, mcycle_r_c   , clk_aon, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) mcycleh_dfflr_a (mcycleh_ena, mcycleh_nxt, mcycleh_r_a  , clk_aon, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) mcycleh_dfflr_b (mcycleh_ena, mcycleh_nxt, mcycleh_r_b  , clk_aon, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) mcycleh_dfflr_c (mcycleh_ena, mcycleh_nxt, mcycleh_r_c  , clk_aon, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) minstret_dfflr_a (minstret_ena, minstret_nxt, minstret_r_a , clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) minstret_dfflr_b (minstret_ena, minstret_nxt, minstret_r_b , clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) minstret_dfflr_c (minstret_ena, minstret_nxt, minstret_r_c , clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) minstreth_dfflr_a (minstreth_ena, minstreth_nxt, minstreth_r_a, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) minstreth_dfflr_b (minstreth_ena, minstreth_nxt, minstreth_r_b, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) minstreth_dfflr_c (minstreth_ena, minstreth_nxt, minstreth_r_c, clk, rst_n);

wire [`E203_XLEN-1:0] counterstop_r_a, counterstop_r_b, counterstop_r_c;
wire counterstop_ena = counterstop_wr_ena;
wire [`E203_XLEN-1:0] counterstop_nxt = {29'b0,wbck_csr_dat[2:0]};
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) counterstop_dfflr_a (counterstop_ena, counterstop_nxt, counterstop_r_a, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) counterstop_dfflr_b (counterstop_ena, counterstop_nxt, counterstop_r_b, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) counterstop_dfflr_c (counterstop_ena, counterstop_nxt, counterstop_r_c, clk, rst_n);

wire [`E203_XLEN-1:0] csr_mcycle      = mcycle_r_a;
wire [`E203_XLEN-1:0] csr_mcycle_b    = mcycle_r_b;
wire [`E203_XLEN-1:0] csr_mcycle_c    = mcycle_r_c;
wire [`E203_XLEN-1:0] csr_mcycleh     = mcycleh_r_a;
wire [`E203_XLEN-1:0] csr_mcycleh_b   = mcycleh_r_b;
wire [`E203_XLEN-1:0] csr_mcycleh_c   = mcycleh_r_c;
wire [`E203_XLEN-1:0] csr_minstret    = minstret_r_a;
wire [`E203_XLEN-1:0] csr_minstret_b  = minstret_r_b;
wire [`E203_XLEN-1:0] csr_minstret_c  = minstret_r_c;
wire [`E203_XLEN-1:0] csr_minstreth   = minstreth_r_a;
wire [`E203_XLEN-1:0] csr_minstreth_b = minstreth_r_b;
wire [`E203_XLEN-1:0] csr_minstreth_c = minstreth_r_c;
wire [`E203_XLEN-1:0] csr_counterstop   = counterstop_r_a;
wire [`E203_XLEN-1:0] csr_counterstop_b = counterstop_r_b;
wire [`E203_XLEN-1:0] csr_counterstop_c = counterstop_r_c;
`else
wire [`E203_XLEN-1:0] csr_mcycle    = `E203_XLEN'b0;
wire [`E203_XLEN-1:0] csr_mcycle_b  = `E203_XLEN'b0;
wire [`E203_XLEN-1:0] csr_mcycle_c  = `E203_XLEN'b0;
wire [`E203_XLEN-1:0] csr_mcycleh   = `E203_XLEN'b0;
wire [`E203_XLEN-1:0] csr_mcycleh_b = `E203_XLEN'b0;
wire [`E203_XLEN-1:0] csr_mcycleh_c = `E203_XLEN'b0;
wire [`E203_XLEN-1:0] csr_minstret  = `E203_XLEN'b0;
wire [`E203_XLEN-1:0] csr_minstret_b = `E203_XLEN'b0;
wire [`E203_XLEN-1:0] csr_minstret_c = `E203_XLEN'b0;
wire [`E203_XLEN-1:0] csr_minstreth  = `E203_XLEN'b0;
wire [`E203_XLEN-1:0] csr_minstreth_b = `E203_XLEN'b0;
wire [`E203_XLEN-1:0] csr_minstreth_c = `E203_XLEN'b0;
wire [`E203_XLEN-1:0] csr_counterstop = `E203_XLEN'b0;
wire [`E203_XLEN-1:0] csr_counterstop_b = `E203_XLEN'b0;
wire [`E203_XLEN-1:0] csr_counterstop_c = `E203_XLEN'b0;
`endif

wire [`E203_XLEN-1:0] itcmnohold_r_a, itcmnohold_r_b, itcmnohold_r_c;
wire itcmnohold_ena = itcmnohold_wr_ena;
wire [`E203_XLEN-1:0] itcmnohold_nxt = {31'b0,wbck_csr_dat[0]};
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) itcmnohold_dfflr_a (itcmnohold_ena, itcmnohold_nxt, itcmnohold_r_a, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) itcmnohold_dfflr_b (itcmnohold_ena, itcmnohold_nxt, itcmnohold_r_b, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) itcmnohold_dfflr_c (itcmnohold_ena, itcmnohold_nxt, itcmnohold_r_c, clk, rst_n);

wire [`E203_XLEN-1:0] csr_itcmnohold   = itcmnohold_r_a;
wire [`E203_XLEN-1:0] csr_itcmnohold_b = itcmnohold_r_b;
wire [`E203_XLEN-1:0] csr_itcmnohold_c = itcmnohold_r_c;

wire [`E203_XLEN-1:0] mdvnob2b_r_a, mdvnob2b_r_b, mdvnob2b_r_c;
wire mdvnob2b_ena = mdvnob2b_wr_ena;
wire [`E203_XLEN-1:0] mdvnob2b_nxt = {31'b0,wbck_csr_dat[0]};
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) mdvnob2b_dfflr_a (mdvnob2b_ena, mdvnob2b_nxt, mdvnob2b_r_a, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) mdvnob2b_dfflr_b (mdvnob2b_ena, mdvnob2b_nxt, mdvnob2b_r_b, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) mdvnob2b_dfflr_c (mdvnob2b_ena, mdvnob2b_nxt, mdvnob2b_r_c, clk, rst_n);

wire [`E203_XLEN-1:0] csr_mdvnob2b   = mdvnob2b_r_a;
wire [`E203_XLEN-1:0] csr_mdvnob2b_b = mdvnob2b_r_b;
wire [`E203_XLEN-1:0] csr_mdvnob2b_c = mdvnob2b_r_c;

assign cy_stop = counterstop_r_a[0];
assign tm_stop = counterstop_r_a[1];
assign ir_stop = counterstop_r_a[2];

assign itcm_nohold = itcmnohold_r_a[0];
assign mdv_nob2b = mdvnob2b_r_a[0];

wire [`E203_XLEN-1:0] mcgstop_r_a, mcgstop_r_b, mcgstop_r_c;
wire mcgstop_ena = mcgstop_wr_ena;
wire [`E203_XLEN-1:0] mcgstop_nxt = {30'b0,wbck_csr_dat[1:0]};
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) mcgstop_dfflr_a (mcgstop_ena, mcgstop_nxt, mcgstop_r_a, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) mcgstop_dfflr_b (mcgstop_ena, mcgstop_nxt, mcgstop_r_b, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) mcgstop_dfflr_c (mcgstop_ena, mcgstop_nxt, mcgstop_r_c, clk, rst_n);
wire [`E203_XLEN-1:0] csr_mcgstop   = mcgstop_r_a;
wire [`E203_XLEN-1:0] csr_mcgstop_b = mcgstop_r_b;
wire [`E203_XLEN-1:0] csr_mcgstop_c = mcgstop_r_c;
assign core_cgstop = mcgstop_r_a[0];
assign tcm_cgstop = mcgstop_r_a[1];

wire sel_mepc = (csr_idx == 12'h341);
wire rd_mepc = sel_mepc & csr_rd_en;
wire wr_mepc = sel_mepc & csr_wr_en;
wire epc_ena = (wr_mepc & wbck_csr_wen) | cmt_epc_ena;
wire [`E203_PC_SIZE-1:0] epc_r_a, epc_r_b, epc_r_c;
wire [`E203_PC_SIZE-1:0] epc_nxt;
assign epc_nxt[`E203_PC_SIZE-1:1] = cmt_epc_ena ? cmt_epc[`E203_PC_SIZE-1:1] : wbck_csr_dat[`E203_PC_SIZE-1:1];
assign epc_nxt[0] = 1'b0;
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_PC_SIZE) epc_dfflr_a (epc_ena, epc_nxt, epc_r_a, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_PC_SIZE) epc_dfflr_b (epc_ena, epc_nxt, epc_r_b, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_PC_SIZE) epc_dfflr_c (epc_ena, epc_nxt, epc_r_c, clk, rst_n);
wire [`E203_XLEN-1:0] csr_mepc;
wire dummy_0;
assign {dummy_0,csr_mepc} = {{`E203_XLEN+1-`E203_PC_SIZE{1'b0}},epc_r_a};
assign csr_epc_r = csr_mepc;

wire [`E203_XLEN-1:0] csr_mepc_b;
wire dummy_0_b;
assign {dummy_0_b,csr_mepc_b} = {{`E203_XLEN+1-`E203_PC_SIZE{1'b0}},epc_r_b};
wire [`E203_XLEN-1:0] csr_mepc_c;
wire dummy_0_c;
assign {dummy_0_c,csr_mepc_c} = {{`E203_XLEN+1-`E203_PC_SIZE{1'b0}},epc_r_c};

wire sel_mcause = (csr_idx == 12'h342);
wire rd_mcause = sel_mcause & csr_rd_en;
wire wr_mcause = sel_mcause & csr_wr_en;
wire cause_ena = (wr_mcause & wbck_csr_wen) | cmt_cause_ena;
wire [`E203_XLEN-1:0] cause_r_a, cause_r_b, cause_r_c;
wire [`E203_XLEN-1:0] cause_nxt;
assign cause_nxt[31]  = cmt_cause_ena ? cmt_cause[31] : wbck_csr_dat[31];
assign cause_nxt[30:4] = 27'b0;
assign cause_nxt[3:0] = cmt_cause_ena ? cmt_cause[3:0] : wbck_csr_dat[3:0];
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) cause_dfflr_a (cause_ena, cause_nxt, cause_r_a, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) cause_dfflr_b (cause_ena, cause_nxt, cause_r_b, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_XLEN) cause_dfflr_c (cause_ena, cause_nxt, cause_r_c, clk, rst_n);
wire [`E203_XLEN-1:0] csr_mcause   = cause_r_a;
wire [`E203_XLEN-1:0] csr_mcause_b = cause_r_b;
wire [`E203_XLEN-1:0] csr_mcause_c = cause_r_c;

wire sel_mbadaddr = (csr_idx == 12'h343);
wire rd_mbadaddr = sel_mbadaddr & csr_rd_en;
wire wr_mbadaddr = sel_mbadaddr & csr_wr_en;
wire cmt_trap_badaddr_ena = cmt_badaddr_ena;
wire badaddr_ena = (wr_mbadaddr & wbck_csr_wen) | cmt_trap_badaddr_ena;
wire [`E203_ADDR_SIZE-1:0] badaddr_r_a, badaddr_r_b, badaddr_r_c;
wire [`E203_ADDR_SIZE-1:0] badaddr_nxt;
assign badaddr_nxt = cmt_trap_badaddr_ena ? cmt_badaddr : wbck_csr_dat[`E203_ADDR_SIZE-1:0];
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_ADDR_SIZE) badaddr_dfflr_a (badaddr_ena, badaddr_nxt, badaddr_r_a, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_ADDR_SIZE) badaddr_dfflr_b (badaddr_ena, badaddr_nxt, badaddr_r_b, clk, rst_n);
(* DONT_TOUCH = "true" *) sirv_gnrl_dfflr #(`E203_ADDR_SIZE) badaddr_dfflr_c (badaddr_ena, badaddr_nxt, badaddr_r_c, clk, rst_n);
wire [`E203_XLEN-1:0] csr_mbadaddr;
wire dummy_1;
assign {dummy_1,csr_mbadaddr} = {{`E203_XLEN+1-`E203_ADDR_SIZE{1'b0}},badaddr_r_a};

wire [`E203_XLEN-1:0] csr_mbadaddr_b;
wire dummy_1_b;
assign {dummy_1_b,csr_mbadaddr_b} = {{`E203_XLEN+1-`E203_ADDR_SIZE{1'b0}},badaddr_r_b};
wire [`E203_XLEN-1:0] csr_mbadaddr_c;
wire dummy_1_c;
assign {dummy_1_c,csr_mbadaddr_c} = {{`E203_XLEN+1-`E203_ADDR_SIZE{1'b0}},badaddr_r_c};

wire sel_misa = (csr_idx == 12'h301);
wire rd_misa = sel_misa & csr_rd_en;

wire [`E203_XLEN-1:0] csr_misa = {
    2'b1
   ,4'b0
   ,1'b0
   ,1'b0
   ,1'b0
   ,1'b0
   ,1'b0
   ,1'b0
   ,1'b0
   ,1'b0
   ,1'b0
   ,1'b0
   ,1'b0
   ,1'b0
   ,1'b0
   ,1'b1
   ,1'b0
   ,1'b0
   ,1'b0
   `ifdef E203_RFREG_NUM_IS_32
   ,1'b1
   `else
   ,1'b0
   `endif
   ,1'b0
   ,1'b0
  `ifndef E203_HAS_FPU
   ,1'b0
  `endif
   `ifdef E203_RFREG_NUM_IS_32
   ,1'b0
   `else
   ,1'b1
   `endif
  `ifndef E203_HAS_FPU
   ,1'b0
  `endif
   ,1'b1
   ,1'b0
  `ifdef E203_SUPPORT_AMO
   ,1'b1
  `endif
  `ifndef E203_SUPPORT_AMO
   ,1'b0
  `endif
                           };

wire [`E203_XLEN-1:0] csr_mvendorid = `E203_XLEN'h536;
wire [`E203_XLEN-1:0] csr_marchid   = `E203_XLEN'hE203;
wire [`E203_XLEN-1:0] csr_mimpid    = `E203_XLEN'h1;
wire [`E203_XLEN-1:0] csr_mhartid   = {{`E203_XLEN-`E203_HART_ID_W{1'b0}},core_mhartid};
wire rd_mvendorid = csr_rd_en & (csr_idx == 12'hF11);
wire rd_marchid   = csr_rd_en & (csr_idx == 12'hF12);
wire rd_mimpid    = csr_rd_en & (csr_idx == 12'hF13);
wire rd_mhartid   = csr_rd_en & (csr_idx == 12'hF14);

wire sel_dcsr     = (csr_idx == 12'h7b0);
wire sel_dpc      = (csr_idx == 12'h7b1);
wire sel_dscratch = (csr_idx == 12'h7b2);

wire rd_dcsr     = dbg_mode & csr_rd_en & sel_dcsr    ;
wire rd_dpc      = dbg_mode & csr_rd_en & sel_dpc     ;
wire rd_dscratch = dbg_mode & csr_rd_en & sel_dscratch;

assign wr_dcsr_ena     = dbg_mode & csr_wr_en & sel_dcsr    ;
assign wr_dpc_ena      = dbg_mode & csr_wr_en & sel_dpc     ;
assign wr_dscratch_ena = dbg_mode & csr_wr_en & sel_dscratch;

assign wr_csr_nxt     = wbck_csr_dat;

wire [`E203_XLEN-1:0] csr_dcsr     = dcsr_r    ;
`ifdef E203_PC_SIZE_IS_16
wire [`E203_XLEN-1:0] csr_dpc      = {{`E203_XLEN-`E203_PC_SIZE{1'b0}},dpc_r};
`endif
`ifdef E203_PC_SIZE_IS_24
wire [`E203_XLEN-1:0] csr_dpc      = {{`E203_XLEN-`E203_PC_SIZE{1'b0}},dpc_r};
`endif
`ifdef E203_PC_SIZE_IS_32
wire [`E203_XLEN-1:0] csr_dpc      = dpc_r     ;
`endif
wire [`E203_XLEN-1:0] csr_dscratch = dscratch_r;

assign csr_dpc_r = dpc_r;

assign u_mode = 1'b0;
assign s_mode = 1'b0;
assign h_mode = 1'b0;
assign m_mode = 1'b1;

assign read_csr_dat = `E203_XLEN'b0

               | ({`E203_XLEN{rd_mstatus  }} & csr_mstatus  )
               | ({`E203_XLEN{rd_mie      }} & csr_mie      )
               | ({`E203_XLEN{rd_mtvec    }} & csr_mtvec    )
               | ({`E203_XLEN{rd_mepc     }} & csr_mepc     )
               | ({`E203_XLEN{rd_mscratch }} & csr_mscratch )
               | ({`E203_XLEN{rd_mcause   }} & csr_mcause   )
               | ({`E203_XLEN{rd_mbadaddr }} & csr_mbadaddr )
               | ({`E203_XLEN{rd_mip      }} & csr_mip      )
               | ({`E203_XLEN{rd_misa     }} & csr_misa      )
               | ({`E203_XLEN{rd_mvendorid}} & csr_mvendorid)
               | ({`E203_XLEN{rd_marchid  }} & csr_marchid  )
               | ({`E203_XLEN{rd_mimpid   }} & csr_mimpid   )
               | ({`E203_XLEN{rd_mhartid  }} & csr_mhartid  )
               | ({`E203_XLEN{rd_mcycle   }} & csr_mcycle   )
               | ({`E203_XLEN{rd_mcycleh  }} & csr_mcycleh  )
               | ({`E203_XLEN{rd_minstret }} & csr_minstret )
               | ({`E203_XLEN{rd_minstreth}} & csr_minstreth)
               | ({`E203_XLEN{rd_counterstop}} & csr_counterstop)
               | ({`E203_XLEN{rd_mcgstop}} & csr_mcgstop)
               | ({`E203_XLEN{rd_itcmnohold}} & csr_itcmnohold)
               | ({`E203_XLEN{rd_mdvnob2b}} & csr_mdvnob2b)
               | ({`E203_XLEN{rd_dcsr     }} & csr_dcsr    )
               | ({`E203_XLEN{rd_dpc      }} & csr_dpc     )
               | ({`E203_XLEN{rd_dscratch }} & csr_dscratch)
               ;
  typedef enum logic [1:0] {
      IDLE,
      WRITE,
      DONE
  } state_t;
  state_t state, next_state;
  logic [11:0] sel_addr;

  logic [`E203_XLEN-1:0] sel_data_a;
  logic [`E203_XLEN-1:0] sel_data_b;
  logic [`E203_XLEN-1:0] sel_data_c;
  logic [`E203_XLEN-1:0] sel_data_voted;
  logic [$clog2(32)-1:0] wr_cnt;

  always_comb begin
    case(wr_cnt)
      0: begin
        sel_addr = 12'h300;
      end
      1: begin
        sel_addr = 12'h304;
      end
      2: begin
        sel_addr = 12'h305;
      end
      3: begin
        sel_addr = 12'h340;
      end
      4: begin
        sel_addr = 12'h341;
      end
      5: begin
        sel_addr = 12'h342;
      end
      6: begin
        sel_addr = 12'h343;
      end
      7: begin
        sel_addr = 12'h344;
      end
      8: begin
        sel_addr = 12'h301;
      end
      9: begin
        sel_addr = 12'hF11;
      end
      10: begin
        sel_addr = 12'hF12;
      end
      11: begin
        sel_addr = 12'hF13;
      end
      12: begin
        sel_addr = 12'hF14;
      end
      13: begin
        sel_addr = 12'hB00;
      end
      14: begin
        sel_addr = 12'hB80;
      end
      15: begin
        sel_addr = 12'hB02;
      end
      16: begin
        sel_addr = 12'hB82;
      end
      17: begin
        sel_addr = 12'hBFF;
      end
      18: begin
        sel_addr = 12'hBFE;
      end
      19: begin
        sel_addr = 12'hBFD;
      end
      20: begin
        sel_addr = 12'hBF0;
      end
      default: begin
        sel_addr = 12'h0;
      end

    endcase
  end

  always_comb begin
    case(wr_cnt)
      0:  sel_data_a = csr_mstatus;
      1:  sel_data_a = csr_mie;
      2:  sel_data_a = csr_mtvec;
      3:  sel_data_a = csr_mscratch;
      4:  sel_data_a = csr_mepc;
      5:  sel_data_a = csr_mcause;
      6:  sel_data_a = csr_mbadaddr;
      7:  sel_data_a = csr_mip;
      8:  sel_data_a = csr_misa;
      9:  sel_data_a = csr_mvendorid;
      10: sel_data_a = csr_marchid;
      11: sel_data_a = csr_mimpid;
      12: sel_data_a = csr_mhartid;
      13: sel_data_a = csr_mcycle;
      14: sel_data_a = csr_mcycleh;
      15: sel_data_a = csr_minstret;
      16: sel_data_a = csr_minstreth;
      17: sel_data_a = csr_counterstop;
      18: sel_data_a = csr_mcgstop;
      19: sel_data_a = csr_itcmnohold;
      20: sel_data_a = csr_mdvnob2b;
      default: sel_data_a = 32'h0;
    endcase
  end

  always_comb begin
    case(wr_cnt)
      0:  sel_data_b = csr_mstatus_b;
      1:  sel_data_b = csr_mie_b;
      2:  sel_data_b = csr_mtvec_b;
      3:  sel_data_b = csr_mscratch_b;
      4:  sel_data_b = csr_mepc_b;
      5:  sel_data_b = csr_mcause_b;
      6:  sel_data_b = csr_mbadaddr_b;
      7:  sel_data_b = csr_mip_b;
      8:  sel_data_b = csr_misa;
      9:  sel_data_b = csr_mvendorid;
      10: sel_data_b = csr_marchid;
      11: sel_data_b = csr_mimpid;
      12: sel_data_b = csr_mhartid;
      13: sel_data_b = csr_mcycle_b;
      14: sel_data_b = csr_mcycleh_b;
      15: sel_data_b = csr_minstret_b;
      16: sel_data_b = csr_minstreth_b;
      17: sel_data_b = csr_counterstop_b;
      18: sel_data_b = csr_mcgstop_b;
      19: sel_data_b = csr_itcmnohold_b;
      20: sel_data_b = csr_mdvnob2b_b;
      default: sel_data_b = 32'h0;
    endcase
  end

  always_comb begin
    case(wr_cnt)
      0:  sel_data_c = csr_mstatus_c;
      1:  sel_data_c = csr_mie_c;
      2:  sel_data_c = csr_mtvec_c;
      3:  sel_data_c = csr_mscratch_c;
      4:  sel_data_c = csr_mepc_c;
      5:  sel_data_c = csr_mcause_c;
      6:  sel_data_c = csr_mbadaddr_c;
      7:  sel_data_c = csr_mip_c;
      8:  sel_data_c = csr_misa;
      9:  sel_data_c = csr_mvendorid;
      10: sel_data_c = csr_marchid;
      11: sel_data_c = csr_mimpid;
      12: sel_data_c = csr_mhartid;
      13: sel_data_c = csr_mcycle_c;
      14: sel_data_c = csr_mcycleh_c;
      15: sel_data_c = csr_minstret_c;
      16: sel_data_c = csr_minstreth_c;
      17: sel_data_c = csr_counterstop_c;
      18: sel_data_c = csr_mcgstop_c;
      19: sel_data_c = csr_itcmnohold_c;
      20: sel_data_c = csr_mdvnob2b_c;
      default: sel_data_c = 32'h0;
    endcase
  end

  bitwise_TMR_voter #(
    .DataWidth (`E203_XLEN),
    .VoterType (2)
  ) u_csr_shadow_sel_data_voter (
    .a_i         (sel_data_a),
    .b_i         (sel_data_b),
    .c_i         (sel_data_c),
    .majority_o  (sel_data_voted),
    .error_o     (csr_vote_error),
    .error_cba_o (csr_vote_error_cba)
  );

    localparam logic [4:0] WR_LAST = 5'd20;
    logic start_q;
    logic start_rise;
    assign start_rise = start & ~start_q;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            start_q <= 1'b0;
        else
            start_q <= start;
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            state <= IDLE;
        else
            state <= next_state;
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_cnt <= '0;
        end
        else begin
            case (state)
                IDLE:    wr_cnt <= '0;
                WRITE:   if (wr_cnt != WR_LAST) wr_cnt <= wr_cnt + 1'b1;
                default: wr_cnt <= wr_cnt;
            endcase
        end
    end

    always_comb begin
        next_state = state;

        case (state)
            IDLE: begin
                if (start_rise)
                    next_state = WRITE;
            end

            WRITE: begin
                if (!start)
                    next_state = IDLE;
                else if (wr_cnt == WR_LAST)
                    next_state = DONE;
            end

            DONE: begin
                next_state = IDLE;
            end

            default: begin
                next_state = IDLE;
            end
        endcase
    end

    always_comb begin
        rf_we    = 1'b0;
        rf_waddr = '0;
        rf_wdata = '0;
        busy     = 1'b0;
        done     = 1'b0;

        case (state)
            IDLE: begin
                busy = 1'b0;
            end

            WRITE: begin
                busy     = 1'b1;
                rf_we    = 1'b1;

                rf_waddr = sel_addr;
                rf_wdata = sel_data_voted;
            end

            DONE: begin
                done = 1'b1;
            end

            default: begin
                rf_we    = 1'b0;
                rf_waddr = '0;
                rf_wdata = '0;
                busy     = 1'b0;
                done     = 1'b0;
            end
        endcase
    end
endmodule
