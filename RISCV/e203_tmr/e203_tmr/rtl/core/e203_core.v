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
// Modified for the TMR E203 (fault-tolerant RISC-V thesis, 2026).

`include "e203_defines.v"

module e203_core(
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

  output [31:0] o_core_wbck_wdat  ,
  output [4:0]  o_core_wbck_rdidx ,
  output        o_core_wbck_ena   ,

  input [31:0]  i_core_wbck_wdat  ,
  input [4:0]   i_core_wbck_rdidx ,
  input         i_core_wbck_ena   ,

  input          i_core_sel     ,
  input          i_csr_ena      ,
  input          i_csr_wr_en    ,
  input          i_csr_rd_en    ,
  input  [11:0]  i_csr_idx      ,
  input  [31:0]  i_wbck_csr_dat ,
  output [31:0]  o_read_csr_dat ,

  output          o_csr_ena      ,
  output          o_csr_wr_en    ,
  output          o_csr_rd_en    ,
  output  [11:0]  o_csr_idx      ,
  output  [31:0]  o_wbck_csr_dat ,

  input          i_voted_csr_ena      ,
  input          i_voted_csr_wr_en    ,
  input          i_voted_csr_rd_en    ,
  input  [11:0]  i_voted_csr_idx      ,
  input  [31:0]  i_voted_wbck_csr_dat ,
  input  HMR_pc_ena,
  input  [`E203_PC_SIZE-1:0] HMR_pc,

  input  i_hmr_drain,
  output o_hmr_quiet,
  output [`E203_PC_SIZE-1:0] o_hmr_resume_pc,

  output [`E203_ADDR_SIZE-1:0] o_cmt_badaddr,
  output o_cmt_badaddr_ena,
  output [`E203_PC_SIZE-1:0] o_cmt_epc,
  output o_cmt_epc_ena,
  output [`E203_XLEN-1:0] o_cmt_cause,
  output o_cmt_cause_ena,
  output o_cmt_instret_ena,
  output o_cmt_status_ena,
  output o_cmt_mret_ena
  );
`include "e203_core_body.vh"
endmodule
