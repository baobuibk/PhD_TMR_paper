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
// TMR CPU: three lockstep E203 cores, triplicated ITCM/DTCM controllers, memory voter and scrubber.

`include "e203_defines.v"
`ifdef FPGA_BOARD
`include "core_typedef.sv"
`endif
import e203_in_out_pkg::*;

module e203_cpu_triple #(
    parameter MASTER = 1
)(
`include "tmro_fi_bus_ports.vh"
`ifdef TMRO_BOARD_FI
 input wire lab_memory_busy,
`endif
  output [`E203_PC_SIZE-1:0] inspect_pc,
  output inspect_dbg_irq      ,
  output inspect_mem_cmd_valid,
  output inspect_mem_cmd_ready,
  output inspect_mem_rsp_valid,
  output inspect_mem_rsp_ready,
  output inspect_core_clk          ,
  output core_csr_clk      ,
  `ifdef E203_HAS_ITCM
  output rst_itcm,
  `endif
  `ifdef E203_HAS_DTCM
  output rst_dtcm,
  `endif

  output  core_wfi,
  output  tm_stop,

  input  [`E203_PC_SIZE-1:0] pc_rtvec,

  output  [`E203_PC_SIZE-1:0] cmt_dpc,
  output  cmt_dpc_ena,

  output  [3-1:0] cmt_dcause,
  output  cmt_dcause_ena,

  output  dbg_irq_r,

  output  wr_dcsr_ena    ,
  output  wr_dpc_ena     ,
  output  wr_dscratch_ena,

  output  [32-1:0] wr_csr_nxt    ,

  input  [32-1:0] dcsr_r    ,
  input  [`E203_PC_SIZE-1:0] dpc_r     ,
  input  [32-1:0] dscratch_r,

  input  dbg_mode,
  input  dbg_halt_r,
  input  dbg_step_r,
  input  dbg_ebreakm_r,
  input  dbg_stopcycle,

  input [`E203_HART_ID_W-1:0] core_mhartid,

  input  dbg_irq_a,
  input  ext_irq_a,
  input  sft_irq_a,
  input  tmr_irq_a,

  `ifdef E203_HAS_ITCM

  `endif

  `ifdef E203_HAS_DTCM

  `endif

  `ifdef E203_HAS_ITCM_EXTITF

  input                          ext2itcm_icb_cmd_valid,
  output                         ext2itcm_icb_cmd_ready,
  input  [`E203_ITCM_ADDR_WIDTH-1:0]   ext2itcm_icb_cmd_addr,
  input                          ext2itcm_icb_cmd_read,
  input  [`E203_XLEN-1:0]        ext2itcm_icb_cmd_wdata,
  input  [`E203_XLEN/8-1:0]      ext2itcm_icb_cmd_wmask,

  output                         ext2itcm_icb_rsp_valid,
  input                          ext2itcm_icb_rsp_ready,
  output                         ext2itcm_icb_rsp_err  ,
  output [`E203_XLEN-1:0]        ext2itcm_icb_rsp_rdata,
  `endif

  `ifdef E203_HAS_DTCM_EXTITF

  input                          ext2dtcm_icb_cmd_valid,
  output                         ext2dtcm_icb_cmd_ready,
  input  [`E203_DTCM_ADDR_WIDTH-1:0]   ext2dtcm_icb_cmd_addr,
  input                          ext2dtcm_icb_cmd_read,
  input  [`E203_XLEN-1:0]        ext2dtcm_icb_cmd_wdata,
  input  [`E203_XLEN/8-1:0]      ext2dtcm_icb_cmd_wmask,

  output                         ext2dtcm_icb_rsp_valid,
  input                          ext2dtcm_icb_rsp_ready,
  output                         ext2dtcm_icb_rsp_err  ,
  output [`E203_XLEN-1:0]        ext2dtcm_icb_rsp_rdata,
  `endif

  input [`E203_ADDR_SIZE-1:0]    ppi_region_indic,

  input                          ppi_icb_enable,

  output                         ppi_icb_cmd_valid,
  input                          ppi_icb_cmd_ready,
  output [`E203_ADDR_SIZE-1:0]   ppi_icb_cmd_addr,
  output                         ppi_icb_cmd_read,
  output [`E203_XLEN-1:0]        ppi_icb_cmd_wdata,
  output [`E203_XLEN/8-1:0]      ppi_icb_cmd_wmask,
  output                         ppi_icb_cmd_lock,
  output                         ppi_icb_cmd_excl,
  output [1:0]                   ppi_icb_cmd_size,

  input                          ppi_icb_rsp_valid,
  output                         ppi_icb_rsp_ready,
  input                          ppi_icb_rsp_err  ,
  input                          ppi_icb_rsp_excl_ok  ,
  input  [`E203_XLEN-1:0]        ppi_icb_rsp_rdata,

  input [`E203_ADDR_SIZE-1:0]    clint_region_indic,
  input                          clint_icb_enable,

  output                         clint_icb_cmd_valid,
  input                          clint_icb_cmd_ready,
  output [`E203_ADDR_SIZE-1:0]   clint_icb_cmd_addr,
  output                         clint_icb_cmd_read,
  output [`E203_XLEN-1:0]        clint_icb_cmd_wdata,
  output [`E203_XLEN/8-1:0]      clint_icb_cmd_wmask,
  output                         clint_icb_cmd_lock,
  output                         clint_icb_cmd_excl,
  output [1:0]                   clint_icb_cmd_size,

  input                          clint_icb_rsp_valid,
  output                         clint_icb_rsp_ready,
  input                          clint_icb_rsp_err  ,
  input                          clint_icb_rsp_excl_ok  ,
  input  [`E203_XLEN-1:0]        clint_icb_rsp_rdata,

  input [`E203_ADDR_SIZE-1:0]    plic_region_indic,
  input                          plic_icb_enable,

  output                         plic_icb_cmd_valid,
  input                          plic_icb_cmd_ready,
  output [`E203_ADDR_SIZE-1:0]   plic_icb_cmd_addr,
  output                         plic_icb_cmd_read,
  output [`E203_XLEN-1:0]        plic_icb_cmd_wdata,
  output [`E203_XLEN/8-1:0]      plic_icb_cmd_wmask,
  output                         plic_icb_cmd_lock,
  output                         plic_icb_cmd_excl,
  output [1:0]                   plic_icb_cmd_size,

  input                          plic_icb_rsp_valid,
  output                         plic_icb_rsp_ready,
  input                          plic_icb_rsp_err  ,
  input                          plic_icb_rsp_excl_ok  ,
  input  [`E203_XLEN-1:0]        plic_icb_rsp_rdata,

  `ifdef E203_HAS_FIO

  input [`E203_ADDR_SIZE-1:0]    fio_region_indic,

  input                          fio_icb_enable,

  output                         fio_icb_cmd_valid,
  input                          fio_icb_cmd_ready,
  output [`E203_ADDR_SIZE-1:0]   fio_icb_cmd_addr,
  output                         fio_icb_cmd_read,
  output [`E203_XLEN-1:0]        fio_icb_cmd_wdata,
  output [`E203_XLEN/8-1:0]      fio_icb_cmd_wmask,
  output                         fio_icb_cmd_lock,
  output                         fio_icb_cmd_excl,
  output [1:0]                   fio_icb_cmd_size,

  input                          fio_icb_rsp_valid,
  output                         fio_icb_rsp_ready,
  input                          fio_icb_rsp_err  ,
  input                          fio_icb_rsp_excl_ok  ,
  input  [`E203_XLEN-1:0]        fio_icb_rsp_rdata,
  `endif

  `ifdef E203_HAS_MEM_ITF

  input                          mem_icb_enable,

  output                         mem_icb_cmd_valid,
  input                          mem_icb_cmd_ready,
  output [`E203_ADDR_SIZE-1:0]   mem_icb_cmd_addr,
  output                         mem_icb_cmd_read,
  output [`E203_XLEN-1:0]        mem_icb_cmd_wdata,
  output [`E203_XLEN/8-1:0]      mem_icb_cmd_wmask,
  output                         mem_icb_cmd_lock,
  output                         mem_icb_cmd_excl,
  output [1:0]                   mem_icb_cmd_size,
  output [1:0]                   mem_icb_cmd_burst,
  output [1:0]                   mem_icb_cmd_beat,

  input                          mem_icb_rsp_valid,
  output                         mem_icb_rsp_ready,
  input                          mem_icb_rsp_err  ,
  input                          mem_icb_rsp_excl_ok,
  input  [`E203_XLEN-1:0]        mem_icb_rsp_rdata,
  `endif

  `ifdef E203_HAS_ITCM
  output itcm_ls,

  output [3-1:0]                   itcm_ram_cs,
  output [3-1:0]                   itcm_ram_we,
  output [3*`E203_ITCM_RAM_AW-1:0] itcm_ram_addr,
  output [3*`E203_ITCM_RAM_MW-1:0] itcm_ram_wem,
  output [3*`E203_ITCM_RAM_DW-1:0] itcm_ram_din,
  input  [3*`E203_ITCM_RAM_DW-1:0] itcm_ram_dout,
  output [3-1:0]                   clk_itcm_ram,
  `endif

  `ifdef E203_HAS_DTCM
  output dtcm_ls,

  output [3-1:0]                   dtcm_ram_cs,
  output [3-1:0]                   dtcm_ram_we,
  output [3*`E203_DTCM_RAM_AW-1:0] dtcm_ram_addr,
  output [3*`E203_DTCM_RAM_MW-1:0] dtcm_ram_wem,
  output [3*`E203_DTCM_RAM_DW-1:0] dtcm_ram_din,
  input  [3*`E203_DTCM_RAM_DW-1:0] dtcm_ram_dout,
  input  [2:0] dtcm_ecc_double,
  input  [2:0] dtcm_ecc_single,
  output [3-1:0]                   clk_dtcm_ram,
  `endif

  input  test_mode,

  input  clk,
  input  rst_n,
  input [`E203_ADDR_SIZE-1:0] HMR_apb_paddr,
  input                    HMR_apb_pwrite,
  input                    HMR_apb_pselx,
  input                    HMR_apb_penable,
  input   [`E203_XLEN-1:0] HMR_apb_pwdata,
  output  [`E203_XLEN-1:0] HMR_apb_prdata,

  output  hmr_irq,
  input   hmr_claim,
  output  hmr_irq_retract,

  output  hmr_mem_irq,
  // HMR/TMR F-2: retained safety supervisor interface.
  input   safety_isolate,
  output [2:0] safety_pair_diff,
  output safety_compare_valid,
  output safety_recover_done
  );

  wire core_cgstop;
  wire tcm_cgstop;

  wire core_ifu_active;
  wire core_exu_active;
  wire core_lsu_active;
  wire core_biu_active;

  wire rst_core;
  wire clk_core_ifu;
  wire clk_core_exu;
  wire clk_core_lsu;
  wire clk_core_biu;

  `ifdef E203_HAS_ITCM
  wire clk_itcm;
  wire itcm_active;
  `endif
  `ifdef E203_HAS_DTCM
  wire clk_dtcm;
  wire dtcm_active;
  `endif

  wire rst_aon;
  wire clk_aon;

  e203_reset_ctrl #(.MASTER(MASTER)) u_e203_reset_ctrl (
    .clk        (clk_aon  ),
    .rst_n      (rst_n    ),
    .test_mode  (test_mode),

    .rst_core   (rst_core),

  `ifdef E203_HAS_ITCM
    .rst_itcm   (rst_itcm),
  `endif
  `ifdef E203_HAS_DTCM
    .rst_dtcm   (rst_dtcm),
  `endif

    .rst_aon   (rst_aon)

  );

  e203_clk_ctrl u_e203_clk_ctrl(
    .clk          (clk          ),
    .rst_n        (rst_aon      ),
    .test_mode    (test_mode    ),

    .clk_aon      (clk_aon      ),

    .core_cgstop   (core_cgstop),

    .clk_core_ifu (clk_core_ifu      ),
    .clk_core_exu (clk_core_exu      ),
    .clk_core_lsu (clk_core_lsu      ),
    .clk_core_biu (clk_core_biu      ),
  `ifdef E203_HAS_ITCM
    .clk_itcm     (clk_itcm     ),
    .itcm_active  (itcm_active),
    .itcm_ls      (itcm_ls    ),
  `endif
  `ifdef E203_HAS_DTCM
    .clk_dtcm     (clk_dtcm     ),
    .dtcm_active  (dtcm_active),
    .dtcm_ls      (dtcm_ls    ),
  `endif

    .core_ifu_active(core_ifu_active),
    .core_exu_active(core_exu_active),
    .core_lsu_active(core_lsu_active),
    .core_biu_active(core_biu_active),
    .core_wfi     (core_wfi )
  );

  wire ext_irq_r;
  wire sft_irq_r;
  wire tmr_irq_r;

  e203_irq_sync  #(.MASTER(MASTER)) u_e203_irq_sync(
    .clk       (clk_aon  ),
    .rst_n     (rst_aon  ),

    .dbg_irq_a (dbg_irq_a),
    .dbg_irq_r (dbg_irq_r),

    .ext_irq_a   (ext_irq_a),
    .sft_irq_a   (sft_irq_a),
    .tmr_irq_a   (tmr_irq_a),
    .ext_irq_r   (ext_irq_r),
    .sft_irq_r   (sft_irq_r),
    .tmr_irq_r   (tmr_irq_r)
  );

  `ifdef E203_HAS_ITCM
  wire ifu2itcm_holdup;

  wire ifu2itcm_icb_cmd_valid;
  wire ifu2itcm_icb_cmd_ready;
  wire [`E203_ITCM_ADDR_WIDTH-1:0]   ifu2itcm_icb_cmd_addr;

  wire ifu2itcm_icb_rsp_valid;
  wire ifu2itcm_icb_rsp_ready;
  wire ifu2itcm_icb_rsp_err;
  wire [`E203_ITCM_DATA_WIDTH-1:0] ifu2itcm_icb_rsp_rdata;

  wire                         lsu2itcm_icb_cmd_valid;
  wire                         lsu2itcm_icb_cmd_ready;
  wire [`E203_ITCM_ADDR_WIDTH-1:0]   lsu2itcm_icb_cmd_addr;
  wire                         lsu2itcm_icb_cmd_read;
  wire [`E203_XLEN-1:0]        lsu2itcm_icb_cmd_wdata;
  wire [`E203_XLEN/8-1:0]      lsu2itcm_icb_cmd_wmask;
  wire                         lsu2itcm_icb_cmd_lock;
  wire                         lsu2itcm_icb_cmd_excl;
  wire [1:0]                   lsu2itcm_icb_cmd_size;
  wire                         lsu2itcm_icb_rsp_valid;
  wire                         lsu2itcm_icb_rsp_ready;
  wire                         lsu2itcm_icb_rsp_err  ;
  wire [`E203_XLEN-1:0]        lsu2itcm_icb_rsp_rdata;
  `endif

  `ifdef E203_HAS_DTCM
  wire                               lsu2dtcm_icb_cmd_valid;
  wire                               lsu2dtcm_icb_cmd_ready;
  wire [`E203_DTCM_ADDR_WIDTH-1:0]   lsu2dtcm_icb_cmd_addr;
  wire                               lsu2dtcm_icb_cmd_read;
  wire [`E203_XLEN-1:0]              lsu2dtcm_icb_cmd_wdata;
  wire [`E203_XLEN/8-1:0]            lsu2dtcm_icb_cmd_wmask;
  wire                               lsu2dtcm_icb_cmd_lock;
  wire                               lsu2dtcm_icb_cmd_excl;
  wire [1:0]                         lsu2dtcm_icb_cmd_size;
  wire                               lsu2dtcm_icb_rsp_valid;
  wire                               lsu2dtcm_icb_rsp_ready;
  wire                               lsu2dtcm_icb_rsp_err  ;
  wire [`E203_XLEN-1:0]              lsu2dtcm_icb_rsp_rdata;
  `endif

  `ifdef E203_HAS_CSR_NICE
  wire         nice_csr_valid;
  wire         nice_csr_ready;
  wire  [31:0] nice_csr_addr;
  wire         nice_csr_wr;
  wire  [31:0] nice_csr_wdata;
  wire  [31:0] nice_csr_rdata;

  e203_extend_csr u_e203_extend_csr(
    .nice_csr_valid (nice_csr_valid),
    .nice_csr_ready (nice_csr_ready),
    .nice_csr_addr  (nice_csr_addr ),
    .nice_csr_wr    (nice_csr_wr   ),
    .nice_csr_wdata (nice_csr_wdata),
    .nice_csr_rdata (nice_csr_rdata),
    .clk           (clk_core_exu ),
    .rst_n         (rst_core )
   );
  `endif

  `ifdef E203_HAS_NICE
     wire                   nice_mem_holdup          ;
     wire                   nice_req_valid           ;
     wire                   nice_req_ready           ;
     wire  [`E203_XLEN-1:0] nice_req_inst            ;
     wire  [`E203_XLEN-1:0] nice_req_rs1             ;
     wire  [`E203_XLEN-1:0] nice_req_rs2             ;

     wire                   nice_rsp_multicyc_valid  ;
     wire                   nice_rsp_multicyc_ready  ;
     wire  [`E203_XLEN-1:0] nice_rsp_multicyc_dat    ;
     wire                   nice_rsp_multicyc_err    ;

     wire                   nice_icb_cmd_valid       ;
     wire                   nice_icb_cmd_ready       ;
     wire [`E203_XLEN-1:0]  nice_icb_cmd_addr        ;
     wire                   nice_icb_cmd_read        ;
     wire [`E203_XLEN-1:0]  nice_icb_cmd_wdata       ;
     wire [1:0]             nice_icb_cmd_size        ;

     wire  nice_icb_rsp_valid                        ;
     wire  nice_icb_rsp_ready                        ;
     wire  [`E203_XLEN-1:0]  nice_icb_rsp_rdata      ;
     wire  nice_icb_rsp_err                          ;

   e203_subsys_nice_core u_e203_nice_core  (

    .nice_clk             (clk_aon),
    .nice_rst_n	          (rst_aon),
    .nice_active	         (),
    .nice_mem_holdup	  (nice_mem_holdup),

    .nice_req_valid       (nice_req_valid),
    .nice_req_ready       (nice_req_ready),
    .nice_req_inst        (nice_req_inst),
    .nice_req_rs1         (nice_req_rs1),
    .nice_req_rs2         (nice_req_rs2),

    .nice_rsp_valid       (nice_rsp_multicyc_valid),
    .nice_rsp_ready       (nice_rsp_multicyc_ready),
    .nice_rsp_rdat        (nice_rsp_multicyc_dat),
    .nice_rsp_err    	  (nice_rsp_multicyc_err),

    .nice_icb_cmd_valid   (nice_icb_cmd_valid),
    .nice_icb_cmd_ready   (nice_icb_cmd_ready),
    .nice_icb_cmd_addr    (nice_icb_cmd_addr),
    .nice_icb_cmd_read    (nice_icb_cmd_read),
    .nice_icb_cmd_wdata   (nice_icb_cmd_wdata),
    .nice_icb_cmd_size    (nice_icb_cmd_size),

    .nice_icb_rsp_valid   (nice_icb_rsp_valid),
    .nice_icb_rsp_ready   (nice_icb_rsp_ready),
    .nice_icb_rsp_rdata   (nice_icb_rsp_rdata),
    .nice_icb_rsp_err     (nice_icb_rsp_err)

   );
  `endif

e203_input_t   e203_inputs_core  [0:2] ;
e203_output_t  e203_outputs_core [0:2] ;
e203_output_t        majority_core_outputs;

wire [31:0] i_top_wbck_wdat ;
wire [4:0]  i_top_wbck_rdidx;
wire        i_top_wbck_ena  ;

wire   [2:0]   i_core_sel     ;
wire           i_csr_ena      ;
wire           i_csr_wr_en    ;
wire           i_csr_rd_en    ;
wire   [11:0]  i_csr_idx      ;
wire   [31:0]  i_wbck_csr_dat ;

wire   i_voted_csr_ena   ;
wire   i_voted_csr_wr_en ;
wire   i_voted_csr_rd_en ;
wire  [11:0]  i_voted_csr_idx   ;
wire  [31:0]  i_voted_wbck_csr_dat ;
wire [`E203_PC_SIZE-1:0] HMR_pc;
wire HMR_pc_ena;

wire hmr_drain;

wire hmr_core_rst;

wire   [31:0]  o_read_csr_dat ;
assign o_read_csr_dat = majority_core_outputs.o_read_csr_dat;

wire hmr_irq_mask = |i_core_sel;

wire [2:0] c_itcm_active,c_dtcm_active;
`ifdef TMRO_BOARD_FI
wire [95:0] lab_boots, lab_readies;
wire lab_tcm_pause=(lab_hold && lab_domain[1]) || lab_memory_busy;
assign lab_quiet=e203_outputs_core[0].hmr_quiet & e203_outputs_core[1].hmr_quiet & e203_outputs_core[2].hmr_quiet &
 (!lab_tcm_pause || (!(|c_itcm_active) && !(|c_dtcm_active))) && !lab_memory_busy;
assign lab_boot=(lab_boots[31:0]&lab_boots[63:32])|(lab_boots[31:0]&lab_boots[95:64])|(lab_boots[63:32]&lab_boots[95:64]);
assign lab_ready=(lab_readies[31:0]&lab_readies[63:32])|(lab_readies[31:0]&lab_readies[95:64])|(lab_readies[63:32]&lab_readies[95:64]);
`endif
for (genvar i = 0; i < 3; i++) begin : gen_cores
`ifdef TMRO_V1
  wire tmro_core_pkg::recovery_cmd_t tmro_recovery;
  wire tmro_core_pkg::csr_channel_t tmro_voted_csr;
  wire tmro_core_pkg::observation_t tmro_observation;
  assign tmro_recovery.rf_data = i_top_wbck_wdat;
  assign tmro_recovery.rf_address = i_top_wbck_rdidx;
  assign tmro_recovery.rf_write = i_top_wbck_ena;
  assign tmro_recovery.select_restore = i_core_sel[i];
  assign tmro_recovery.csr.enable = i_csr_ena;
  assign tmro_recovery.csr.write = i_csr_wr_en;
  assign tmro_recovery.csr.read = i_csr_rd_en;
  assign tmro_recovery.csr.address = i_csr_idx;
  assign tmro_recovery.csr.data = i_wbck_csr_dat;
  `ifdef TMRO_BOARD_FI
  assign tmro_recovery.resume = HMR_pc_ena | lab_resume;
  assign tmro_recovery.resume_pc = lab_resume ? lab_entry : HMR_pc;
  assign tmro_recovery.quiesce = hmr_drain | lab_hold;
`else
  assign tmro_recovery.resume = HMR_pc_ena;
  assign tmro_recovery.resume_pc = HMR_pc;
  assign tmro_recovery.quiesce = hmr_drain;
`endif
  assign tmro_voted_csr.enable = i_voted_csr_ena;
  assign tmro_voted_csr.write = i_voted_csr_wr_en;
  assign tmro_voted_csr.read = i_voted_csr_rd_en;
  assign tmro_voted_csr.address = i_voted_csr_idx;
  assign tmro_voted_csr.data = i_voted_wbck_csr_dat;
  assign e203_outputs_core[i].o_wbck_ena = tmro_observation.rf_write;
  assign e203_outputs_core[i].o_wbck_rdidx = tmro_observation.rf_address;
  assign e203_outputs_core[i].o_wbck_wdat = tmro_observation.rf_data;
  assign e203_outputs_core[i].csr_ena = tmro_observation.csr.enable;
  assign e203_outputs_core[i].csr_wr_en = tmro_observation.csr.write;
  assign e203_outputs_core[i].csr_rd_en = tmro_observation.csr.read;
  assign e203_outputs_core[i].csr_idx = tmro_observation.csr.address;
  assign e203_outputs_core[i].wbck_csr_dat = tmro_observation.csr.data;
  assign e203_outputs_core[i].o_read_csr_dat = tmro_observation.csr_read_data;
  assign e203_outputs_core[i].hmr_quiet = tmro_observation.quiet;
  assign e203_outputs_core[i].hmr_resume_pc = tmro_observation.resume_pc;
  assign e203_outputs_core[i].cmt_badaddr = tmro_observation.trap_address;
  assign e203_outputs_core[i].cmt_badaddr_ena = tmro_observation.trap_address_write;
  assign e203_outputs_core[i].cmt_epc = tmro_observation.trap_epc;
  assign e203_outputs_core[i].cmt_epc_ena = tmro_observation.trap_epc_write;
  assign e203_outputs_core[i].cmt_cause = tmro_observation.trap_cause;
  assign e203_outputs_core[i].cmt_cause_ena = tmro_observation.trap_cause_write;
  assign e203_outputs_core[i].cmt_instret_ena = tmro_observation.instret;
  assign e203_outputs_core[i].cmt_status_ena = tmro_observation.trap_status_write;
  assign e203_outputs_core[i].cmt_mret_ena = tmro_observation.mret;
  (* DONT_TOUCH = "true" *) tmro_ctrl_core u_e203_core(
`ifdef TMRO_BOARD_FI
    .lab_domain(lab_domain), .lab_address(lab_address), .lab_fire(lab_fire[i]), .lab_reg(lab_reg), .lab_mask(lab_mask),
    .lab_error(lab_error[i]), .lab_ack(lab_ack[i]), .lab_pre(lab_pre[32*i+:32]), .lab_post(lab_post[32*i+:32]),
    .lab_critical(lab_critical[i]), .lab_boot(lab_boots[32*i+:32]), .lab_ready(lab_readies[32*i+:32]),
`endif

    .recovery_i(tmro_recovery),
    .voted_csr_i(tmro_voted_csr),
    .observation_o(tmro_observation),
    .pc_rtvec                (pc_rtvec),

    .core_mhartid            (core_mhartid),
    .dbg_irq_r               (dbg_irq_r & ~hmr_irq_mask),
    .lcl_irq_r               (`E203_LIRQ_NUM'b0),
    .ext_irq_r               (ext_irq_r & ~hmr_irq_mask),
    .sft_irq_r               (sft_irq_r & ~hmr_irq_mask),
    .tmr_irq_r               (tmr_irq_r & ~hmr_irq_mask),
    .evt_r                   (`E203_EVT_NUM'b0),

    .dcsr_r          (dcsr_r         ),
    .dpc_r           (dpc_r          ),
    .dscratch_r      (dscratch_r     ),

    .dbg_mode                (dbg_mode       ),
    .dbg_halt_r              (dbg_halt_r     ),
    .dbg_step_r              (dbg_step_r     ),
    .dbg_ebreakm_r           (dbg_ebreakm_r),
    .dbg_stopcycle           (dbg_stopcycle),

    .itcm_region_indic       (`E203_ITCM_ADDR_BASE),
    .dtcm_region_indic       (`E203_DTCM_ADDR_BASE),

    .ifu2itcm_holdup         (ifu2itcm_holdup       ),

    .inspect_pc              (e203_outputs_core[i].inspect_pc),
    .tcm_cgstop              (e203_outputs_core[i].tcm_cgstop),
    .core_cgstop             (e203_outputs_core[i].core_cgstop),
    .tm_stop                 (e203_outputs_core[i].tm_stop),

    .ifu_active              (e203_outputs_core[i].ifu_active),
    .exu_active              (e203_outputs_core[i].exu_active),
    .lsu_active              (e203_outputs_core[i].lsu_active),
    .biu_active              (e203_outputs_core[i].biu_active),
    .core_wfi                (e203_outputs_core[i].core_wfi),

    .cmt_dpc                 (e203_outputs_core[i].cmt_dpc        ),
    .cmt_dpc_ena             (e203_outputs_core[i].cmt_dpc_ena    ),
    .cmt_dcause              (e203_outputs_core[i].cmt_dcause     ),
    .cmt_dcause_ena          (e203_outputs_core[i].cmt_dcause_ena ),

    .wr_dcsr_ena     (e203_outputs_core[i].wr_dcsr_ena    ),
    .wr_dpc_ena      (e203_outputs_core[i].wr_dpc_ena     ),
    .wr_dscratch_ena (e203_outputs_core[i].wr_dscratch_ena),

    .wr_csr_nxt      (e203_outputs_core[i].wr_csr_nxt    ),

    .ifu2itcm_icb_cmd_valid  (e203_outputs_core[i].ifu2itcm_icb_cmd_valid),
    .ifu2itcm_icb_cmd_ready  (ifu2itcm_icb_cmd_ready & ~safety_isolate),
    .ifu2itcm_icb_cmd_addr   (e203_outputs_core[i].ifu2itcm_icb_cmd_addr ),
    .ifu2itcm_icb_rsp_valid  (ifu2itcm_icb_rsp_valid),
    .ifu2itcm_icb_rsp_ready  (e203_outputs_core[i].ifu2itcm_icb_rsp_ready),
    .ifu2itcm_icb_rsp_err    (ifu2itcm_icb_rsp_err  ),
    .ifu2itcm_icb_rsp_rdata  (ifu2itcm_icb_rsp_rdata),

    .lsu2itcm_icb_cmd_valid  (e203_outputs_core[i].lsu2itcm_icb_cmd_valid),
    .lsu2itcm_icb_cmd_ready  (lsu2itcm_icb_cmd_ready & ~safety_isolate),
    .lsu2itcm_icb_cmd_addr   (e203_outputs_core[i].lsu2itcm_icb_cmd_addr ),
    .lsu2itcm_icb_cmd_read   (e203_outputs_core[i].lsu2itcm_icb_cmd_read ),
    .lsu2itcm_icb_cmd_wdata  (e203_outputs_core[i].lsu2itcm_icb_cmd_wdata),
    .lsu2itcm_icb_cmd_wmask  (e203_outputs_core[i].lsu2itcm_icb_cmd_wmask),
    .lsu2itcm_icb_cmd_lock   (e203_outputs_core[i].lsu2itcm_icb_cmd_lock ),
    .lsu2itcm_icb_cmd_excl   (e203_outputs_core[i].lsu2itcm_icb_cmd_excl ),
    .lsu2itcm_icb_cmd_size   (e203_outputs_core[i].lsu2itcm_icb_cmd_size ),

    .lsu2itcm_icb_rsp_valid  (lsu2itcm_icb_rsp_valid),
    .lsu2itcm_icb_rsp_ready  (e203_outputs_core[i].lsu2itcm_icb_rsp_ready),
    .lsu2itcm_icb_rsp_err    (lsu2itcm_icb_rsp_err  ),
    .lsu2itcm_icb_rsp_excl_ok(1'b0),
    .lsu2itcm_icb_rsp_rdata  (lsu2itcm_icb_rsp_rdata),

    .lsu2dtcm_icb_cmd_valid  (e203_outputs_core[i].lsu2dtcm_icb_cmd_valid),
    .lsu2dtcm_icb_cmd_ready  (lsu2dtcm_icb_cmd_ready & ~safety_isolate),
    .lsu2dtcm_icb_cmd_addr   (e203_outputs_core[i].lsu2dtcm_icb_cmd_addr ),
    .lsu2dtcm_icb_cmd_read   (e203_outputs_core[i].lsu2dtcm_icb_cmd_read ),
    .lsu2dtcm_icb_cmd_wdata  (e203_outputs_core[i].lsu2dtcm_icb_cmd_wdata),
    .lsu2dtcm_icb_cmd_wmask  (e203_outputs_core[i].lsu2dtcm_icb_cmd_wmask),
    .lsu2dtcm_icb_cmd_lock   (e203_outputs_core[i].lsu2dtcm_icb_cmd_lock ),
    .lsu2dtcm_icb_cmd_excl   (e203_outputs_core[i].lsu2dtcm_icb_cmd_excl ),
    .lsu2dtcm_icb_cmd_size   (e203_outputs_core[i].lsu2dtcm_icb_cmd_size ),

    .lsu2dtcm_icb_rsp_valid  (lsu2dtcm_icb_rsp_valid),
    .lsu2dtcm_icb_rsp_ready  (e203_outputs_core[i].lsu2dtcm_icb_rsp_ready),
    .lsu2dtcm_icb_rsp_err    (lsu2dtcm_icb_rsp_err  ),
    .lsu2dtcm_icb_rsp_excl_ok(1'b0),
    .lsu2dtcm_icb_rsp_rdata  (lsu2dtcm_icb_rsp_rdata),

    .ppi_icb_enable        (ppi_icb_enable),
    .ppi_region_indic      (ppi_region_indic ),
    .ppi_icb_cmd_valid     (e203_outputs_core[i].ppi_icb_cmd_valid),
    .ppi_icb_cmd_ready     (ppi_icb_cmd_ready & ~safety_isolate),
    .ppi_icb_cmd_addr      (e203_outputs_core[i].ppi_icb_cmd_addr ),
    .ppi_icb_cmd_read      (e203_outputs_core[i].ppi_icb_cmd_read ),
    .ppi_icb_cmd_wdata     (e203_outputs_core[i].ppi_icb_cmd_wdata),
    .ppi_icb_cmd_wmask     (e203_outputs_core[i].ppi_icb_cmd_wmask),
    .ppi_icb_cmd_lock      (e203_outputs_core[i].ppi_icb_cmd_lock ),
    .ppi_icb_cmd_excl      (e203_outputs_core[i].ppi_icb_cmd_excl ),
    .ppi_icb_cmd_size      (e203_outputs_core[i].ppi_icb_cmd_size ),

    .ppi_icb_rsp_valid     (ppi_icb_rsp_valid),
    .ppi_icb_rsp_ready     (e203_outputs_core[i].ppi_icb_rsp_ready),
    .ppi_icb_rsp_err       (ppi_icb_rsp_err  ),
    .ppi_icb_rsp_excl_ok   (ppi_icb_rsp_excl_ok),
    .ppi_icb_rsp_rdata     (ppi_icb_rsp_rdata),

    .plic_icb_enable        (plic_icb_enable),
    .plic_region_indic      (plic_region_indic ),
    .plic_icb_cmd_valid     (e203_outputs_core[i].plic_icb_cmd_valid),
    .plic_icb_cmd_ready     (plic_icb_cmd_ready & ~safety_isolate),
    .plic_icb_cmd_addr      (e203_outputs_core[i].plic_icb_cmd_addr ),
    .plic_icb_cmd_read      (e203_outputs_core[i].plic_icb_cmd_read ),
    .plic_icb_cmd_wdata     (e203_outputs_core[i].plic_icb_cmd_wdata),
    .plic_icb_cmd_wmask     (e203_outputs_core[i].plic_icb_cmd_wmask),
    .plic_icb_cmd_lock      (e203_outputs_core[i].plic_icb_cmd_lock ),
    .plic_icb_cmd_excl      (e203_outputs_core[i].plic_icb_cmd_excl ),
    .plic_icb_cmd_size      (e203_outputs_core[i].plic_icb_cmd_size ),

    .plic_icb_rsp_valid     (plic_icb_rsp_valid),
    .plic_icb_rsp_ready     (e203_outputs_core[i].plic_icb_rsp_ready),
    .plic_icb_rsp_err       (plic_icb_rsp_err  ),
    .plic_icb_rsp_excl_ok   (plic_icb_rsp_excl_ok),
    .plic_icb_rsp_rdata     (plic_icb_rsp_rdata),

    .clint_icb_enable        (clint_icb_enable),
    .clint_region_indic      (clint_region_indic ),
    .clint_icb_cmd_valid     (e203_outputs_core[i].clint_icb_cmd_valid),
    .clint_icb_cmd_ready     (clint_icb_cmd_ready & ~safety_isolate),
    .clint_icb_cmd_addr      (e203_outputs_core[i].clint_icb_cmd_addr ),
    .clint_icb_cmd_read      (e203_outputs_core[i].clint_icb_cmd_read ),
    .clint_icb_cmd_wdata     (e203_outputs_core[i].clint_icb_cmd_wdata),
    .clint_icb_cmd_wmask     (e203_outputs_core[i].clint_icb_cmd_wmask),
    .clint_icb_cmd_lock      (e203_outputs_core[i].clint_icb_cmd_lock ),
    .clint_icb_cmd_excl      (e203_outputs_core[i].clint_icb_cmd_excl ),
    .clint_icb_cmd_size      (e203_outputs_core[i].clint_icb_cmd_size ),

    .clint_icb_rsp_valid     (clint_icb_rsp_valid),
    .clint_icb_rsp_ready     (e203_outputs_core[i].clint_icb_rsp_ready),
    .clint_icb_rsp_err       (clint_icb_rsp_err  ),
    .clint_icb_rsp_excl_ok   (clint_icb_rsp_excl_ok),
    .clint_icb_rsp_rdata     (clint_icb_rsp_rdata),

    .fio_icb_enable        (fio_icb_enable),
    .fio_region_indic      (fio_region_indic ),
    .fio_icb_cmd_valid     (e203_outputs_core[i].fio_icb_cmd_valid),
    .fio_icb_cmd_ready     (fio_icb_cmd_ready & ~safety_isolate),
    .fio_icb_cmd_addr      (e203_outputs_core[i].fio_icb_cmd_addr ),
    .fio_icb_cmd_read      (e203_outputs_core[i].fio_icb_cmd_read ),
    .fio_icb_cmd_wdata     (e203_outputs_core[i].fio_icb_cmd_wdata),
    .fio_icb_cmd_wmask     (e203_outputs_core[i].fio_icb_cmd_wmask),
    .fio_icb_cmd_lock      (e203_outputs_core[i].fio_icb_cmd_lock ),
    .fio_icb_cmd_excl      (e203_outputs_core[i].fio_icb_cmd_excl ),
    .fio_icb_cmd_size      (e203_outputs_core[i].fio_icb_cmd_size ),

    .fio_icb_rsp_valid     (fio_icb_rsp_valid),
    .fio_icb_rsp_ready     (e203_outputs_core[i].fio_icb_rsp_ready),
    .fio_icb_rsp_err       (fio_icb_rsp_err  ),
    .fio_icb_rsp_excl_ok   (fio_icb_rsp_excl_ok),
    .fio_icb_rsp_rdata     (fio_icb_rsp_rdata),

    .mem_icb_enable     (mem_icb_enable),
    .mem_icb_cmd_valid  (e203_outputs_core[i].mem_icb_cmd_valid),
    .mem_icb_cmd_ready  (mem_icb_cmd_ready & ~safety_isolate),
    .mem_icb_cmd_addr   (e203_outputs_core[i].mem_icb_cmd_addr ),
    .mem_icb_cmd_read   (e203_outputs_core[i].mem_icb_cmd_read ),
    .mem_icb_cmd_wdata  (e203_outputs_core[i].mem_icb_cmd_wdata),
    .mem_icb_cmd_wmask  (e203_outputs_core[i].mem_icb_cmd_wmask),
    .mem_icb_cmd_lock   (e203_outputs_core[i].mem_icb_cmd_lock ),
    .mem_icb_cmd_excl   (e203_outputs_core[i].mem_icb_cmd_excl ),
    .mem_icb_cmd_size   (e203_outputs_core[i].mem_icb_cmd_size ),
    .mem_icb_cmd_burst  (e203_outputs_core[i].mem_icb_cmd_burst ),
    .mem_icb_cmd_beat   (e203_outputs_core[i].mem_icb_cmd_beat ),

    .mem_icb_rsp_valid  (mem_icb_rsp_valid),
    .mem_icb_rsp_ready  (e203_outputs_core[i].mem_icb_rsp_ready),
    .mem_icb_rsp_err    (mem_icb_rsp_err  ),
    .mem_icb_rsp_excl_ok(mem_icb_rsp_excl_ok  ),
    .mem_icb_rsp_rdata  (mem_icb_rsp_rdata),

    .clk_aon           (clk_aon           ),
    .clk_core_ifu      (clk_core_ifu      ),
    .clk_core_exu      (clk_core_exu      ),
    .clk_core_lsu      (clk_core_lsu      ),
    .clk_core_biu      (clk_core_biu      ),
    .test_mode         (test_mode),
    .rst_n             (rst_core & ~hmr_core_rst)
  );
`else
  (* DONT_TOUCH = "true" *) e203_core u_e203_core(
    .HMR_pc_ena(HMR_pc_ena),
    .HMR_pc(HMR_pc),
    .i_hmr_drain       (hmr_drain),
    .o_hmr_quiet       (e203_outputs_core[i].hmr_quiet),
    .o_hmr_resume_pc   (e203_outputs_core[i].hmr_resume_pc),
    .o_cmt_badaddr     (e203_outputs_core[i].cmt_badaddr),
    .o_cmt_badaddr_ena (e203_outputs_core[i].cmt_badaddr_ena),
    .o_cmt_epc         (e203_outputs_core[i].cmt_epc),
    .o_cmt_epc_ena     (e203_outputs_core[i].cmt_epc_ena),
    .o_cmt_cause       (e203_outputs_core[i].cmt_cause),
    .o_cmt_cause_ena   (e203_outputs_core[i].cmt_cause_ena),
    .o_cmt_instret_ena (e203_outputs_core[i].cmt_instret_ena),
    .o_cmt_status_ena  (e203_outputs_core[i].cmt_status_ena),
    .o_cmt_mret_ena    (e203_outputs_core[i].cmt_mret_ena),
    .pc_rtvec                (pc_rtvec),

    .core_mhartid            (core_mhartid),
    .dbg_irq_r               (dbg_irq_r & ~hmr_irq_mask),
    .lcl_irq_r               (`E203_LIRQ_NUM'b0),
    .ext_irq_r               (ext_irq_r & ~hmr_irq_mask),
    .sft_irq_r               (sft_irq_r & ~hmr_irq_mask),
    .tmr_irq_r               (tmr_irq_r & ~hmr_irq_mask),
    .evt_r                   (`E203_EVT_NUM'b0),

    .dcsr_r          (dcsr_r         ),
    .dpc_r           (dpc_r          ),
    .dscratch_r      (dscratch_r     ),

    .dbg_mode                (dbg_mode       ),
    .dbg_halt_r              (dbg_halt_r     ),
    .dbg_step_r              (dbg_step_r     ),
    .dbg_ebreakm_r           (dbg_ebreakm_r),
    .dbg_stopcycle           (dbg_stopcycle),

    .itcm_region_indic       (`E203_ITCM_ADDR_BASE),
    .dtcm_region_indic       (`E203_DTCM_ADDR_BASE),

    .ifu2itcm_holdup         (ifu2itcm_holdup       ),

    .inspect_pc              (e203_outputs_core[i].inspect_pc),
    .tcm_cgstop              (e203_outputs_core[i].tcm_cgstop),
    .core_cgstop             (e203_outputs_core[i].core_cgstop),
    .tm_stop                 (e203_outputs_core[i].tm_stop),

    .ifu_active              (e203_outputs_core[i].ifu_active),
    .exu_active              (e203_outputs_core[i].exu_active),
    .lsu_active              (e203_outputs_core[i].lsu_active),
    .biu_active              (e203_outputs_core[i].biu_active),
    .core_wfi                (e203_outputs_core[i].core_wfi),

    .cmt_dpc                 (e203_outputs_core[i].cmt_dpc        ),
    .cmt_dpc_ena             (e203_outputs_core[i].cmt_dpc_ena    ),
    .cmt_dcause              (e203_outputs_core[i].cmt_dcause     ),
    .cmt_dcause_ena          (e203_outputs_core[i].cmt_dcause_ena ),

    .wr_dcsr_ena     (e203_outputs_core[i].wr_dcsr_ena    ),
    .wr_dpc_ena      (e203_outputs_core[i].wr_dpc_ena     ),
    .wr_dscratch_ena (e203_outputs_core[i].wr_dscratch_ena),

    .wr_csr_nxt      (e203_outputs_core[i].wr_csr_nxt    ),

    .ifu2itcm_icb_cmd_valid  (e203_outputs_core[i].ifu2itcm_icb_cmd_valid),
    .ifu2itcm_icb_cmd_ready  (ifu2itcm_icb_cmd_ready & ~safety_isolate),
    .ifu2itcm_icb_cmd_addr   (e203_outputs_core[i].ifu2itcm_icb_cmd_addr ),
    .ifu2itcm_icb_rsp_valid  (ifu2itcm_icb_rsp_valid),
    .ifu2itcm_icb_rsp_ready  (e203_outputs_core[i].ifu2itcm_icb_rsp_ready),
    .ifu2itcm_icb_rsp_err    (ifu2itcm_icb_rsp_err  ),
    .ifu2itcm_icb_rsp_rdata  (ifu2itcm_icb_rsp_rdata),

    .lsu2itcm_icb_cmd_valid  (e203_outputs_core[i].lsu2itcm_icb_cmd_valid),
    .lsu2itcm_icb_cmd_ready  (lsu2itcm_icb_cmd_ready & ~safety_isolate),
    .lsu2itcm_icb_cmd_addr   (e203_outputs_core[i].lsu2itcm_icb_cmd_addr ),
    .lsu2itcm_icb_cmd_read   (e203_outputs_core[i].lsu2itcm_icb_cmd_read ),
    .lsu2itcm_icb_cmd_wdata  (e203_outputs_core[i].lsu2itcm_icb_cmd_wdata),
    .lsu2itcm_icb_cmd_wmask  (e203_outputs_core[i].lsu2itcm_icb_cmd_wmask),
    .lsu2itcm_icb_cmd_lock   (e203_outputs_core[i].lsu2itcm_icb_cmd_lock ),
    .lsu2itcm_icb_cmd_excl   (e203_outputs_core[i].lsu2itcm_icb_cmd_excl ),
    .lsu2itcm_icb_cmd_size   (e203_outputs_core[i].lsu2itcm_icb_cmd_size ),

    .lsu2itcm_icb_rsp_valid  (lsu2itcm_icb_rsp_valid),
    .lsu2itcm_icb_rsp_ready  (e203_outputs_core[i].lsu2itcm_icb_rsp_ready),
    .lsu2itcm_icb_rsp_err    (lsu2itcm_icb_rsp_err  ),
    .lsu2itcm_icb_rsp_excl_ok(1'b0),
    .lsu2itcm_icb_rsp_rdata  (lsu2itcm_icb_rsp_rdata),

    .lsu2dtcm_icb_cmd_valid  (e203_outputs_core[i].lsu2dtcm_icb_cmd_valid),
    .lsu2dtcm_icb_cmd_ready  (lsu2dtcm_icb_cmd_ready & ~safety_isolate),
    .lsu2dtcm_icb_cmd_addr   (e203_outputs_core[i].lsu2dtcm_icb_cmd_addr ),
    .lsu2dtcm_icb_cmd_read   (e203_outputs_core[i].lsu2dtcm_icb_cmd_read ),
    .lsu2dtcm_icb_cmd_wdata  (e203_outputs_core[i].lsu2dtcm_icb_cmd_wdata),
    .lsu2dtcm_icb_cmd_wmask  (e203_outputs_core[i].lsu2dtcm_icb_cmd_wmask),
    .lsu2dtcm_icb_cmd_lock   (e203_outputs_core[i].lsu2dtcm_icb_cmd_lock ),
    .lsu2dtcm_icb_cmd_excl   (e203_outputs_core[i].lsu2dtcm_icb_cmd_excl ),
    .lsu2dtcm_icb_cmd_size   (e203_outputs_core[i].lsu2dtcm_icb_cmd_size ),

    .lsu2dtcm_icb_rsp_valid  (lsu2dtcm_icb_rsp_valid),
    .lsu2dtcm_icb_rsp_ready  (e203_outputs_core[i].lsu2dtcm_icb_rsp_ready),
    .lsu2dtcm_icb_rsp_err    (lsu2dtcm_icb_rsp_err  ),
    .lsu2dtcm_icb_rsp_excl_ok(1'b0),
    .lsu2dtcm_icb_rsp_rdata  (lsu2dtcm_icb_rsp_rdata),

    .ppi_icb_enable        (ppi_icb_enable),
    .ppi_region_indic      (ppi_region_indic ),
    .ppi_icb_cmd_valid     (e203_outputs_core[i].ppi_icb_cmd_valid),
    .ppi_icb_cmd_ready     (ppi_icb_cmd_ready & ~safety_isolate),
    .ppi_icb_cmd_addr      (e203_outputs_core[i].ppi_icb_cmd_addr ),
    .ppi_icb_cmd_read      (e203_outputs_core[i].ppi_icb_cmd_read ),
    .ppi_icb_cmd_wdata     (e203_outputs_core[i].ppi_icb_cmd_wdata),
    .ppi_icb_cmd_wmask     (e203_outputs_core[i].ppi_icb_cmd_wmask),
    .ppi_icb_cmd_lock      (e203_outputs_core[i].ppi_icb_cmd_lock ),
    .ppi_icb_cmd_excl      (e203_outputs_core[i].ppi_icb_cmd_excl ),
    .ppi_icb_cmd_size      (e203_outputs_core[i].ppi_icb_cmd_size ),

    .ppi_icb_rsp_valid     (ppi_icb_rsp_valid),
    .ppi_icb_rsp_ready     (e203_outputs_core[i].ppi_icb_rsp_ready),
    .ppi_icb_rsp_err       (ppi_icb_rsp_err  ),
    .ppi_icb_rsp_excl_ok   (ppi_icb_rsp_excl_ok),
    .ppi_icb_rsp_rdata     (ppi_icb_rsp_rdata),

    .plic_icb_enable        (plic_icb_enable),
    .plic_region_indic      (plic_region_indic ),
    .plic_icb_cmd_valid     (e203_outputs_core[i].plic_icb_cmd_valid),
    .plic_icb_cmd_ready     (plic_icb_cmd_ready & ~safety_isolate),
    .plic_icb_cmd_addr      (e203_outputs_core[i].plic_icb_cmd_addr ),
    .plic_icb_cmd_read      (e203_outputs_core[i].plic_icb_cmd_read ),
    .plic_icb_cmd_wdata     (e203_outputs_core[i].plic_icb_cmd_wdata),
    .plic_icb_cmd_wmask     (e203_outputs_core[i].plic_icb_cmd_wmask),
    .plic_icb_cmd_lock      (e203_outputs_core[i].plic_icb_cmd_lock ),
    .plic_icb_cmd_excl      (e203_outputs_core[i].plic_icb_cmd_excl ),
    .plic_icb_cmd_size      (e203_outputs_core[i].plic_icb_cmd_size ),

    .plic_icb_rsp_valid     (plic_icb_rsp_valid),
    .plic_icb_rsp_ready     (e203_outputs_core[i].plic_icb_rsp_ready),
    .plic_icb_rsp_err       (plic_icb_rsp_err  ),
    .plic_icb_rsp_excl_ok   (plic_icb_rsp_excl_ok),
    .plic_icb_rsp_rdata     (plic_icb_rsp_rdata),

    .clint_icb_enable        (clint_icb_enable),
    .clint_region_indic      (clint_region_indic ),
    .clint_icb_cmd_valid     (e203_outputs_core[i].clint_icb_cmd_valid),
    .clint_icb_cmd_ready     (clint_icb_cmd_ready & ~safety_isolate),
    .clint_icb_cmd_addr      (e203_outputs_core[i].clint_icb_cmd_addr ),
    .clint_icb_cmd_read      (e203_outputs_core[i].clint_icb_cmd_read ),
    .clint_icb_cmd_wdata     (e203_outputs_core[i].clint_icb_cmd_wdata),
    .clint_icb_cmd_wmask     (e203_outputs_core[i].clint_icb_cmd_wmask),
    .clint_icb_cmd_lock      (e203_outputs_core[i].clint_icb_cmd_lock ),
    .clint_icb_cmd_excl      (e203_outputs_core[i].clint_icb_cmd_excl ),
    .clint_icb_cmd_size      (e203_outputs_core[i].clint_icb_cmd_size ),

    .clint_icb_rsp_valid     (clint_icb_rsp_valid),
    .clint_icb_rsp_ready     (e203_outputs_core[i].clint_icb_rsp_ready),
    .clint_icb_rsp_err       (clint_icb_rsp_err  ),
    .clint_icb_rsp_excl_ok   (clint_icb_rsp_excl_ok),
    .clint_icb_rsp_rdata     (clint_icb_rsp_rdata),

    .fio_icb_enable        (fio_icb_enable),
    .fio_region_indic      (fio_region_indic ),
    .fio_icb_cmd_valid     (e203_outputs_core[i].fio_icb_cmd_valid),
    .fio_icb_cmd_ready     (fio_icb_cmd_ready & ~safety_isolate),
    .fio_icb_cmd_addr      (e203_outputs_core[i].fio_icb_cmd_addr ),
    .fio_icb_cmd_read      (e203_outputs_core[i].fio_icb_cmd_read ),
    .fio_icb_cmd_wdata     (e203_outputs_core[i].fio_icb_cmd_wdata),
    .fio_icb_cmd_wmask     (e203_outputs_core[i].fio_icb_cmd_wmask),
    .fio_icb_cmd_lock      (e203_outputs_core[i].fio_icb_cmd_lock ),
    .fio_icb_cmd_excl      (e203_outputs_core[i].fio_icb_cmd_excl ),
    .fio_icb_cmd_size      (e203_outputs_core[i].fio_icb_cmd_size ),

    .fio_icb_rsp_valid     (fio_icb_rsp_valid),
    .fio_icb_rsp_ready     (e203_outputs_core[i].fio_icb_rsp_ready),
    .fio_icb_rsp_err       (fio_icb_rsp_err  ),
    .fio_icb_rsp_excl_ok   (fio_icb_rsp_excl_ok),
    .fio_icb_rsp_rdata     (fio_icb_rsp_rdata),

    .mem_icb_enable     (mem_icb_enable),
    .mem_icb_cmd_valid  (e203_outputs_core[i].mem_icb_cmd_valid),
    .mem_icb_cmd_ready  (mem_icb_cmd_ready & ~safety_isolate),
    .mem_icb_cmd_addr   (e203_outputs_core[i].mem_icb_cmd_addr ),
    .mem_icb_cmd_read   (e203_outputs_core[i].mem_icb_cmd_read ),
    .mem_icb_cmd_wdata  (e203_outputs_core[i].mem_icb_cmd_wdata),
    .mem_icb_cmd_wmask  (e203_outputs_core[i].mem_icb_cmd_wmask),
    .mem_icb_cmd_lock   (e203_outputs_core[i].mem_icb_cmd_lock ),
    .mem_icb_cmd_excl   (e203_outputs_core[i].mem_icb_cmd_excl ),
    .mem_icb_cmd_size   (e203_outputs_core[i].mem_icb_cmd_size ),
    .mem_icb_cmd_burst  (e203_outputs_core[i].mem_icb_cmd_burst ),
    .mem_icb_cmd_beat   (e203_outputs_core[i].mem_icb_cmd_beat ),

    .mem_icb_rsp_valid  (mem_icb_rsp_valid),
    .mem_icb_rsp_ready  (e203_outputs_core[i].mem_icb_rsp_ready),
    .mem_icb_rsp_err    (mem_icb_rsp_err  ),
    .mem_icb_rsp_excl_ok(mem_icb_rsp_excl_ok  ),
    .mem_icb_rsp_rdata  (mem_icb_rsp_rdata),

    .clk_aon           (clk_aon           ),
    .clk_core_ifu      (clk_core_ifu      ),
    .clk_core_exu      (clk_core_exu      ),
    .clk_core_lsu      (clk_core_lsu      ),
    .clk_core_biu      (clk_core_biu      ),
    .test_mode         (test_mode),
    .rst_n             (rst_core & ~hmr_core_rst),

    .o_core_wbck_wdat  (e203_outputs_core[i].o_wbck_wdat),
    .o_core_wbck_rdidx (e203_outputs_core[i].o_wbck_rdidx),
    .o_core_wbck_ena   (e203_outputs_core[i].o_wbck_ena),
    .i_core_wbck_wdat  (i_top_wbck_wdat),
    .i_core_wbck_rdidx (i_top_wbck_rdidx),
    .i_core_wbck_ena   (i_top_wbck_ena),
    .i_core_sel             (i_core_sel[i]),
    .i_csr_ena              (i_csr_ena),
    .i_csr_wr_en            (i_csr_wr_en),
    .i_csr_rd_en            (i_csr_rd_en),
    .i_csr_idx              (i_csr_idx),
    .i_wbck_csr_dat         (i_wbck_csr_dat),
    .o_read_csr_dat         (e203_outputs_core[i].o_read_csr_dat),

    .o_csr_ena              (e203_outputs_core[i].csr_ena),
    .o_csr_wr_en            (e203_outputs_core[i].csr_wr_en),
    .o_csr_rd_en            (e203_outputs_core[i].csr_rd_en),
    .o_csr_idx              (e203_outputs_core[i].csr_idx),
    .o_wbck_csr_dat         (e203_outputs_core[i].wbck_csr_dat),

    .i_voted_csr_ena        (i_voted_csr_ena),
    .i_voted_csr_wr_en      (i_voted_csr_wr_en),
    .i_voted_csr_rd_en      (i_voted_csr_rd_en),
    .i_voted_csr_idx        (i_voted_csr_idx),
    .i_voted_wbck_csr_dat   (i_voted_wbck_csr_dat)
  );
`endif
end
assign i_voted_csr_ena      = majority_core_outputs.csr_ena     ;
assign i_voted_csr_wr_en    = majority_core_outputs.csr_wr_en   ;
assign i_voted_csr_rd_en    = majority_core_outputs.csr_rd_en   ;
assign i_voted_csr_idx      = majority_core_outputs.csr_idx     ;
assign i_voted_wbck_csr_dat = majority_core_outputs.wbck_csr_dat;

assign inspect_pc  = majority_core_outputs.inspect_pc;
assign tcm_cgstop  = majority_core_outputs.tcm_cgstop;
assign core_cgstop = majority_core_outputs.core_cgstop;
assign tm_stop     = majority_core_outputs.tm_stop;

assign core_ifu_active = majority_core_outputs.ifu_active | hmr_core_rst;

assign core_exu_active = majority_core_outputs.exu_active | (|i_core_sel);
assign core_lsu_active = majority_core_outputs.lsu_active | hmr_core_rst;
assign core_biu_active = majority_core_outputs.biu_active | hmr_core_rst;
assign core_wfi       = majority_core_outputs.core_wfi      ;
assign cmt_dpc        = majority_core_outputs.cmt_dpc       ;
assign cmt_dpc_ena    = majority_core_outputs.cmt_dpc_ena    ;
assign cmt_dcause     = majority_core_outputs.cmt_dcause     ;
assign cmt_dcause_ena = majority_core_outputs.cmt_dcause_ena ;
assign wr_dcsr_ena      = majority_core_outputs.wr_dcsr_ena     ;
assign wr_dpc_ena       = majority_core_outputs.wr_dpc_ena      ;
assign wr_dscratch_ena  = majority_core_outputs.wr_dscratch_ena ;
assign wr_csr_nxt       = majority_core_outputs.wr_csr_nxt      ;
assign ifu2itcm_icb_cmd_valid = majority_core_outputs.ifu2itcm_icb_cmd_valid & ~safety_isolate;
assign ifu2itcm_icb_cmd_addr  = majority_core_outputs.ifu2itcm_icb_cmd_addr ;
assign ifu2itcm_icb_rsp_ready  = majority_core_outputs.ifu2itcm_icb_rsp_ready;

assign lsu2itcm_icb_cmd_valid = majority_core_outputs.lsu2itcm_icb_cmd_valid & ~safety_isolate;
assign lsu2itcm_icb_cmd_addr  = majority_core_outputs.lsu2itcm_icb_cmd_addr ;
assign lsu2itcm_icb_cmd_read  = majority_core_outputs.lsu2itcm_icb_cmd_read ;
assign lsu2itcm_icb_cmd_wdata = majority_core_outputs.lsu2itcm_icb_cmd_wdata;
assign lsu2itcm_icb_cmd_wmask = majority_core_outputs.lsu2itcm_icb_cmd_wmask;
assign lsu2itcm_icb_cmd_lock  = majority_core_outputs.lsu2itcm_icb_cmd_lock ;
assign lsu2itcm_icb_cmd_excl  = majority_core_outputs.lsu2itcm_icb_cmd_excl ;
assign lsu2itcm_icb_cmd_size  = majority_core_outputs.lsu2itcm_icb_cmd_size ;
assign lsu2itcm_icb_rsp_ready  = majority_core_outputs.lsu2itcm_icb_rsp_ready;

assign lsu2dtcm_icb_cmd_valid = majority_core_outputs.lsu2dtcm_icb_cmd_valid & ~safety_isolate;
assign lsu2dtcm_icb_cmd_addr  = majority_core_outputs.lsu2dtcm_icb_cmd_addr ;
assign lsu2dtcm_icb_cmd_read  = majority_core_outputs.lsu2dtcm_icb_cmd_read ;
assign lsu2dtcm_icb_cmd_wdata = majority_core_outputs.lsu2dtcm_icb_cmd_wdata;
assign lsu2dtcm_icb_cmd_wmask = majority_core_outputs.lsu2dtcm_icb_cmd_wmask;
assign lsu2dtcm_icb_cmd_lock  = majority_core_outputs.lsu2dtcm_icb_cmd_lock ;
assign lsu2dtcm_icb_cmd_excl  = majority_core_outputs.lsu2dtcm_icb_cmd_excl ;
assign lsu2dtcm_icb_cmd_size  = majority_core_outputs.lsu2dtcm_icb_cmd_size ;
assign lsu2dtcm_icb_rsp_ready  = majority_core_outputs.lsu2dtcm_icb_rsp_ready;

assign ppi_icb_cmd_valid = majority_core_outputs.ppi_icb_cmd_valid & ~safety_isolate;
assign ppi_icb_cmd_addr  = majority_core_outputs.ppi_icb_cmd_addr ;
assign ppi_icb_cmd_read  = majority_core_outputs.ppi_icb_cmd_read ;
assign ppi_icb_cmd_wdata = majority_core_outputs.ppi_icb_cmd_wdata;
assign ppi_icb_cmd_wmask = majority_core_outputs.ppi_icb_cmd_wmask;
assign ppi_icb_cmd_lock  = majority_core_outputs.ppi_icb_cmd_lock ;
assign ppi_icb_cmd_excl  = majority_core_outputs.ppi_icb_cmd_excl ;
assign ppi_icb_cmd_size  = majority_core_outputs.ppi_icb_cmd_size ;
assign ppi_icb_rsp_ready  = majority_core_outputs.ppi_icb_rsp_ready;

assign plic_icb_cmd_valid  = majority_core_outputs.plic_icb_cmd_valid & ~safety_isolate;
assign plic_icb_cmd_addr   = majority_core_outputs.plic_icb_cmd_addr ;
assign plic_icb_cmd_read   = majority_core_outputs.plic_icb_cmd_read ;
assign plic_icb_cmd_wdata  = majority_core_outputs.plic_icb_cmd_wdata;
assign plic_icb_cmd_wmask  = majority_core_outputs.plic_icb_cmd_wmask;
assign plic_icb_cmd_lock   = majority_core_outputs.plic_icb_cmd_lock ;
assign plic_icb_cmd_excl   = majority_core_outputs.plic_icb_cmd_excl ;
assign plic_icb_cmd_size   = majority_core_outputs.plic_icb_cmd_size ;
assign plic_icb_rsp_ready  = majority_core_outputs.plic_icb_rsp_ready;

assign clint_icb_cmd_valid  = majority_core_outputs.clint_icb_cmd_valid & ~safety_isolate;
assign clint_icb_cmd_addr   = majority_core_outputs.clint_icb_cmd_addr ;
assign clint_icb_cmd_read   = majority_core_outputs.clint_icb_cmd_read ;
assign clint_icb_cmd_wdata  = majority_core_outputs.clint_icb_cmd_wdata;
assign clint_icb_cmd_wmask  = majority_core_outputs.clint_icb_cmd_wmask;
assign clint_icb_cmd_lock   = majority_core_outputs.clint_icb_cmd_lock ;
assign clint_icb_cmd_excl   = majority_core_outputs.clint_icb_cmd_excl ;
assign clint_icb_cmd_size   = majority_core_outputs.clint_icb_cmd_size ;
assign clint_icb_rsp_ready  = majority_core_outputs.clint_icb_rsp_ready;

assign fio_icb_cmd_valid  = majority_core_outputs.fio_icb_cmd_valid & ~safety_isolate;
assign fio_icb_cmd_addr   = majority_core_outputs.fio_icb_cmd_addr ;
assign fio_icb_cmd_read   = majority_core_outputs.fio_icb_cmd_read ;
assign fio_icb_cmd_wdata  = majority_core_outputs.fio_icb_cmd_wdata;
assign fio_icb_cmd_wmask  = majority_core_outputs.fio_icb_cmd_wmask;
assign fio_icb_cmd_lock   = majority_core_outputs.fio_icb_cmd_lock ;
assign fio_icb_cmd_excl   = majority_core_outputs.fio_icb_cmd_excl ;
assign fio_icb_cmd_size   = majority_core_outputs.fio_icb_cmd_size ;
assign fio_icb_rsp_ready  = majority_core_outputs.fio_icb_rsp_ready;

assign mem_icb_cmd_valid  = majority_core_outputs.mem_icb_cmd_valid & ~safety_isolate;
assign mem_icb_cmd_addr   = majority_core_outputs.mem_icb_cmd_addr ;
assign mem_icb_cmd_read   = majority_core_outputs.mem_icb_cmd_read ;
assign mem_icb_cmd_wdata  = majority_core_outputs.mem_icb_cmd_wdata;
assign mem_icb_cmd_wmask  = majority_core_outputs.mem_icb_cmd_wmask;
assign mem_icb_cmd_lock   = majority_core_outputs.mem_icb_cmd_lock ;
assign mem_icb_cmd_excl   = majority_core_outputs.mem_icb_cmd_excl ;
assign mem_icb_cmd_size   = majority_core_outputs.mem_icb_cmd_size ;
assign mem_icb_cmd_burst  = majority_core_outputs.mem_icb_cmd_burst;
assign mem_icb_cmd_beat   = majority_core_outputs.mem_icb_cmd_beat ;
assign mem_icb_rsp_ready  = majority_core_outputs.mem_icb_rsp_ready;

wire [2:0]                        itcm_err_ev;
wire [2:0]                        dtcm_err_ev;
wire                              tcm_ctrl_err_ev;
wire                              itcm_scrub_hit;
wire [`E203_ITCM_ADDR_WIDTH-1:0]  itcm_err_addr;
wire [`E203_DTCM_ADDR_WIDTH-1:0]  dtcm_err_addr;
wire                              scrub_rsp;

wire [2:0]                        dtcm_resync;
wire                              dtcm_hold;
wire                              dtcm_resync_ev;
wire                              itcm_resync;
wire                              itcm_hold;
wire                              itcm_resync_ev;
wire                              scrub_pass_ev;
wire                              scrub_en;
wire [15:0]                       scrub_interval;

wire        triple_icb_cmd_valid;
wire [31:0] triple_icb_cmd_addr;
wire        triple_icb_cmd_read;
wire [31:0] triple_icb_cmd_wdata;
wire [3:0]  triple_icb_cmd_wmask;
wire        triple_icb_rsp_ready;

triple_unit u_triple_unit (
    .o_pc_ena(HMR_pc_ena),
    .o_hmr_drain(hmr_drain),
    .o_core_rst(hmr_core_rst),
    .o_pc_shadow(HMR_pc),
    .HMR_apb_paddr(HMR_apb_paddr),
    .HMR_apb_pwrite(HMR_apb_pwrite),
    .HMR_apb_pselx(HMR_apb_pselx),
    .HMR_apb_penable(HMR_apb_penable),
    .HMR_apb_pwdata(HMR_apb_pwdata),
    .HMR_apb_prdata(HMR_apb_prdata),
    .o_hmr_irq(hmr_irq),
    .i_hmr_claim(hmr_claim),
    .o_hmr_irq_retract(hmr_irq_retract),

    .i_itcm_err_ev   (itcm_err_ev),
    .i_dtcm_err_ev   (dtcm_err_ev),
    .i_tcm_ctrl_err_ev(tcm_ctrl_err_ev),
    .i_itcm_scrub_hit(itcm_scrub_hit),
    .i_itcm_err_addr (itcm_err_addr),
    .i_dtcm_err_addr (dtcm_err_addr),
    .i_scrub_pass_ev (scrub_pass_ev),
    .i_dtcm_resync_ev(dtcm_resync_ev | itcm_resync_ev),
    .o_scrub_en      (scrub_en),
    .o_scrub_interval(scrub_interval),
    .o_hmr_mem_irq   (hmr_mem_irq),
    .safety_pair_diff(safety_pair_diff),
    .safety_compare_valid(safety_compare_valid),
    .safety_recover_done(safety_recover_done),
    .i_core0_outputs_core  (e203_outputs_core[0]),
    .i_core1_outputs_core  (e203_outputs_core[1]),
    .i_core2_outputs_core  (e203_outputs_core[2]),
    .o_majority_output     (majority_core_outputs),
    .i_core_sel     (i_core_sel),
    .i_csr_ena      (i_csr_ena),
    .i_csr_wr_en    (i_csr_wr_en),
    .i_csr_rd_en    (i_csr_rd_en),
    .i_csr_idx      (i_csr_idx),
    .i_wbck_csr_dat (i_wbck_csr_dat),
    .o_read_csr_dat (o_read_csr_dat),

    .clk(clk_aon),
    .rst_n(rst_dtcm),

    .enable(1'b1),
    .icb_rd_addr(32'h3000),
    .csr_idx(12'b11),

    .busy(),
    .done(),
    .error(),

    .lsu2dtcm_icb_cmd_valid((triple_icb_cmd_valid)
`ifdef TMRO_BOARD_FI
 && !lab_tcm_pause
`endif
),
    .lsu2dtcm_icb_cmd_ready(),
    .lsu2dtcm_icb_cmd_addr(triple_icb_cmd_addr),
    .lsu2dtcm_icb_cmd_read(triple_icb_cmd_read),
    .lsu2dtcm_icb_cmd_wdata(triple_icb_cmd_wdata),
    .lsu2dtcm_icb_cmd_wmask(triple_icb_cmd_wmask),
    .lsu2dtcm_icb_cmd_lock(),
    .lsu2dtcm_icb_cmd_excl(),
    .lsu2dtcm_icb_cmd_size(),

    .lsu2dtcm_icb_rsp_valid(lsu2dtcm_icb_rsp_valid),
    .lsu2dtcm_icb_rsp_ready(triple_icb_rsp_ready),
    .lsu2dtcm_icb_rsp_err(lsu2dtcm_icb_rsp_err),
    .lsu2dtcm_icb_rsp_excl_ok(),
    .lsu2dtcm_icb_rsp_rdata(lsu2dtcm_icb_rsp_rdata),
    .o_rf_we(i_top_wbck_ena),
    .o_rf_wdata(i_top_wbck_wdat),
    .o_rf_waddr(i_top_wbck_rdidx),

    .o_csr_we(),
    .o_csr_waddr(),
    .o_csr_wdata()
);
  wire        mux_lsu2dtcm_icb_cmd_valid;
  wire        mux_lsu2dtcm_icb_cmd_ready;
  wire [31:0] mux_lsu2dtcm_icb_cmd_addr;
  wire        mux_lsu2dtcm_icb_cmd_read;
  wire [31:0] mux_lsu2dtcm_icb_cmd_wdata;
  wire [3:0]  mux_lsu2dtcm_icb_cmd_wmask;
  wire        mux_lsu2dtcm_icb_cmd_lock ;
  wire        mux_lsu2dtcm_icb_cmd_excl ;
  wire [1:0]  mux_lsu2dtcm_icb_cmd_size ;
  wire        mux_lsu2dtcm_icb_rsp_valid ;
  wire        mux_lsu2dtcm_icb_rsp_ready ;
  wire        mux_lsu2dtcm_icb_rsp_err ;
  wire        mux_lsu2dtcm_icb_rsp_excl_ok ;
  wire [31:0] mux_lsu2dtcm_icb_rsp_rdata ;

  wire        triple_icb_cmd_ready;
  wire        triple_icb_cmd_lock ;
  wire        triple_icb_cmd_excl ;
  wire [1:0]  triple_icb_cmd_size ;
  wire        triple_icb_rsp_valid ;
  wire        triple_icb_rsp_err ;
  wire        triple_icb_rsp_excl_ok ;
  wire [31:0] triple_icb_rsp_rdata ;
  wire        enable ;

  wire [2:0]                         c_ifu2itcm_icb_cmd_ready;
  wire [2:0]                         c_ifu2itcm_icb_rsp_valid;
  wire [2:0]                         c_ifu2itcm_icb_rsp_err;
  wire [3*`E203_ITCM_DATA_WIDTH-1:0] c_ifu2itcm_icb_rsp_rdata;
  wire [2:0]                         c_ifu2itcm_holdup;
  wire [2:0]                         c_lsu2itcm_icb_cmd_ready;
  wire [2:0]                         c_lsu2itcm_icb_rsp_valid;
  wire [2:0]                         c_lsu2itcm_icb_rsp_err;
  wire [3*`E203_XLEN-1:0]            c_lsu2itcm_icb_rsp_rdata;
  wire [2:0]                         c_ext2itcm_icb_cmd_ready;
  wire [2:0]                         c_ext2itcm_icb_rsp_valid;
  wire [2:0]                         c_ext2itcm_icb_rsp_err;
  wire [3*`E203_XLEN-1:0]            c_ext2itcm_icb_rsp_rdata;

  wire [2:0]                         c_lsu2dtcm_icb_cmd_ready;
  wire [2:0]                         c_lsu2dtcm_icb_rsp_valid;
  wire [2:0]                         c_lsu2dtcm_icb_rsp_err;
  wire [3*`E203_XLEN-1:0]            c_lsu2dtcm_icb_rsp_rdata;
  wire [2:0]                         c_ext2dtcm_icb_cmd_ready;
  wire [2:0]                         c_ext2dtcm_icb_rsp_valid;
  wire [2:0]                         c_ext2dtcm_icb_rsp_err;
  wire [3*`E203_XLEN-1:0]            c_ext2dtcm_icb_rsp_rdata;


  wire                               scr_itcm_cmd_valid;
  wire                               scr_itcm_cmd_ready;
  wire [`E203_ITCM_ADDR_WIDTH-1:0]   scr_itcm_cmd_addr;
  wire                               scr_itcm_cmd_read;
  wire [`E203_XLEN-1:0]              scr_itcm_cmd_wdata;
  wire [`E203_XLEN/8-1:0]            scr_itcm_cmd_wmask;
  wire                               scr_itcm_rsp_valid;
  wire                               scr_itcm_rsp_ready;
  wire                               scr_itcm_rsp_err;
  wire [`E203_XLEN-1:0]              scr_itcm_rsp_rdata;

  tcm_scrubber #(
    .AW (`E203_ITCM_ADDR_WIDTH)
  ) u_itcm_scrubber (
    .clk          (clk_aon),
    .rst_n        (rst_dtcm),
    .scrub_en     (scrub_en
`ifdef TMRO_BOARD_FI
 && !lab_tcm_pause
`endif
),
    .interval     (scrub_interval),
    .x_cmd_valid  (ext2itcm_icb_cmd_valid),
    .x_cmd_ready  (ext2itcm_icb_cmd_ready),
    .x_cmd_addr   (ext2itcm_icb_cmd_addr ),
    .x_cmd_read   (ext2itcm_icb_cmd_read ),
    .x_cmd_wdata  (ext2itcm_icb_cmd_wdata),
    .x_cmd_wmask  (ext2itcm_icb_cmd_wmask),
    .x_rsp_valid  (ext2itcm_icb_rsp_valid),
    .x_rsp_ready  (ext2itcm_icb_rsp_ready),
    .x_rsp_err    (ext2itcm_icb_rsp_err  ),
    .x_rsp_rdata  (ext2itcm_icb_rsp_rdata),
    .m_cmd_valid  (scr_itcm_cmd_valid),
    .m_cmd_ready  (scr_itcm_cmd_ready
`ifdef TMRO_BOARD_FI
 && !lab_tcm_pause
`endif
),
    .m_cmd_addr   (scr_itcm_cmd_addr ),
    .m_cmd_read   (scr_itcm_cmd_read ),
    .m_cmd_wdata  (scr_itcm_cmd_wdata),
    .m_cmd_wmask  (scr_itcm_cmd_wmask),
    .m_rsp_valid  (scr_itcm_rsp_valid),
    .m_rsp_ready  (scr_itcm_rsp_ready),
    .m_rsp_err    (scr_itcm_rsp_err  ),
    .m_rsp_rdata  (scr_itcm_rsp_rdata),
    .scrub_rsp    (scrub_rsp),
    .scrub_pass_ev(scrub_pass_ev)
  );

  for (genvar t = 0; t < 3; t++) begin : gen_tcm
  (* DONT_TOUCH = "true" *)
  e203_itcm_ctrl u_e203_itcm_ctrl(
    .tcm_cgstop   (tcm_cgstop),

    .itcm_active  (c_itcm_active[t]),

    .ifu2itcm_icb_cmd_valid  ((ifu2itcm_icb_cmd_valid & ~itcm_hold)
`ifdef TMRO_BOARD_FI
 && !lab_tcm_pause
`endif
),
    .ifu2itcm_icb_cmd_ready  (c_ifu2itcm_icb_cmd_ready[t]),
    .ifu2itcm_icb_cmd_addr   (ifu2itcm_icb_cmd_addr ),
    .ifu2itcm_icb_cmd_read   (1'b1 ),
    .ifu2itcm_icb_cmd_wdata  ({`E203_ITCM_DATA_WIDTH{1'b0}}),
    .ifu2itcm_icb_cmd_wmask  ({`E203_ITCM_DATA_WIDTH/8{1'b0}}),

    .ifu2itcm_icb_rsp_valid  (c_ifu2itcm_icb_rsp_valid[t]),
    .ifu2itcm_icb_rsp_ready  (ifu2itcm_icb_rsp_ready),
    .ifu2itcm_icb_rsp_err    (c_ifu2itcm_icb_rsp_err[t]),
    .ifu2itcm_icb_rsp_rdata  (c_ifu2itcm_icb_rsp_rdata[t*`E203_ITCM_DATA_WIDTH +: `E203_ITCM_DATA_WIDTH]),

    .ifu2itcm_holdup         (c_ifu2itcm_holdup[t]),

    .lsu2itcm_icb_cmd_valid  ((lsu2itcm_icb_cmd_valid & ~itcm_hold)
`ifdef TMRO_BOARD_FI
 && !lab_tcm_pause
`endif
),
    .lsu2itcm_icb_cmd_ready  (c_lsu2itcm_icb_cmd_ready[t]),
    .lsu2itcm_icb_cmd_addr   (lsu2itcm_icb_cmd_addr ),
    .lsu2itcm_icb_cmd_read   (lsu2itcm_icb_cmd_read ),
    .lsu2itcm_icb_cmd_wdata  (lsu2itcm_icb_cmd_wdata),
    .lsu2itcm_icb_cmd_wmask  (lsu2itcm_icb_cmd_wmask),

    .lsu2itcm_icb_rsp_valid  (c_lsu2itcm_icb_rsp_valid[t]),
    .lsu2itcm_icb_rsp_ready  (lsu2itcm_icb_rsp_ready),
    .lsu2itcm_icb_rsp_err    (c_lsu2itcm_icb_rsp_err[t]),
    .lsu2itcm_icb_rsp_rdata  (c_lsu2itcm_icb_rsp_rdata[t*`E203_XLEN +: `E203_XLEN]),

    .itcm_ram_cs             (itcm_ram_cs[t]),
    .itcm_ram_we             (itcm_ram_we[t]),
    .itcm_ram_addr           (itcm_ram_addr[t*`E203_ITCM_RAM_AW +: `E203_ITCM_RAM_AW]),
    .itcm_ram_wem            (itcm_ram_wem [t*`E203_ITCM_RAM_MW +: `E203_ITCM_RAM_MW]),
    .itcm_ram_din            (itcm_ram_din [t*`E203_ITCM_RAM_DW +: `E203_ITCM_RAM_DW]),
    .itcm_ram_dout           (itcm_ram_dout[t*`E203_ITCM_RAM_DW +: `E203_ITCM_RAM_DW]),
    .clk_itcm_ram            (clk_itcm_ram[t]),

  `ifdef E203_HAS_ITCM_EXTITF
    .ext2itcm_icb_cmd_valid  ((scr_itcm_cmd_valid & ~itcm_hold)
`ifdef TMRO_BOARD_FI
 && !lab_tcm_pause
`endif
),
    .ext2itcm_icb_cmd_ready  (c_ext2itcm_icb_cmd_ready[t]),
    .ext2itcm_icb_cmd_addr   (scr_itcm_cmd_addr ),
    .ext2itcm_icb_cmd_read   (scr_itcm_cmd_read ),
    .ext2itcm_icb_cmd_wdata  (scr_itcm_cmd_wdata),
    .ext2itcm_icb_cmd_wmask  (scr_itcm_cmd_wmask),

    .ext2itcm_icb_rsp_valid  (c_ext2itcm_icb_rsp_valid[t]),
    .ext2itcm_icb_rsp_ready  (scr_itcm_rsp_ready),
    .ext2itcm_icb_rsp_err    (c_ext2itcm_icb_rsp_err[t]),
    .ext2itcm_icb_rsp_rdata  (c_ext2itcm_icb_rsp_rdata[t*`E203_XLEN +: `E203_XLEN]),
  `endif

    .test_mode               (test_mode),
    .clk                     (clk_itcm),
    .rst_n                   (rst_itcm & ~itcm_resync)
  );

  (* DONT_TOUCH = "true" *)
  e203_dtcm_ctrl u_e203_dtcm_ctrl(
    .tcm_cgstop   (tcm_cgstop),

    .dtcm_active  (c_dtcm_active[t]),

    .lsu2dtcm_icb_cmd_valid  ((lsu2dtcm_icb_cmd_valid & ~dtcm_hold)
`ifdef TMRO_BOARD_FI
 && !lab_tcm_pause
`endif
),
    .lsu2dtcm_icb_cmd_ready  (c_lsu2dtcm_icb_cmd_ready[t]),
    .lsu2dtcm_icb_cmd_addr   (lsu2dtcm_icb_cmd_addr ),
    .lsu2dtcm_icb_cmd_read   (lsu2dtcm_icb_cmd_read ),
    .lsu2dtcm_icb_cmd_wdata  (lsu2dtcm_icb_cmd_wdata),
    .lsu2dtcm_icb_cmd_wmask  (lsu2dtcm_icb_cmd_wmask),

    .lsu2dtcm_icb_rsp_valid  (c_lsu2dtcm_icb_rsp_valid[t]),
    .lsu2dtcm_icb_rsp_ready  (lsu2dtcm_icb_rsp_ready),
    .lsu2dtcm_icb_rsp_err    (c_lsu2dtcm_icb_rsp_err[t]),
    .lsu2dtcm_icb_rsp_rdata  (c_lsu2dtcm_icb_rsp_rdata[t*`E203_XLEN +: `E203_XLEN]),

    .dtcm_ram_cs             (dtcm_ram_cs[t]),
    .dtcm_ram_we             (dtcm_ram_we[t]),
    .dtcm_ram_addr           (dtcm_ram_addr[t*`E203_DTCM_RAM_AW +: `E203_DTCM_RAM_AW]),
    .dtcm_ram_wem            (dtcm_ram_wem [t*`E203_DTCM_RAM_MW +: `E203_DTCM_RAM_MW]),
    .dtcm_ram_din            (dtcm_ram_din [t*`E203_DTCM_RAM_DW +: `E203_DTCM_RAM_DW]),
    .dtcm_ram_dout           (dtcm_ram_dout[t*`E203_DTCM_RAM_DW +: `E203_DTCM_RAM_DW]),
    .dtcm_ecc_double         (dtcm_ecc_double[t]),
    .clk_dtcm_ram            (clk_dtcm_ram[t]),

  `ifdef E203_HAS_DTCM_EXTITF
    .ext2dtcm_icb_cmd_valid  ((ext2dtcm_icb_cmd_valid & ~dtcm_hold)
`ifdef TMRO_BOARD_FI
 && !lab_tcm_pause
`endif
),
    .ext2dtcm_icb_cmd_ready  (c_ext2dtcm_icb_cmd_ready[t]),
    .ext2dtcm_icb_cmd_addr   (ext2dtcm_icb_cmd_addr ),
    .ext2dtcm_icb_cmd_read   (ext2dtcm_icb_cmd_read ),
    .ext2dtcm_icb_cmd_wdata  (ext2dtcm_icb_cmd_wdata),
    .ext2dtcm_icb_cmd_wmask  (ext2dtcm_icb_cmd_wmask),

    .ext2dtcm_icb_rsp_valid  (c_ext2dtcm_icb_rsp_valid[t]),
    .ext2dtcm_icb_rsp_ready  (ext2dtcm_icb_rsp_ready),
    .ext2dtcm_icb_rsp_err    (c_ext2dtcm_icb_rsp_err[t]),
    .ext2dtcm_icb_rsp_rdata  (c_ext2dtcm_icb_rsp_rdata[t*`E203_XLEN +: `E203_XLEN]),
  `endif

    .test_mode               (test_mode),
    .clk                     (clk_dtcm),
    .rst_n                   (rst_dtcm & ~dtcm_resync[t])
  );
  end

  tcm_voter #(
    .IAW (`E203_ITCM_ADDR_WIDTH),
    .IDW (`E203_ITCM_DATA_WIDTH),
    .DAW (`E203_DTCM_ADDR_WIDTH)
  ) u_tcm_voter (
    .clk                  (clk_aon),
    .rst_n                (rst_dtcm),

    .ifu2itcm_cmd_valid   (ifu2itcm_icb_cmd_valid),
    .ifu2itcm_cmd_addr    (ifu2itcm_icb_cmd_addr ),
    .ifu2itcm_rsp_ready   (ifu2itcm_icb_rsp_ready),
    .lsu2itcm_cmd_valid   (lsu2itcm_icb_cmd_valid),
    .lsu2itcm_cmd_addr    (lsu2itcm_icb_cmd_addr ),
    .lsu2itcm_cmd_read    (lsu2itcm_icb_cmd_read ),
    .lsu2itcm_rsp_ready   (lsu2itcm_icb_rsp_ready),
    .ext2itcm_cmd_valid   (scr_itcm_cmd_valid),
    .ext2itcm_cmd_addr    (scr_itcm_cmd_addr ),
    .ext2itcm_cmd_read    (scr_itcm_cmd_read ),
    .ext2itcm_rsp_ready   (scr_itcm_rsp_ready),
    .lsu2dtcm_cmd_valid   (lsu2dtcm_icb_cmd_valid),
    .lsu2dtcm_cmd_addr    (lsu2dtcm_icb_cmd_addr ),
    .lsu2dtcm_cmd_read    (lsu2dtcm_icb_cmd_read ),
    .lsu2dtcm_rsp_ready   (lsu2dtcm_icb_rsp_ready),
    .ext2dtcm_cmd_valid   (ext2dtcm_icb_cmd_valid),
    .ext2dtcm_cmd_addr    (ext2dtcm_icb_cmd_addr ),
    .ext2dtcm_cmd_read    (ext2dtcm_icb_cmd_read ),
    .ext2dtcm_rsp_ready   (ext2dtcm_icb_rsp_ready),

    .c_ifu2itcm_cmd_ready (c_ifu2itcm_icb_cmd_ready
`ifdef TMRO_BOARD_FI
 & {3{!lab_tcm_pause}}
`endif
),
    .c_ifu2itcm_rsp_valid (c_ifu2itcm_icb_rsp_valid),
    .c_ifu2itcm_rsp_err   (c_ifu2itcm_icb_rsp_err  ),
    .c_ifu2itcm_rsp_rdata (c_ifu2itcm_icb_rsp_rdata),
    .c_ifu2itcm_holdup    (c_ifu2itcm_holdup       ),
    .c_lsu2itcm_cmd_ready (c_lsu2itcm_icb_cmd_ready
`ifdef TMRO_BOARD_FI
 & {3{!lab_tcm_pause}}
`endif
),
    .c_lsu2itcm_rsp_valid (c_lsu2itcm_icb_rsp_valid),
    .c_lsu2itcm_rsp_err   (c_lsu2itcm_icb_rsp_err  ),
    .c_lsu2itcm_rsp_rdata (c_lsu2itcm_icb_rsp_rdata),
    .c_ext2itcm_cmd_ready (c_ext2itcm_icb_cmd_ready
`ifdef TMRO_BOARD_FI
 & {3{!lab_tcm_pause}}
`endif
),
    .c_ext2itcm_rsp_valid (c_ext2itcm_icb_rsp_valid),
    .c_ext2itcm_rsp_err   (c_ext2itcm_icb_rsp_err  ),
    .c_ext2itcm_rsp_rdata (c_ext2itcm_icb_rsp_rdata),
    .c_itcm_active        (c_itcm_active           ),

    .c_lsu2dtcm_cmd_ready (c_lsu2dtcm_icb_cmd_ready
`ifdef TMRO_BOARD_FI
 & {3{!lab_tcm_pause}}
`endif
),
    .c_lsu2dtcm_rsp_valid (c_lsu2dtcm_icb_rsp_valid),
    .c_lsu2dtcm_rsp_err   (c_lsu2dtcm_icb_rsp_err  ),
    .c_lsu2dtcm_rsp_rdata (c_lsu2dtcm_icb_rsp_rdata),
    .dtcm_ecc_single      (dtcm_ecc_single),
    .dtcm_ecc_double      (dtcm_ecc_double),
    .c_ext2dtcm_cmd_ready (c_ext2dtcm_icb_cmd_ready
`ifdef TMRO_BOARD_FI
 & {3{!lab_tcm_pause}}
`endif
),
    .c_ext2dtcm_rsp_valid (c_ext2dtcm_icb_rsp_valid),
    .c_ext2dtcm_rsp_err   (c_ext2dtcm_icb_rsp_err  ),
    .c_ext2dtcm_rsp_rdata (c_ext2dtcm_icb_rsp_rdata),
    .c_dtcm_active        (c_dtcm_active           ),

    .ifu2itcm_cmd_ready   (ifu2itcm_icb_cmd_ready),
    .ifu2itcm_rsp_valid   (ifu2itcm_icb_rsp_valid),
    .ifu2itcm_rsp_err     (ifu2itcm_icb_rsp_err  ),
    .ifu2itcm_rsp_rdata   (ifu2itcm_icb_rsp_rdata),
    .ifu2itcm_holdup      (ifu2itcm_holdup       ),
    .lsu2itcm_cmd_ready   (lsu2itcm_icb_cmd_ready),
    .lsu2itcm_rsp_valid   (lsu2itcm_icb_rsp_valid),
    .lsu2itcm_rsp_err     (lsu2itcm_icb_rsp_err  ),
    .lsu2itcm_rsp_rdata   (lsu2itcm_icb_rsp_rdata),
    .ext2itcm_cmd_ready   (scr_itcm_cmd_ready),
    .ext2itcm_rsp_valid   (scr_itcm_rsp_valid),
    .ext2itcm_rsp_err     (scr_itcm_rsp_err  ),
    .ext2itcm_rsp_rdata   (scr_itcm_rsp_rdata),
    .itcm_active          (itcm_active),
    .lsu2dtcm_cmd_ready   (lsu2dtcm_icb_cmd_ready),
    .lsu2dtcm_rsp_valid   (lsu2dtcm_icb_rsp_valid),
    .lsu2dtcm_rsp_err     (lsu2dtcm_icb_rsp_err  ),
    .lsu2dtcm_rsp_rdata   (lsu2dtcm_icb_rsp_rdata),
    .ext2dtcm_cmd_ready   (ext2dtcm_icb_cmd_ready),
    .ext2dtcm_rsp_valid   (ext2dtcm_icb_rsp_valid),
    .ext2dtcm_rsp_err     (ext2dtcm_icb_rsp_err  ),
    .ext2dtcm_rsp_rdata   (ext2dtcm_icb_rsp_rdata),
    .dtcm_active          (dtcm_active),

    .itcm_err_ev          (itcm_err_ev),
    .dtcm_err_ev          (dtcm_err_ev),
    .tcm_ctrl_err_ev      (tcm_ctrl_err_ev),
    .scrub_rsp            (scrub_rsp),
    .itcm_scrub_hit       (itcm_scrub_hit),
    .itcm_err_addr        (itcm_err_addr),
    .dtcm_err_addr        (dtcm_err_addr),
    .dtcm_resync          (dtcm_resync),
    .dtcm_hold            (dtcm_hold),
    .dtcm_resync_ev       (dtcm_resync_ev),
    .itcm_resync          (itcm_resync),
    .itcm_hold            (itcm_hold),
    .itcm_resync_ev       (itcm_resync_ev)
  );

  assign inspect_dbg_irq       = dbg_irq_a;
  assign inspect_mem_cmd_valid = mem_icb_cmd_valid;
  assign inspect_mem_cmd_ready = mem_icb_cmd_ready;
  assign inspect_mem_rsp_valid = mem_icb_rsp_valid;
  assign inspect_mem_rsp_ready = mem_icb_rsp_ready;
  assign inspect_core_clk   = clk;
  assign core_csr_clk       = clk_core_exu;

endmodule
