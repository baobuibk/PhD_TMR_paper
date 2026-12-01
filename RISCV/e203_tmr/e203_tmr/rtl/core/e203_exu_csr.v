/*
 Copyright 2018-2020 Nuclei System Technology, Inc.

 Licensed under the Apache License, Version 2.0 (the "License");
 you may not use this file except in compliance with the License.
 You may obtain a copy of the License at

     http://www.apache.org/licenses/LICENSE-2.0

  Unless required by applicable law or agreed to in writing, software
 distributed under the License is distributed on an "AS IS" BASIS,
 WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 See the License for the specific language governing permissions and
 limitations under the License.
 */

`include "e203_defines.v"

module e203_exu_csr(
`ifdef TMRO_BOARD_FI
 input wire fi_fire,input wire [11:0] fi_address,input wire [31:0] fi_mask,
 output reg fi_ack,fi_error,output reg [31:0] fi_pre,output wire [31:0] fi_post,
`endif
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
  input  rst_n

  );

`ifdef TMRO_BOARD_FI
`include "tmro_fi_csr_masks.vh"
wire fi_accept=fi_fire && rst_n && fi_mask!=0 && (fi_mask & ~tmro_fi_csr_mask(fi_address))==0;
reg [11:0] fi_address_q;
reg [31:0] fi_normal_value,fi_stored_value;
assign fi_post=fi_stored_value;
always @(posedge clk or negedge rst_n) begin
 if(!rst_n)begin fi_ack<=0;fi_error<=0;fi_pre<=0;fi_address_q<=0;end
 else begin
  fi_ack<=fi_fire;
  if(fi_fire)begin fi_error<=!fi_accept;fi_pre<=fi_normal_value;fi_address_q<=fi_address;end
 end
end
`endif
wire [1:0] priv_mode = u_mode ? 2'b00 :
                       s_mode ? 2'b01 :
                       h_mode ? 2'b10 :
                       m_mode ? 2'b11 :
                                2'b11;

