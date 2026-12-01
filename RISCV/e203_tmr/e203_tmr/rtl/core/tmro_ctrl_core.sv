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
// TMR-oriented control core V1, derived from the modified E203 in this repo.
// Apache-2.0 attribution above is retained. Execution subunits are inherited;
// the architectural/recovery boundary below is the V1 hardware contract.

`include "e203_defines.v"

module tmro_ctrl_core(
`include "tmro_fi_core_ports.vh"
  output[`E203_PC_SIZE-1:0] inspect_pc,

  `ifdef E203_HAS_CSR_NICE
  output         nice_csr_valid,
  input          nice_csr_ready,
  output  [31:0] nice_csr_addr,
  output         nice_csr_wr,
  output  [31:0] nice_csr_wdata,
  input   [31:0] nice_csr_rdata,
  `endif
  output core_wfi,
  output tm_stop,
  output core_cgstop,
  output tcm_cgstop,

  input  [`E203_PC_SIZE-1:0] pc_rtvec,

  input  [`E203_HART_ID_W-1:0] core_mhartid,
  input  dbg_irq_r,
  input  [`E203_LIRQ_NUM-1:0] lcl_irq_r,
  input  [`E203_EVT_NUM-1:0] evt_r,
  input  ext_irq_r,
  input  sft_irq_r,
  input  tmr_irq_r,

  output  wr_dcsr_ena    ,
  output  wr_dpc_ena     ,
  output  wr_dscratch_ena,

  output  [32-1:0] wr_csr_nxt    ,

  input  [32-1:0] dcsr_r    ,
  input  [`E203_PC_SIZE-1:0] dpc_r     ,
  input  [32-1:0] dscratch_r,

  output  [`E203_PC_SIZE-1:0] cmt_dpc,
  output  cmt_dpc_ena,
  output  [3-1:0] cmt_dcause,
  output  cmt_dcause_ena,

  input  dbg_mode,
  input  dbg_halt_r,
  input  dbg_step_r,
  input  dbg_ebreakm_r,
  input  dbg_stopcycle,

  `ifdef E203_HAS_ITCM

  input [`E203_ADDR_SIZE-1:0] itcm_region_indic,
  input  ifu2itcm_holdup,

  output ifu2itcm_icb_cmd_valid,
  input  ifu2itcm_icb_cmd_ready,

  output [`E203_ITCM_ADDR_WIDTH-1:0]   ifu2itcm_icb_cmd_addr,

  input  ifu2itcm_icb_rsp_valid,
  output ifu2itcm_icb_rsp_ready,
  input  ifu2itcm_icb_rsp_err,

  input  [`E203_ITCM_DATA_WIDTH-1:0] ifu2itcm_icb_rsp_rdata,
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
  input                          mem_icb_rsp_excl_ok  ,
  input  [`E203_XLEN-1:0]        mem_icb_rsp_rdata,
  `endif

  `ifdef E203_HAS_ITCM

  output                         lsu2itcm_icb_cmd_valid,
  input                          lsu2itcm_icb_cmd_ready,
  output [`E203_ITCM_ADDR_WIDTH-1:0]   lsu2itcm_icb_cmd_addr,
  output                         lsu2itcm_icb_cmd_read,
  output [`E203_XLEN-1:0]        lsu2itcm_icb_cmd_wdata,
  output [`E203_XLEN/8-1:0]      lsu2itcm_icb_cmd_wmask,
  output                         lsu2itcm_icb_cmd_lock,
  output                         lsu2itcm_icb_cmd_excl,
  output [1:0]                   lsu2itcm_icb_cmd_size,

  input                          lsu2itcm_icb_rsp_valid,
  output                         lsu2itcm_icb_rsp_ready,
  input                          lsu2itcm_icb_rsp_err  ,
  input                          lsu2itcm_icb_rsp_excl_ok  ,
  input  [`E203_XLEN-1:0]        lsu2itcm_icb_rsp_rdata,
  `endif

    `ifdef E203_HAS_DTCM
  input [`E203_ADDR_SIZE-1:0] dtcm_region_indic,

  output                         lsu2dtcm_icb_cmd_valid,
  input                          lsu2dtcm_icb_cmd_ready,
  output [`E203_DTCM_ADDR_WIDTH-1:0]   lsu2dtcm_icb_cmd_addr,
  output                         lsu2dtcm_icb_cmd_read,
  output [`E203_XLEN-1:0]        lsu2dtcm_icb_cmd_wdata,
  output [`E203_XLEN/8-1:0]      lsu2dtcm_icb_cmd_wmask,
  output                         lsu2dtcm_icb_cmd_lock,
  output                         lsu2dtcm_icb_cmd_excl,
  output [1:0]                   lsu2dtcm_icb_cmd_size,

  input                          lsu2dtcm_icb_rsp_valid,
  output                         lsu2dtcm_icb_rsp_ready,
  input                          lsu2dtcm_icb_rsp_err  ,
  input                          lsu2dtcm_icb_rsp_excl_ok,
  input  [`E203_XLEN-1:0]        lsu2dtcm_icb_rsp_rdata,
  `endif

  `ifdef E203_HAS_NICE
  input nice_mem_holdup  ,

  output nice_req_valid  ,
  input  nice_req_ready  ,
  output [`E203_XLEN-1:0] nice_req_inst  ,
  output [`E203_XLEN-1:0] nice_req_rs1   ,
  output [`E203_XLEN-1:0] nice_req_rs2   ,

  input                   nice_rsp_multicyc_valid ,
  output                  nice_rsp_multicyc_ready ,
  input  [`E203_XLEN-1:0] nice_rsp_multicyc_dat   ,
  input                   nice_rsp_multicyc_err,

  input                   nice_icb_cmd_valid  ,
  output                  nice_icb_cmd_ready  ,
  input [`E203_XLEN-1:0]  nice_icb_cmd_addr   ,
  input                   nice_icb_cmd_read   ,
  input [`E203_XLEN-1:0]  nice_icb_cmd_wdata  ,
  input [1:0]             nice_icb_cmd_size   ,

  output                  nice_icb_rsp_valid  ,
  input                   nice_icb_rsp_ready  ,
  output [`E203_XLEN-1:0] nice_icb_rsp_rdata  ,
  output                  nice_icb_rsp_err    ,
  `endif

  output exu_active,
  output ifu_active,
  output lsu_active,
  output biu_active,

  input  clk_core_ifu,
  input  clk_core_exu,
  input  clk_core_lsu,
  input  clk_core_biu,
  input  clk_aon,

  input test_mode,
  input  rst_n,

  input tmro_core_pkg::recovery_cmd_t recovery_i,
  input tmro_core_pkg::csr_channel_t voted_csr_i,
  output wire tmro_core_pkg::observation_t observation_o
  );

  wire [31:0] o_core_wbck_wdat;
  wire [4:0] o_core_wbck_rdidx;
  wire o_core_wbck_ena;
  wire [31:0] i_core_wbck_wdat;
  wire [4:0] i_core_wbck_rdidx;
  wire i_core_wbck_ena;
  wire i_core_sel;
  wire i_csr_ena;
  wire i_csr_wr_en;
  wire i_csr_rd_en;
  wire [11:0] i_csr_idx;
  wire [31:0] i_wbck_csr_dat;
  wire [31:0] o_read_csr_dat;
  wire o_csr_ena;
  wire o_csr_wr_en;
  wire o_csr_rd_en;
  wire [11:0] o_csr_idx;
  wire [31:0] o_wbck_csr_dat;
  wire i_voted_csr_ena;
  wire i_voted_csr_wr_en;
  wire i_voted_csr_rd_en;
  wire [11:0] i_voted_csr_idx;
  wire [31:0] i_voted_wbck_csr_dat;
  wire HMR_pc_ena;
  wire [`E203_PC_SIZE-1:0] HMR_pc;
  wire i_hmr_drain;
  wire o_hmr_quiet;
  wire [`E203_PC_SIZE-1:0] o_hmr_resume_pc;
  wire [`E203_ADDR_SIZE-1:0] o_cmt_badaddr;
  wire o_cmt_badaddr_ena;
  wire [`E203_PC_SIZE-1:0] o_cmt_epc;
  wire o_cmt_epc_ena;
  wire [`E203_XLEN-1:0] o_cmt_cause;
  wire o_cmt_cause_ena;
  wire o_cmt_instret_ena;
  wire o_cmt_status_ena;
  wire o_cmt_mret_ena;
  assign i_core_wbck_wdat = recovery_i.rf_data;
  assign i_core_wbck_rdidx = recovery_i.rf_address;
  assign i_core_wbck_ena = recovery_i.rf_write;
  assign i_core_sel = recovery_i.select_restore;
  assign i_csr_ena = recovery_i.csr.enable;
  assign i_csr_wr_en = recovery_i.csr.write;
  assign i_csr_rd_en = recovery_i.csr.read;
  assign i_csr_idx = recovery_i.csr.address;
  assign i_wbck_csr_dat = recovery_i.csr.data;
  assign i_voted_csr_ena = voted_csr_i.enable;
  assign i_voted_csr_wr_en = voted_csr_i.write;
  assign i_voted_csr_rd_en = voted_csr_i.read;
  assign i_voted_csr_idx = voted_csr_i.address;
  assign i_voted_wbck_csr_dat = voted_csr_i.data;
  assign HMR_pc_ena = recovery_i.resume;
  assign HMR_pc = recovery_i.resume_pc;
  assign i_hmr_drain = recovery_i.quiesce;
  assign observation_o.rf_write = o_core_wbck_ena;
  assign observation_o.rf_address = o_core_wbck_rdidx;
  assign observation_o.rf_data = o_core_wbck_wdat;
  assign observation_o.csr.enable = o_csr_ena;
  assign observation_o.csr.write = o_csr_wr_en;
  assign observation_o.csr.read = o_csr_rd_en;
  assign observation_o.csr.address = o_csr_idx;
  assign observation_o.csr.data = o_wbck_csr_dat;
  assign observation_o.csr_read_data = o_read_csr_dat;
  assign observation_o.quiet = o_hmr_quiet;
  assign observation_o.resume_pc = o_hmr_resume_pc;
  assign observation_o.trap_address = o_cmt_badaddr;
  assign observation_o.trap_address_write = o_cmt_badaddr_ena;
  assign observation_o.trap_epc = o_cmt_epc;
  assign observation_o.trap_epc_write = o_cmt_epc_ena;
  assign observation_o.trap_cause = o_cmt_cause;
  assign observation_o.trap_cause_write = o_cmt_cause_ena;
  assign observation_o.instret = o_cmt_instret_ena;
  assign observation_o.trap_status_write = o_cmt_status_ena;
  assign observation_o.mret = o_cmt_mret_ena;
  assign observation_o.restore_rf_strobe = i_core_sel && i_core_wbck_ena && (i_core_wbck_rdidx != 0);
  assign observation_o.restore_csr_strobe = i_core_sel && i_csr_ena && i_csr_wr_en;
  assign observation_o.resume_strobe = HMR_pc_ena;
`include "e203_core_body.vh"
endmodule