// HMR/TMR: reject unsupported and forbidden architectural CSR accesses.
// Decode independently of csr_ena (the commit handshake); illegal accesses
// must reach the exception path even when writeback cannot complete.
wire csr_implemented;
wire csr_debug_only;
wire csr_readonly = (csr_idx[11:10] == 2'b11);
assign csr_access_ilgl = (csr_rd_en | csr_wr_en) &
                        ((~csr_implemented) |
                         (csr_wr_en & csr_readonly) |
                         (csr_debug_only & (~dbg_mode)) |
                         ((csr_idx[9:8] > priv_mode) & (~dbg_mode)));

wire wbck_csr_wen = csr_wr_en & csr_ena & (~csr_access_ilgl);
wire read_csr_ena = csr_rd_en & csr_ena & (~csr_access_ilgl);

wire sel_ustatus = (csr_idx == 12'h000);
wire sel_mstatus = (csr_idx == 12'h300);

wire rd_ustatus = sel_ustatus & csr_rd_en;
wire rd_mstatus = sel_mstatus & csr_rd_en;
wire wr_ustatus = sel_ustatus & csr_wr_en;
wire wr_mstatus = sel_mstatus & csr_wr_en;

wire status_mpie_r;

wire status_mpie_ena  =

        (wr_mstatus & wbck_csr_wen) |

        cmt_mret_ena |

        cmt_status_ena;

wire status_mpie_nxt    =

    cmt_status_ena ? status_mie_r :

    cmt_mret_ena  ? 1'b1 :

    (wr_mstatus & wbck_csr_wen) ? wbck_csr_dat[7] :
                  status_mpie_r;

// HMR/TMR F-7: mutation follows the normal CSR/trap/restore update.
`ifdef TMRO_BOARD_FI
wire [1-1:0] fi_normal_status_mpie=status_mpie_ena ? status_mpie_nxt : status_mpie_r;
wire fi_hit_status_mpie=fi_accept && fi_address==12'h300;
sirv_gnrl_dfflr #(1) status_mpie_dfflr (status_mpie_ena|fi_hit_status_mpie, fi_normal_status_mpie ^ (fi_hit_status_mpie ? fi_mask[7] : 1'b0), status_mpie_r, clk, rst_n);
`else
sirv_gnrl_dfflr #(1) status_mpie_dfflr (status_mpie_ena, status_mpie_nxt, status_mpie_r, clk, rst_n);
`endif

wire status_mie_ena  = status_mpie_ena;
wire status_mie_nxt    =

     cmt_status_ena ? 1'b0 :

    cmt_mret_ena ? status_mpie_r :

    (wr_mstatus & wbck_csr_wen) ? wbck_csr_dat[3] :
                  status_mie_r;

// HMR/TMR F-7: mutation follows the normal CSR/trap/restore update.
`ifdef TMRO_BOARD_FI
wire [1-1:0] fi_normal_status_mie=status_mie_ena ? status_mie_nxt : status_mie_r;
wire fi_hit_status_mie=fi_accept && fi_address==12'h300;
sirv_gnrl_dfflr #(1) status_mie_dfflr (status_mie_ena|fi_hit_status_mie, fi_normal_status_mie ^ (fi_hit_status_mie ? fi_mask[3] : 1'b0), status_mie_r, clk, rst_n);
`else
sirv_gnrl_dfflr #(1) status_mie_dfflr (status_mie_ena, status_mie_nxt, status_mie_r, clk, rst_n);
`endif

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
assign status_r[7]     = status_mpie_r;
assign status_r[6]     = 1'b0;
assign status_r[5]     = 1'b0;
assign status_r[4]     = 1'b0;
assign status_r[3]     = status_mie_r;
assign status_r[2]     = 1'b0;
assign status_r[1]     = 1'b0;
assign status_r[0]     = 1'b0;

wire [`E203_XLEN-1:0] csr_mstatus = status_r;

wire sel_mie = (csr_idx == 12'h304);
wire rd_mie = sel_mie & csr_rd_en;
wire wr_mie = sel_mie & csr_wr_en;
wire mie_ena = wr_mie & wbck_csr_wen;
wire [`E203_XLEN-1:0] mie_r;
wire [`E203_XLEN-1:0] mie_nxt;
assign mie_nxt[31:12] = 20'b0;
assign mie_nxt[11] = wbck_csr_dat[11];
assign mie_nxt[10:8] = 3'b0;
assign mie_nxt[ 7] = wbck_csr_dat[ 7];
assign mie_nxt[6:4] = 3'b0;
assign mie_nxt[ 3] = wbck_csr_dat[ 3];
assign mie_nxt[2:0] = 3'b0;
// HMR/TMR F-7: mutation follows the normal CSR/trap/restore update.
`ifdef TMRO_BOARD_FI
wire [`E203_XLEN-1:0] fi_normal_mie=mie_ena ? mie_nxt : mie_r;
wire fi_hit_mie=fi_accept && fi_address==12'h304;
sirv_gnrl_dfflr #(`E203_XLEN) mie_dfflr (mie_ena|fi_hit_mie, fi_normal_mie ^ (fi_hit_mie ? fi_mask : `E203_XLEN'b0), mie_r, clk, rst_n);
`else
sirv_gnrl_dfflr #(`E203_XLEN) mie_dfflr (mie_ena, mie_nxt, mie_r, clk, rst_n);
`endif
wire [`E203_XLEN-1:0] csr_mie = mie_r;

assign meie_r = csr_mie[11];
assign mtie_r = csr_mie[ 7];
assign msie_r = csr_mie[ 3];

wire sel_mip = (csr_idx == 12'h344);
wire rd_mip = sel_mip & csr_rd_en;

wire meip_r;
wire msip_r;
wire mtip_r;
`ifdef TMRO_BOARD_FI
sirv_gnrl_dffr #(1) meip_dffr (ext_irq_r ^ (fi_accept && fi_address==12'h344 && fi_mask[11]), meip_r, clk, rst_n);
`else
sirv_gnrl_dffr #(1) meip_dffr (ext_irq_r, meip_r, clk, rst_n);
`endif
`ifdef TMRO_BOARD_FI
sirv_gnrl_dffr #(1) msip_dffr (sft_irq_r ^ (fi_accept && fi_address==12'h344 && fi_mask[3]), msip_r, clk, rst_n);
`else
sirv_gnrl_dffr #(1) msip_dffr (sft_irq_r, msip_r, clk, rst_n);
`endif
`ifdef TMRO_BOARD_FI
sirv_gnrl_dffr #(1) mtip_dffr (tmr_irq_r ^ (fi_accept && fi_address==12'h344 && fi_mask[7]), mtip_r, clk, rst_n);
`else
sirv_gnrl_dffr #(1) mtip_dffr (tmr_irq_r, mtip_r, clk, rst_n);
`endif

wire [`E203_XLEN-1:0] ip_r;
assign ip_r[31:12] = 20'b0;
assign ip_r[11] = meip_r;
assign ip_r[10:8] = 3'b0;
assign ip_r[ 7] = mtip_r;
assign ip_r[6:4] = 3'b0;
assign ip_r[ 3] = msip_r;
assign ip_r[2:0] = 3'b0;
wire [`E203_XLEN-1:0] csr_mip = ip_r;

wire sel_mtvec = (csr_idx == 12'h305);
wire rd_mtvec = csr_rd_en & sel_mtvec;
`ifdef E203_SUPPORT_MTVEC
wire wr_mtvec = sel_mtvec & csr_wr_en;
wire mtvec_ena = (wr_mtvec & wbck_csr_wen);
wire [`E203_XLEN-1:0] mtvec_r;
wire [`E203_XLEN-1:0] mtvec_nxt = wbck_csr_dat;
// HMR/TMR F-7: mutation follows the normal CSR/trap/restore update.
`ifdef TMRO_BOARD_FI
wire [`E203_XLEN-1:0] fi_normal_mtvec=mtvec_ena ? mtvec_nxt : mtvec_r;
wire fi_hit_mtvec=fi_accept && fi_address==12'h305;
sirv_gnrl_dfflr #(`E203_XLEN) mtvec_dfflr (mtvec_ena|fi_hit_mtvec, fi_normal_mtvec ^ (fi_hit_mtvec ? fi_mask : `E203_XLEN'b0), mtvec_r, clk, rst_n);
`else
sirv_gnrl_dfflr #(`E203_XLEN) mtvec_dfflr (mtvec_ena, mtvec_nxt, mtvec_r, clk, rst_n);
`endif
wire [`E203_XLEN-1:0] csr_mtvec = mtvec_r;
`else

wire [`E203_XLEN-1:0] csr_mtvec = `E203_MTVEC_TRAP_BASE;
`endif
assign csr_mtvec_r = csr_mtvec;

wire sel_mscratch = (csr_idx == 12'h340);
wire rd_mscratch = sel_mscratch & csr_rd_en;
`ifdef E203_SUPPORT_MSCRATCH
wire wr_mscratch = sel_mscratch & csr_wr_en;
wire mscratch_ena = (wr_mscratch & wbck_csr_wen);
wire [`E203_XLEN-1:0] mscratch_r;
wire [`E203_XLEN-1:0] mscratch_nxt = wbck_csr_dat;
// HMR/TMR F-7: mutation follows the normal CSR/trap/restore update.
`ifdef TMRO_BOARD_FI
wire [`E203_XLEN-1:0] fi_normal_mscratch=mscratch_ena ? mscratch_nxt : mscratch_r;
wire fi_hit_mscratch=fi_accept && fi_address==12'h340;
sirv_gnrl_dfflr #(`E203_XLEN) mscratch_dfflr (mscratch_ena|fi_hit_mscratch, fi_normal_mscratch ^ (fi_hit_mscratch ? fi_mask : `E203_XLEN'b0), mscratch_r, clk, rst_n);
`else
sirv_gnrl_dfflr #(`E203_XLEN) mscratch_dfflr (mscratch_ena, mscratch_nxt, mscratch_r, clk, rst_n);
`endif
wire [`E203_XLEN-1:0] csr_mscratch = mscratch_r;
`else
wire [`E203_XLEN-1:0] csr_mscratch = `E203_XLEN'b0;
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

wire [`E203_XLEN-1:0] mcycle_r   ;
wire [`E203_XLEN-1:0] mcycleh_r  ;
wire [`E203_XLEN-1:0] minstret_r ;
wire [`E203_XLEN-1:0] minstreth_r;

wire cy_stop;
wire ir_stop;

wire stop_cycle_in_dbg = dbg_stopcycle & dbg_mode;
wire mcycle_ena    = mcycle_wr_ena    |
                     ((~cy_stop) & (~stop_cycle_in_dbg) & (1'b1));
wire mcycleh_ena   = mcycleh_wr_ena   |
                     ((~cy_stop) & (~stop_cycle_in_dbg) & ((mcycle_r == (~(`E203_XLEN'b0)))));
wire minstret_ena  = minstret_wr_ena  |
                     ((~ir_stop) & (~stop_cycle_in_dbg) & (cmt_instret_ena));
wire minstreth_ena = minstreth_wr_ena |
                     ((~ir_stop) & (~stop_cycle_in_dbg) & ((cmt_instret_ena & (minstret_r == (~(`E203_XLEN'b0))))));

wire [`E203_XLEN-1:0] mcycle_nxt    = mcycle_wr_ena    ? wbck_csr_dat : (mcycle_r    + 1'b1);
wire [`E203_XLEN-1:0] mcycleh_nxt   = mcycleh_wr_ena   ? wbck_csr_dat : (mcycleh_r   + 1'b1);
wire [`E203_XLEN-1:0] minstret_nxt  = minstret_wr_ena  ? wbck_csr_dat : (minstret_r  + 1'b1);
wire [`E203_XLEN-1:0] minstreth_nxt = minstreth_wr_ena ? wbck_csr_dat : (minstreth_r + 1'b1);

// HMR/TMR F-7: mutation follows the normal CSR/trap/restore update.
`ifdef TMRO_BOARD_FI
wire [`E203_XLEN-1:0] fi_normal_mcycle=mcycle_ena ? mcycle_nxt : mcycle_r;
wire fi_hit_mcycle=fi_accept && fi_address==12'hb00;
sirv_gnrl_dfflr #(`E203_XLEN) mcycle_dfflr (mcycle_ena|fi_hit_mcycle, fi_normal_mcycle ^ (fi_hit_mcycle ? fi_mask : `E203_XLEN'b0), mcycle_r, clk_aon, rst_n);
`else
sirv_gnrl_dfflr #(`E203_XLEN) mcycle_dfflr (mcycle_ena, mcycle_nxt, mcycle_r   , clk_aon, rst_n);
`endif
// HMR/TMR F-7: mutation follows the normal CSR/trap/restore update.
`ifdef TMRO_BOARD_FI
wire [`E203_XLEN-1:0] fi_normal_mcycleh=mcycleh_ena ? mcycleh_nxt : mcycleh_r;
wire fi_hit_mcycleh=fi_accept && fi_address==12'hb80;
sirv_gnrl_dfflr #(`E203_XLEN) mcycleh_dfflr (mcycleh_ena|fi_hit_mcycleh, fi_normal_mcycleh ^ (fi_hit_mcycleh ? fi_mask : `E203_XLEN'b0), mcycleh_r, clk_aon, rst_n);
`else
sirv_gnrl_dfflr #(`E203_XLEN) mcycleh_dfflr (mcycleh_ena, mcycleh_nxt, mcycleh_r  , clk_aon, rst_n);
`endif
// HMR/TMR F-7: mutation follows the normal CSR/trap/restore update.
`ifdef TMRO_BOARD_FI
wire [`E203_XLEN-1:0] fi_normal_minstret=minstret_ena ? minstret_nxt : minstret_r;
wire fi_hit_minstret=fi_accept && fi_address==12'hb02;
sirv_gnrl_dfflr #(`E203_XLEN) minstret_dfflr (minstret_ena|fi_hit_minstret, fi_normal_minstret ^ (fi_hit_minstret ? fi_mask : `E203_XLEN'b0), minstret_r, clk, rst_n);
`else
sirv_gnrl_dfflr #(`E203_XLEN) minstret_dfflr (minstret_ena, minstret_nxt, minstret_r , clk, rst_n);
`endif
// HMR/TMR F-7: mutation follows the normal CSR/trap/restore update.
`ifdef TMRO_BOARD_FI
wire [`E203_XLEN-1:0] fi_normal_minstreth=minstreth_ena ? minstreth_nxt : minstreth_r;
wire fi_hit_minstreth=fi_accept && fi_address==12'hb82;
sirv_gnrl_dfflr #(`E203_XLEN) minstreth_dfflr (minstreth_ena|fi_hit_minstreth, fi_normal_minstreth ^ (fi_hit_minstreth ? fi_mask : `E203_XLEN'b0), minstreth_r, clk, rst_n);
`else
sirv_gnrl_dfflr #(`E203_XLEN) minstreth_dfflr (minstreth_ena, minstreth_nxt, minstreth_r, clk, rst_n);
`endif

wire [`E203_XLEN-1:0] counterstop_r;
wire counterstop_ena = counterstop_wr_ena;
wire [`E203_XLEN-1:0] counterstop_nxt = {29'b0,wbck_csr_dat[2:0]};
// HMR/TMR F-7: mutation follows the normal CSR/trap/restore update.
`ifdef TMRO_BOARD_FI
wire [`E203_XLEN-1:0] fi_normal_counterstop=counterstop_ena ? counterstop_nxt : counterstop_r;
wire fi_hit_counterstop=fi_accept && fi_address==12'hbff;
sirv_gnrl_dfflr #(`E203_XLEN) counterstop_dfflr (counterstop_ena|fi_hit_counterstop, fi_normal_counterstop ^ (fi_hit_counterstop ? fi_mask : `E203_XLEN'b0), counterstop_r, clk, rst_n);
`else
sirv_gnrl_dfflr #(`E203_XLEN) counterstop_dfflr (counterstop_ena, counterstop_nxt, counterstop_r, clk, rst_n);
`endif

wire [`E203_XLEN-1:0] csr_mcycle    = mcycle_r;
wire [`E203_XLEN-1:0] csr_mcycleh   = mcycleh_r;
wire [`E203_XLEN-1:0] csr_minstret  = minstret_r;
wire [`E203_XLEN-1:0] csr_minstreth = minstreth_r;
wire [`E203_XLEN-1:0] csr_counterstop = counterstop_r;
`else
wire [`E203_XLEN-1:0] csr_mcycle    = `E203_XLEN'b0;
wire [`E203_XLEN-1:0] csr_mcycleh   = `E203_XLEN'b0;
wire [`E203_XLEN-1:0] csr_minstret  = `E203_XLEN'b0;
wire [`E203_XLEN-1:0] csr_minstreth = `E203_XLEN'b0;
wire [`E203_XLEN-1:0] csr_counterstop = `E203_XLEN'b0;
`endif

wire [`E203_XLEN-1:0] itcmnohold_r;
wire itcmnohold_ena = itcmnohold_wr_ena;
wire [`E203_XLEN-1:0] itcmnohold_nxt = {31'b0,wbck_csr_dat[0]};
// HMR/TMR F-7: mutation follows the normal CSR/trap/restore update.
`ifdef TMRO_BOARD_FI
wire [`E203_XLEN-1:0] fi_normal_itcmnohold=itcmnohold_ena ? itcmnohold_nxt : itcmnohold_r;
wire fi_hit_itcmnohold=fi_accept && fi_address==12'hbfd;
sirv_gnrl_dfflr #(`E203_XLEN) itcmnohold_dfflr (itcmnohold_ena|fi_hit_itcmnohold, fi_normal_itcmnohold ^ (fi_hit_itcmnohold ? fi_mask : `E203_XLEN'b0), itcmnohold_r, clk, rst_n);
`else
sirv_gnrl_dfflr #(`E203_XLEN) itcmnohold_dfflr (itcmnohold_ena, itcmnohold_nxt, itcmnohold_r, clk, rst_n);
`endif

wire [`E203_XLEN-1:0] csr_itcmnohold  = itcmnohold_r;

wire [`E203_XLEN-1:0] mdvnob2b_r;
wire mdvnob2b_ena = mdvnob2b_wr_ena;
wire [`E203_XLEN-1:0] mdvnob2b_nxt = {31'b0,wbck_csr_dat[0]};
// HMR/TMR F-7: mutation follows the normal CSR/trap/restore update.
`ifdef TMRO_BOARD_FI
wire [`E203_XLEN-1:0] fi_normal_mdvnob2b=mdvnob2b_ena ? mdvnob2b_nxt : mdvnob2b_r;
wire fi_hit_mdvnob2b=fi_accept && fi_address==12'hbf0;
sirv_gnrl_dfflr #(`E203_XLEN) mdvnob2b_dfflr (mdvnob2b_ena|fi_hit_mdvnob2b, fi_normal_mdvnob2b ^ (fi_hit_mdvnob2b ? fi_mask : `E203_XLEN'b0), mdvnob2b_r, clk, rst_n);
`else
sirv_gnrl_dfflr #(`E203_XLEN) mdvnob2b_dfflr (mdvnob2b_ena, mdvnob2b_nxt, mdvnob2b_r, clk, rst_n);
`endif

wire [`E203_XLEN-1:0] csr_mdvnob2b  = mdvnob2b_r;

assign cy_stop = counterstop_r[0];
assign tm_stop = counterstop_r[1];
assign ir_stop = counterstop_r[2];

assign itcm_nohold = itcmnohold_r[0];
assign mdv_nob2b = mdvnob2b_r[0];

wire [`E203_XLEN-1:0] mcgstop_r;
wire mcgstop_ena = mcgstop_wr_ena;
wire [`E203_XLEN-1:0] mcgstop_nxt = {30'b0,wbck_csr_dat[1:0]};
// HMR/TMR F-7: mutation follows the normal CSR/trap/restore update.
`ifdef TMRO_BOARD_FI
wire [`E203_XLEN-1:0] fi_normal_mcgstop=mcgstop_ena ? mcgstop_nxt : mcgstop_r;
wire fi_hit_mcgstop=fi_accept && fi_address==12'hbfe;
sirv_gnrl_dfflr #(`E203_XLEN) mcgstop_dfflr (mcgstop_ena|fi_hit_mcgstop, fi_normal_mcgstop ^ (fi_hit_mcgstop ? fi_mask : `E203_XLEN'b0), mcgstop_r, clk, rst_n);
`else
sirv_gnrl_dfflr #(`E203_XLEN) mcgstop_dfflr (mcgstop_ena, mcgstop_nxt, mcgstop_r, clk, rst_n);
`endif
wire [`E203_XLEN-1:0] csr_mcgstop = mcgstop_r;
assign core_cgstop = mcgstop_r[0];
assign tcm_cgstop = mcgstop_r[1];

wire sel_mepc = (csr_idx == 12'h341);
wire rd_mepc = sel_mepc & csr_rd_en;
wire wr_mepc = sel_mepc & csr_wr_en;
wire epc_ena = (wr_mepc & wbck_csr_wen) | cmt_epc_ena;
wire [`E203_PC_SIZE-1:0] epc_r;
wire [`E203_PC_SIZE-1:0] epc_nxt;
assign epc_nxt[`E203_PC_SIZE-1:1] = cmt_epc_ena ? cmt_epc[`E203_PC_SIZE-1:1] : wbck_csr_dat[`E203_PC_SIZE-1:1];
assign epc_nxt[0] = 1'b0;
// HMR/TMR F-7: mutation follows the normal CSR/trap/restore update.
`ifdef TMRO_BOARD_FI
wire [`E203_PC_SIZE-1:0] fi_normal_epc=epc_ena ? epc_nxt : epc_r;
wire fi_hit_epc=fi_accept && fi_address==12'h341;
sirv_gnrl_dfflr #(`E203_PC_SIZE) epc_dfflr (epc_ena|fi_hit_epc, fi_normal_epc ^ (fi_hit_epc ? fi_mask : `E203_PC_SIZE'b0), epc_r, clk, rst_n);
`else
sirv_gnrl_dfflr #(`E203_PC_SIZE) epc_dfflr (epc_ena, epc_nxt, epc_r, clk, rst_n);
`endif
wire [`E203_XLEN-1:0] csr_mepc;
wire dummy_0;
assign {dummy_0,csr_mepc} = {{`E203_XLEN+1-`E203_PC_SIZE{1'b0}},epc_r};
assign csr_epc_r = csr_mepc;

wire sel_mcause = (csr_idx == 12'h342);
wire rd_mcause = sel_mcause & csr_rd_en;
wire wr_mcause = sel_mcause & csr_wr_en;
wire cause_ena = (wr_mcause & wbck_csr_wen) | cmt_cause_ena;
wire [`E203_XLEN-1:0] cause_r;
wire [`E203_XLEN-1:0] cause_nxt;
assign cause_nxt[31]  = cmt_cause_ena ? cmt_cause[31] : wbck_csr_dat[31];
assign cause_nxt[30:4] = 27'b0;
assign cause_nxt[3:0] = cmt_cause_ena ? cmt_cause[3:0] : wbck_csr_dat[3:0];
// HMR/TMR F-7: mutation follows the normal CSR/trap/restore update.
`ifdef TMRO_BOARD_FI
wire [`E203_XLEN-1:0] fi_normal_cause=cause_ena ? cause_nxt : cause_r;
wire fi_hit_cause=fi_accept && fi_address==12'h342;
sirv_gnrl_dfflr #(`E203_XLEN) cause_dfflr (cause_ena|fi_hit_cause, fi_normal_cause ^ (fi_hit_cause ? fi_mask : `E203_XLEN'b0), cause_r, clk, rst_n);
`else
sirv_gnrl_dfflr #(`E203_XLEN) cause_dfflr (cause_ena, cause_nxt, cause_r, clk, rst_n);
`endif
wire [`E203_XLEN-1:0] csr_mcause = cause_r;

wire sel_mbadaddr = (csr_idx == 12'h343);
wire rd_mbadaddr = sel_mbadaddr & csr_rd_en;
wire wr_mbadaddr = sel_mbadaddr & csr_wr_en;
wire cmt_trap_badaddr_ena = cmt_badaddr_ena;
wire badaddr_ena = (wr_mbadaddr & wbck_csr_wen) | cmt_trap_badaddr_ena;
wire [`E203_ADDR_SIZE-1:0] badaddr_r;
wire [`E203_ADDR_SIZE-1:0] badaddr_nxt;
assign badaddr_nxt = cmt_trap_badaddr_ena ? cmt_badaddr : wbck_csr_dat[`E203_ADDR_SIZE-1:0];
// HMR/TMR F-7: mutation follows the normal CSR/trap/restore update.
`ifdef TMRO_BOARD_FI
wire [`E203_ADDR_SIZE-1:0] fi_normal_badaddr=badaddr_ena ? badaddr_nxt : badaddr_r;
wire fi_hit_badaddr=fi_accept && fi_address==12'h343;
sirv_gnrl_dfflr #(`E203_ADDR_SIZE) badaddr_dfflr (badaddr_ena|fi_hit_badaddr, fi_normal_badaddr ^ (fi_hit_badaddr ? fi_mask : `E203_ADDR_SIZE'b0), badaddr_r, clk, rst_n);
`else
sirv_gnrl_dfflr #(`E203_ADDR_SIZE) badaddr_dfflr (badaddr_ena, badaddr_nxt, badaddr_r, clk, rst_n);
`endif
wire [`E203_XLEN-1:0] csr_mbadaddr;
wire dummy_1;
assign {dummy_1,csr_mbadaddr} = {{`E203_XLEN+1-`E203_ADDR_SIZE{1'b0}},badaddr_r};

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

// HMR/TMR: whitelist the implemented read mux, including Nuclei custom CSRs.
// Constant/WARL registers such as misa remain legal write targets; only the
// read-only address class forbids writes. ustatus has no implemented state.
assign csr_debug_only = sel_dcsr | sel_dpc | sel_dscratch;
assign csr_implemented = sel_mstatus | sel_mie | sel_mip | sel_mtvec |
                         sel_mscratch | sel_mepc | sel_mcause | sel_mbadaddr |
                         sel_misa | sel_mcycle | sel_mcycleh |
                         sel_minstret | sel_minstreth | sel_counterstop |
                         sel_mcgstop | sel_itcmnohold | sel_mdvnob2b |
                         (csr_idx == 12'hF11) | (csr_idx == 12'hF12) |
                         (csr_idx == 12'hF13) | (csr_idx == 12'hF14) |
                         csr_debug_only;

wire rd_dcsr     = dbg_mode & csr_rd_en & sel_dcsr    ;
wire rd_dpc      = dbg_mode & csr_rd_en & sel_dpc     ;
wire rd_dscratch = dbg_mode & csr_rd_en & sel_dscratch;

assign wr_dcsr_ena     = dbg_mode & wbck_csr_wen & sel_dcsr    ;
assign wr_dpc_ena      = dbg_mode & wbck_csr_wen & sel_dpc     ;
assign wr_dscratch_ena = dbg_mode & wbck_csr_wen & sel_dscratch;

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

`ifdef TMRO_BOARD_FI
always @* begin
 fi_normal_value=0;
 case(fi_address)
  12'h300:fi_normal_value=(status_r & ~32'h88) | (fi_normal_status_mie << 3) | (fi_normal_status_mpie << 7);
  12'h304:fi_normal_value=fi_normal_mie;
`ifdef E203_SUPPORT_MTVEC
  12'h305:fi_normal_value=fi_normal_mtvec;
`endif
`ifdef E203_SUPPORT_MSCRATCH
  12'h340:fi_normal_value=fi_normal_mscratch;
`endif
  12'h341:fi_normal_value=fi_normal_epc;
  12'h342:fi_normal_value=fi_normal_cause;
  12'h343:fi_normal_value=fi_normal_badaddr;
  12'h344:fi_normal_value={20'b0,ext_irq_r,3'b0,tmr_irq_r,3'b0,sft_irq_r,3'b0};
`ifdef E203_SUPPORT_MCYCLE_MINSTRET
  12'hb00:fi_normal_value=fi_normal_mcycle;
`endif
`ifdef E203_SUPPORT_MCYCLE_MINSTRET
  12'hb80:fi_normal_value=fi_normal_mcycleh;
`endif
`ifdef E203_SUPPORT_MCYCLE_MINSTRET
  12'hb02:fi_normal_value=fi_normal_minstret;
`endif
`ifdef E203_SUPPORT_MCYCLE_MINSTRET
  12'hb82:fi_normal_value=fi_normal_minstreth;
`endif
`ifdef E203_SUPPORT_MCYCLE_MINSTRET
  12'hbff:fi_normal_value=fi_normal_counterstop;
`endif
  12'hbfe:fi_normal_value=fi_normal_mcgstop;
  12'hbfd:fi_normal_value=fi_normal_itcmnohold;
  12'hbf0:fi_normal_value=fi_normal_mdvnob2b;
  default:fi_normal_value=0;
 endcase
 fi_stored_value=0;
 case(fi_address_q)
  12'h300:fi_stored_value=csr_mstatus;
  12'h304:fi_stored_value=csr_mie;
  12'h305:fi_stored_value=csr_mtvec;
  12'h340:fi_stored_value=csr_mscratch;
  12'h341:fi_stored_value=csr_mepc;
  12'h342:fi_stored_value=csr_mcause;
  12'h343:fi_stored_value=csr_mbadaddr;
  12'h344:fi_stored_value=csr_mip;
  12'hb00:fi_stored_value=csr_mcycle;
  12'hb80:fi_stored_value=csr_mcycleh;
  12'hb02:fi_stored_value=csr_minstret;
  12'hb82:fi_stored_value=csr_minstreth;
  12'hbff:fi_stored_value=csr_counterstop;
  12'hbfe:fi_stored_value=csr_mcgstop;
  12'hbfd:fi_stored_value=csr_itcmnohold;
  12'hbf0:fi_stored_value=csr_mdvnob2b;
  default:fi_stored_value=0;
 endcase
end
`endif
endmodule
