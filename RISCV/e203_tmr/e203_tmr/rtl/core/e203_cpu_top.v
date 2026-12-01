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

module e203_cpu_top(
`include "tmro_fi_bus_ports.vh"
  output [`E203_PC_SIZE-1:0] inspect_pc,
  output inspect_dbg_irq      ,
  output inspect_mem_cmd_valid,
  output inspect_mem_cmd_ready,
  output inspect_mem_rsp_valid,
  output inspect_mem_rsp_ready,
  output inspect_core_clk     ,

  output core_csr_clk         ,

  output core_wfi,

  output tm_stop,

  input  [`E203_PC_SIZE-1:0] pc_rtvec,

  output  dbg_irq_r,

  output  [`E203_PC_SIZE-1:0] cmt_dpc,
  output  cmt_dpc_ena,
  output  [3-1:0] cmt_dcause,
  output  cmt_dcause_ena,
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
  input  dbg_irq_a,

  input  [`E203_HART_ID_W-1:0] core_mhartid,

  input  ext_irq_a,

  input  sft_irq_a,

  input  tmr_irq_a,

  input tcm_sd,

  input tcm_ds,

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

  output                         ppi_icb_cmd_valid,
  input                          ppi_icb_cmd_ready,
  output [`E203_ADDR_SIZE-1:0]   ppi_icb_cmd_addr,
  output                         ppi_icb_cmd_read,
  output [`E203_XLEN-1:0]        ppi_icb_cmd_wdata,
  output [`E203_XLEN/8-1:0]      ppi_icb_cmd_wmask,

  input                          ppi_icb_rsp_valid,
  output                         ppi_icb_rsp_ready,
  input                          ppi_icb_rsp_err  ,
  input  [`E203_XLEN-1:0]        ppi_icb_rsp_rdata,

  output                         clint_icb_cmd_valid,
  input                          clint_icb_cmd_ready,
  output [`E203_ADDR_SIZE-1:0]   clint_icb_cmd_addr,
  output                         clint_icb_cmd_read,
  output [`E203_XLEN-1:0]        clint_icb_cmd_wdata,
  output [`E203_XLEN/8-1:0]      clint_icb_cmd_wmask,

  input                          clint_icb_rsp_valid,
  output                         clint_icb_rsp_ready,
  input                          clint_icb_rsp_err  ,
  input  [`E203_XLEN-1:0]        clint_icb_rsp_rdata,

  output                         plic_icb_cmd_valid,
  input                          plic_icb_cmd_ready,
  output [`E203_ADDR_SIZE-1:0]   plic_icb_cmd_addr,
  output                         plic_icb_cmd_read,
  output [`E203_XLEN-1:0]        plic_icb_cmd_wdata,
  output [`E203_XLEN/8-1:0]      plic_icb_cmd_wmask,

  input                          plic_icb_rsp_valid,
  output                         plic_icb_rsp_ready,
  input                          plic_icb_rsp_err  ,
  input  [`E203_XLEN-1:0]        plic_icb_rsp_rdata,

  output                         fio_icb_cmd_valid,
  input                          fio_icb_cmd_ready,
  output [`E203_ADDR_SIZE-1:0]   fio_icb_cmd_addr,
  output                         fio_icb_cmd_read,
  output [`E203_XLEN-1:0]        fio_icb_cmd_wdata,
  output [`E203_XLEN/8-1:0]      fio_icb_cmd_wmask,

  input                          fio_icb_rsp_valid,
  output                         fio_icb_rsp_ready,
  input                          fio_icb_rsp_err  ,
  input  [`E203_XLEN-1:0]        fio_icb_rsp_rdata,

  output                         mem_icb_cmd_valid,
  input                          mem_icb_cmd_ready,
  output [`E203_ADDR_SIZE-1:0]   mem_icb_cmd_addr,
  output                         mem_icb_cmd_read,
  output [`E203_XLEN-1:0]        mem_icb_cmd_wdata,
  output [`E203_XLEN/8-1:0]      mem_icb_cmd_wmask,

  input                          mem_icb_rsp_valid,
  output                         mem_icb_rsp_ready,
  input                          mem_icb_rsp_err  ,
  input  [`E203_XLEN-1:0]        mem_icb_rsp_rdata,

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

  `ifndef TRIPLE_CASE
  localparam TCM_N = 3;
  `else
  localparam TCM_N = 1;
  `endif

  `ifdef E203_HAS_ITCM
  wire  itcm_ls;

  wire rst_itcm;

  wire  [TCM_N-1:0]                   itcm_ram_cs  ;
  wire  [TCM_N-1:0]                   itcm_ram_we  ;
  wire  [TCM_N*`E203_ITCM_RAM_AW-1:0] itcm_ram_addr;
  wire  [TCM_N*`E203_ITCM_RAM_MW-1:0] itcm_ram_wem ;
  wire  [TCM_N*`E203_ITCM_RAM_DW-1:0] itcm_ram_din ;
    `ifndef E203_HAS_LOCKSTEP
  wire  [TCM_N*`E203_ITCM_RAM_DW-1:0] itcm_ram_dout;
    `endif
  wire  [TCM_N-1:0]                   clk_itcm_ram ;
  `endif

  `ifdef E203_HAS_DTCM
  wire  dtcm_ls;

  wire rst_dtcm;
  wire  [TCM_N-1:0]                   dtcm_ram_cs  ;
  wire  [TCM_N-1:0]                   dtcm_ram_we  ;
  wire  [TCM_N*`E203_DTCM_RAM_AW-1:0] dtcm_ram_addr;
  wire  [TCM_N*`E203_DTCM_RAM_MW-1:0] dtcm_ram_wem ;
  wire  [TCM_N*`E203_DTCM_RAM_DW-1:0] dtcm_ram_din ;
    `ifndef E203_HAS_LOCKSTEP
  wire  [TCM_N*`E203_DTCM_RAM_DW-1:0] dtcm_ram_dout;
  wire [TCM_N-1:0] dtcm_ecc_single, dtcm_ecc_double;
    `endif
  wire  [TCM_N-1:0]                   clk_dtcm_ram ;
  `endif

`ifndef E203_HAS_LOCKSTEP
  wire ppi_icb_rsp_excl_ok   ;
  wire fio_icb_rsp_excl_ok   ;
  wire plic_icb_rsp_excl_ok  ;
  wire clint_icb_rsp_excl_ok ;
  wire mem_icb_rsp_excl_ok   ;

    `ifdef E203_HAS_PPI
  wire ppi_icb_enable;
  wire [`E203_ADDR_SIZE-1:0] ppi_region_indic;
    `endif

    `ifdef E203_HAS_PLIC
  wire plic_icb_enable;
  wire [`E203_ADDR_SIZE-1:0] plic_region_indic;
    `endif

    `ifdef E203_HAS_CLINT
  wire clint_icb_enable;
  wire [`E203_ADDR_SIZE-1:0] clint_region_indic;
    `endif

    `ifdef E203_HAS_MEM_ITF
  wire mem_icb_enable;
    `endif

    `ifdef E203_HAS_FIO
  wire fio_icb_enable;
  wire [`E203_ADDR_SIZE-1:0] fio_region_indic;
    `endif

`endif

    assign ppi_icb_rsp_excl_ok   = 1'b0;
    assign fio_icb_rsp_excl_ok   = 1'b0;
    assign plic_icb_rsp_excl_ok  = 1'b0;
    assign clint_icb_rsp_excl_ok = 1'b0;
    assign mem_icb_rsp_excl_ok   = 1'b0;

    `ifdef E203_HAS_PPI
    assign ppi_icb_enable = 1'b1;
    assign ppi_region_indic = `E203_PPI_ADDR_BASE;
    `else
    assign ppi_icb_enable = 1'b0;
    `endif

    `ifdef E203_HAS_PLIC
    assign plic_icb_enable = 1'b1;
    assign plic_region_indic = `E203_PLIC_ADDR_BASE;
    `else
    assign plic_icb_enable = 1'b0;
    `endif

    `ifdef E203_HAS_CLINT
    assign clint_icb_enable = 1'b1;
    assign clint_region_indic = `E203_CLINT_ADDR_BASE;
    `else
    assign clint_icb_enable = 1'b0;
    `endif

    `ifdef E203_HAS_MEM_ITF
    assign mem_icb_enable = 1'b1;
    `else
    assign mem_icb_enable = 1'b0;
    `endif

    `ifdef E203_HAS_FIO
    assign fio_icb_enable = 1'b1;
    assign fio_region_indic = `E203_FIO_ADDR_BASE;
    `else
    assign fio_icb_enable = 1'b0;
    `endif

`ifdef TMRO_BOARD_FI
 wire [2:0] fi_itcm_busy,fi_dtcm_busy;
 wire [2:0] core_lab_ack,core_lab_error,fi_itcm_ack,fi_itcm_error,fi_dtcm_ack,fi_dtcm_error;
 wire [95:0] core_lab_pre,core_lab_post,fi_itcm_pre,fi_itcm_post,fi_dtcm_pre,fi_dtcm_post;
 assign lab_ack=lab_domain==2 ? fi_itcm_ack : lab_domain==3 ? fi_dtcm_ack : core_lab_ack;
 assign lab_error=lab_domain==2 ? fi_itcm_error : lab_domain==3 ? fi_dtcm_error : core_lab_error;
 assign lab_pre=lab_domain==2 ? fi_itcm_pre : lab_domain==3 ? fi_dtcm_pre : core_lab_pre;
 assign lab_post=lab_domain==2 ? fi_itcm_post : lab_domain==3 ? fi_dtcm_post : core_lab_post;
`endif
 `ifndef TRIPLE_CASE
  e203_cpu_triple #(.MASTER(1)) u_e203_cpu(
 `else
  e203_cpu #(.MASTER(1)) u_e203_cpu(
 `endif
`ifdef TMRO_BOARD_FI
    .lab_started(lab_started), .lab_irq(lab_irq), .lab_hold(lab_hold), .lab_resume(lab_resume), .lab_entry(lab_entry), .lab_quiet(lab_quiet),
    `ifndef TRIPLE_CASE
 .lab_memory_busy((|fi_itcm_busy) || (|fi_dtcm_busy)),
`endif
 .lab_domain(lab_domain), .lab_address(lab_address), .lab_fire(lab_domain[1] ? 3'b0 : lab_fire), .lab_reg(lab_reg), .lab_mask(lab_mask),
    .lab_error(core_lab_error), .lab_ack(core_lab_ack), .lab_pre(core_lab_pre), .lab_post(core_lab_post),
    .lab_critical(lab_critical), .lab_boot(lab_boot), .lab_ready(lab_ready),
`endif

 `ifndef TRIPLE_CASE
    .HMR_apb_paddr(HMR_apb_paddr),
    .HMR_apb_pwrite(HMR_apb_pwrite),
    .HMR_apb_pselx(HMR_apb_pselx),
    .HMR_apb_penable(HMR_apb_penable),
    .HMR_apb_pwdata(HMR_apb_pwdata),
    .HMR_apb_prdata(HMR_apb_prdata),
    .hmr_irq(hmr_irq),
    .hmr_claim(hmr_claim),
    .hmr_irq_retract(hmr_irq_retract),
 `endif
 `ifndef TRIPLE_CASE
    .hmr_mem_irq(hmr_mem_irq),
    .safety_isolate(safety_isolate),
    .safety_pair_diff(safety_pair_diff),
    .safety_compare_valid(safety_compare_valid),
    .safety_recover_done(safety_recover_done),
 `endif
    .inspect_pc               (inspect_pc),
    .inspect_dbg_irq          (inspect_dbg_irq      ),
    .inspect_mem_cmd_valid    (inspect_mem_cmd_valid),
    .inspect_mem_cmd_ready    (inspect_mem_cmd_ready),
    .inspect_mem_rsp_valid    (inspect_mem_rsp_valid),
    .inspect_mem_rsp_ready    (inspect_mem_rsp_ready),
    .inspect_core_clk         (inspect_core_clk     ),

    .core_csr_clk          (core_csr_clk      ),

    .tm_stop (tm_stop),
    .pc_rtvec(pc_rtvec),
  `ifdef E203_HAS_ITCM
    .itcm_ls (itcm_ls),
  `endif
  `ifdef E203_HAS_DTCM
    .dtcm_ls (dtcm_ls),
  `endif
    .core_wfi        (core_wfi),
    .dbg_irq_r       (dbg_irq_r      ),

    .cmt_dpc         (cmt_dpc        ),
    .cmt_dpc_ena     (cmt_dpc_ena    ),
    .cmt_dcause      (cmt_dcause     ),
    .cmt_dcause_ena  (cmt_dcause_ena ),

    .wr_dcsr_ena     (wr_dcsr_ena    ),
    .wr_dpc_ena      (wr_dpc_ena     ),
    .wr_dscratch_ena (wr_dscratch_ena),

    .wr_csr_nxt      (wr_csr_nxt    ),

    .dcsr_r          (dcsr_r         ),
    .dpc_r           (dpc_r          ),
    .dscratch_r      (dscratch_r     ),

    .dbg_mode        (dbg_mode),
    .dbg_halt_r      (dbg_halt_r),
    .dbg_step_r      (dbg_step_r),
    .dbg_ebreakm_r   (dbg_ebreakm_r),
    .dbg_stopcycle   (dbg_stopcycle),

    .core_mhartid    (core_mhartid),
    .dbg_irq_a       (dbg_irq_a),
    .ext_irq_a       (ext_irq_a),
    .sft_irq_a       (sft_irq_a),
    .tmr_irq_a       (tmr_irq_a),

  `ifdef E203_HAS_ITCM_EXTITF
    .ext2itcm_icb_cmd_valid  (ext2itcm_icb_cmd_valid),
    .ext2itcm_icb_cmd_ready  (ext2itcm_icb_cmd_ready),
    .ext2itcm_icb_cmd_addr   (ext2itcm_icb_cmd_addr ),
    .ext2itcm_icb_cmd_read   (ext2itcm_icb_cmd_read ),
    .ext2itcm_icb_cmd_wdata  (ext2itcm_icb_cmd_wdata),
    .ext2itcm_icb_cmd_wmask  (ext2itcm_icb_cmd_wmask),

    .ext2itcm_icb_rsp_valid  (ext2itcm_icb_rsp_valid),
    .ext2itcm_icb_rsp_ready  (ext2itcm_icb_rsp_ready),
    .ext2itcm_icb_rsp_err    (ext2itcm_icb_rsp_err  ),
    .ext2itcm_icb_rsp_rdata  (ext2itcm_icb_rsp_rdata),
  `endif

  `ifdef E203_HAS_DTCM_EXTITF
    .ext2dtcm_icb_cmd_valid  (ext2dtcm_icb_cmd_valid),
    .ext2dtcm_icb_cmd_ready  (ext2dtcm_icb_cmd_ready),
    .ext2dtcm_icb_cmd_addr   (ext2dtcm_icb_cmd_addr ),
    .ext2dtcm_icb_cmd_read   (ext2dtcm_icb_cmd_read ),
    .ext2dtcm_icb_cmd_wdata  (ext2dtcm_icb_cmd_wdata),
    .ext2dtcm_icb_cmd_wmask  (ext2dtcm_icb_cmd_wmask),

    .ext2dtcm_icb_rsp_valid  (ext2dtcm_icb_rsp_valid),
    .ext2dtcm_icb_rsp_ready  (ext2dtcm_icb_rsp_ready),
    .ext2dtcm_icb_rsp_err    (ext2dtcm_icb_rsp_err  ),
    .ext2dtcm_icb_rsp_rdata  (ext2dtcm_icb_rsp_rdata),
  `endif

    .ppi_region_indic      (ppi_region_indic),
    .ppi_icb_enable        (ppi_icb_enable),
    .ppi_icb_cmd_valid     (ppi_icb_cmd_valid),
    .ppi_icb_cmd_ready     (ppi_icb_cmd_ready),
    .ppi_icb_cmd_addr      (ppi_icb_cmd_addr ),
    .ppi_icb_cmd_read      (ppi_icb_cmd_read ),
    .ppi_icb_cmd_wdata     (ppi_icb_cmd_wdata),
    .ppi_icb_cmd_wmask     (ppi_icb_cmd_wmask),
    .ppi_icb_cmd_lock      (),
    .ppi_icb_cmd_excl      (),
    .ppi_icb_cmd_size      (),

    .ppi_icb_rsp_valid     (ppi_icb_rsp_valid),
    .ppi_icb_rsp_ready     (ppi_icb_rsp_ready),
    .ppi_icb_rsp_err       (ppi_icb_rsp_err  ),
    .ppi_icb_rsp_excl_ok   (ppi_icb_rsp_excl_ok  ),
    .ppi_icb_rsp_rdata     (ppi_icb_rsp_rdata),

    .clint_region_indic      (clint_region_indic),
    .clint_icb_enable        (clint_icb_enable),
    .clint_icb_cmd_valid     (clint_icb_cmd_valid),
    .clint_icb_cmd_ready     (clint_icb_cmd_ready),
    .clint_icb_cmd_addr      (clint_icb_cmd_addr ),
    .clint_icb_cmd_read      (clint_icb_cmd_read ),
    .clint_icb_cmd_wdata     (clint_icb_cmd_wdata),
    .clint_icb_cmd_wmask     (clint_icb_cmd_wmask),
    .clint_icb_cmd_lock      (),
    .clint_icb_cmd_excl      (),
    .clint_icb_cmd_size      (),

    .clint_icb_rsp_valid     (clint_icb_rsp_valid),
    .clint_icb_rsp_ready     (clint_icb_rsp_ready),
    .clint_icb_rsp_err       (clint_icb_rsp_err  ),
    .clint_icb_rsp_excl_ok   (clint_icb_rsp_excl_ok  ),
    .clint_icb_rsp_rdata     (clint_icb_rsp_rdata),

    .plic_region_indic      (plic_region_indic),
    .plic_icb_enable        (plic_icb_enable),
    .plic_icb_cmd_valid     (plic_icb_cmd_valid),
    .plic_icb_cmd_ready     (plic_icb_cmd_ready),
    .plic_icb_cmd_addr      (plic_icb_cmd_addr ),
    .plic_icb_cmd_read      (plic_icb_cmd_read ),
    .plic_icb_cmd_wdata     (plic_icb_cmd_wdata),
    .plic_icb_cmd_wmask     (plic_icb_cmd_wmask),
    .plic_icb_cmd_lock      (),
    .plic_icb_cmd_excl      (),
    .plic_icb_cmd_size      (),

    .plic_icb_rsp_valid     (plic_icb_rsp_valid),
    .plic_icb_rsp_ready     (plic_icb_rsp_ready),
    .plic_icb_rsp_err       (plic_icb_rsp_err  ),
    .plic_icb_rsp_excl_ok   (plic_icb_rsp_excl_ok  ),
    .plic_icb_rsp_rdata     (plic_icb_rsp_rdata),

  `ifdef E203_HAS_FIO
    .fio_icb_enable        (fio_icb_enable),
    .fio_region_indic      (fio_region_indic),
    .fio_icb_cmd_valid     (fio_icb_cmd_valid),
    .fio_icb_cmd_ready     (fio_icb_cmd_ready),
    .fio_icb_cmd_addr      (fio_icb_cmd_addr ),
    .fio_icb_cmd_read      (fio_icb_cmd_read ),
    .fio_icb_cmd_wdata     (fio_icb_cmd_wdata),
    .fio_icb_cmd_wmask     (fio_icb_cmd_wmask),
    .fio_icb_cmd_lock      (),
    .fio_icb_cmd_excl      (),
    .fio_icb_cmd_size      (),

    .fio_icb_rsp_valid     (fio_icb_rsp_valid),
    .fio_icb_rsp_ready     (fio_icb_rsp_ready),
    .fio_icb_rsp_err       (fio_icb_rsp_err  ),
    .fio_icb_rsp_excl_ok   (fio_icb_rsp_excl_ok  ),
    .fio_icb_rsp_rdata     (fio_icb_rsp_rdata),
  `endif

  `ifdef E203_HAS_MEM_ITF
    .mem_icb_enable     (mem_icb_enable),
    .mem_icb_cmd_valid  (mem_icb_cmd_valid),
    .mem_icb_cmd_ready  (mem_icb_cmd_ready),
    .mem_icb_cmd_addr   (mem_icb_cmd_addr ),
    .mem_icb_cmd_read   (mem_icb_cmd_read ),
    .mem_icb_cmd_wdata  (mem_icb_cmd_wdata),
    .mem_icb_cmd_wmask  (mem_icb_cmd_wmask),
    .mem_icb_cmd_lock   (),
    .mem_icb_cmd_excl   (),
    .mem_icb_cmd_size   (),
    .mem_icb_cmd_burst  (),
    .mem_icb_cmd_beat   (),

    .mem_icb_rsp_valid  (mem_icb_rsp_valid),
    .mem_icb_rsp_ready  (mem_icb_rsp_ready),
    .mem_icb_rsp_err    (mem_icb_rsp_err  ),
    .mem_icb_rsp_excl_ok(mem_icb_rsp_excl_ok  ),
    .mem_icb_rsp_rdata  (mem_icb_rsp_rdata),
  `endif

  `ifdef E203_HAS_ITCM
    .itcm_ram_cs   (itcm_ram_cs  ),
    .itcm_ram_we   (itcm_ram_we  ),
    .itcm_ram_addr (itcm_ram_addr),
    .itcm_ram_wem  (itcm_ram_wem ),
    .itcm_ram_din  (itcm_ram_din ),
    .itcm_ram_dout (itcm_ram_dout),
    .clk_itcm_ram  (clk_itcm_ram ),
    .rst_itcm(rst_itcm),
  `endif

  `ifdef E203_HAS_DTCM
    .dtcm_ram_cs   (dtcm_ram_cs  ),
    .dtcm_ram_we   (dtcm_ram_we  ),
    .dtcm_ram_addr (dtcm_ram_addr),
    .dtcm_ram_wem  (dtcm_ram_wem ),
    .dtcm_ram_din  (dtcm_ram_din ),
    .dtcm_ram_dout (dtcm_ram_dout),
    .dtcm_ecc_double(dtcm_ecc_double),
    .dtcm_ecc_single(dtcm_ecc_single),
    .clk_dtcm_ram  (clk_dtcm_ram ),
    .rst_dtcm(rst_dtcm),
  `endif

    .test_mode     (test_mode),
  `ifndef E203_HAS_LOCKSTEP
  `endif
    .rst_n         (rst_n),
    .clk           (clk  )

  );

  `ifdef TRIPLE_CASE
  // HMR/TMR: single-core baseline has no recovery controller/APB state.
  assign HMR_apb_prdata = 32'b0;
  assign hmr_irq = 1'b0;
  assign hmr_irq_retract = 1'b0;
  assign hmr_mem_irq = 1'b0;
  assign safety_pair_diff = 3'b0;
  assign safety_compare_valid = 1'b1;
  assign safety_recover_done = 1'b0;
  `endif

  genvar gs;
  generate
  for (gs = 0; gs < TCM_N; gs = gs + 1) begin : gen_srams
  (* DONT_TOUCH = "true" *)
`ifdef TMRO_BOARD_FI
`ifdef E203_HAS_ITCM
 wire fi_itcm_cs,fi_itcm_we;
 wire [`E203_ITCM_RAM_AW-1:0] fi_itcm_addr;
 wire [`E203_ITCM_RAM_MW-1:0] fi_itcm_wem;
 wire [`E203_ITCM_RAM_DW-1:0] fi_itcm_din,fi_itcm_dout;
 tmro_tcm_fi #(.DW(`E203_ITCM_RAM_DW),.AW(`E203_ITCM_RAM_AW),.MW(`E203_ITCM_RAM_MW)) u_itcm_fi (
 .clk(clk),.rst_n(rst_n),.fi_fire(lab_fire[gs] && lab_domain==2),
 .fi_safe(lab_hold && lab_quiet),.fi_address(lab_address),.fi_mask(lab_mask),
 .fi_busy(fi_itcm_busy[gs]),.fi_ack(fi_itcm_ack[gs]),.fi_error(fi_itcm_error[gs]),.fi_pre(fi_itcm_pre[32*gs+:32]),.fi_post(fi_itcm_post[32*gs+:32]),
 .n_cs(itcm_ram_cs[gs]),.n_we(itcm_ram_we[gs]),
 .n_addr(itcm_ram_addr[gs*`E203_ITCM_RAM_AW+:`E203_ITCM_RAM_AW]),
 .n_wem(itcm_ram_wem[gs*`E203_ITCM_RAM_MW+:`E203_ITCM_RAM_MW]),
 .n_din(itcm_ram_din[gs*`E203_ITCM_RAM_DW+:`E203_ITCM_RAM_DW]),
 .n_dout(itcm_ram_dout[gs*`E203_ITCM_RAM_DW+:`E203_ITCM_RAM_DW]),
 .r_cs(fi_itcm_cs),.r_we(fi_itcm_we),.r_addr(fi_itcm_addr),.r_wem(fi_itcm_wem),.r_din(fi_itcm_din),.r_dout(fi_itcm_dout));
`endif
`ifdef E203_HAS_DTCM
 wire fi_dtcm_cs,fi_dtcm_we;
 wire [`E203_DTCM_RAM_AW-1:0] fi_dtcm_addr;
 wire [`E203_DTCM_RAM_MW-1:0] fi_dtcm_wem;
 wire [`E203_DTCM_RAM_DW-1:0] fi_dtcm_din,fi_dtcm_dout;
 tmro_tcm_fi #(.DW(`E203_DTCM_RAM_DW),.AW(`E203_DTCM_RAM_AW),.MW(`E203_DTCM_RAM_MW)) u_dtcm_fi (
 .clk(clk),.rst_n(rst_n),.fi_fire(lab_fire[gs] && lab_domain==3),
 .fi_safe(lab_hold && lab_quiet),.fi_address(lab_address),.fi_mask(lab_mask),
 .fi_busy(fi_dtcm_busy[gs]),.fi_ack(fi_dtcm_ack[gs]),.fi_error(fi_dtcm_error[gs]),.fi_pre(fi_dtcm_pre[32*gs+:32]),.fi_post(fi_dtcm_post[32*gs+:32]),
 .n_cs(dtcm_ram_cs[gs]),.n_we(dtcm_ram_we[gs]),
 .n_addr(dtcm_ram_addr[gs*`E203_DTCM_RAM_AW+:`E203_DTCM_RAM_AW]),
 .n_wem(dtcm_ram_wem[gs*`E203_DTCM_RAM_MW+:`E203_DTCM_RAM_MW]),
 .n_din(dtcm_ram_din[gs*`E203_DTCM_RAM_DW+:`E203_DTCM_RAM_DW]),
 .n_dout(dtcm_ram_dout[gs*`E203_DTCM_RAM_DW+:`E203_DTCM_RAM_DW]),
 .r_cs(fi_dtcm_cs),.r_we(fi_dtcm_we),.r_addr(fi_dtcm_addr),.r_wem(fi_dtcm_wem),.r_din(fi_dtcm_din),.r_dout(fi_dtcm_dout));
`endif
`endif
  (* DONT_TOUCH = "true" *) e203_srams u_e203_srams(
  `ifdef E203_HAS_DTCM
   .dtcm_ecc_single(dtcm_ecc_single[gs]),
   .dtcm_ecc_double(dtcm_ecc_double[gs]),
`ifdef TMRO_BOARD_FI
   .dtcm_ecc_raw(fi_dtcm_busy[gs]),
`else
   .dtcm_ecc_raw(1'b0),
`endif
   .dtcm_ram_sd (tcm_sd),
   .dtcm_ram_ds (tcm_ds),
   .dtcm_ram_ls (dtcm_ls),
`ifdef TMRO_BOARD_FI
 .dtcm_ram_cs(fi_dtcm_cs),
`else


   .dtcm_ram_cs   (dtcm_ram_cs  [gs]),
`endif
`ifdef TMRO_BOARD_FI
 .dtcm_ram_we(fi_dtcm_we),
`else

   .dtcm_ram_we   (dtcm_ram_we  [gs]),
`endif
`ifdef TMRO_BOARD_FI
 .dtcm_ram_addr(fi_dtcm_addr),
`else

   .dtcm_ram_addr (dtcm_ram_addr[gs*`E203_DTCM_RAM_AW +: `E203_DTCM_RAM_AW]),
`endif
`ifdef TMRO_BOARD_FI
 .dtcm_ram_wem(fi_dtcm_wem),
`else

   .dtcm_ram_wem  (dtcm_ram_wem [gs*`E203_DTCM_RAM_MW +: `E203_DTCM_RAM_MW]),
`endif
`ifdef TMRO_BOARD_FI
 .dtcm_ram_din(fi_dtcm_din),
`else

   .dtcm_ram_din  (dtcm_ram_din [gs*`E203_DTCM_RAM_DW +: `E203_DTCM_RAM_DW]),
`endif
`ifdef TMRO_BOARD_FI
 .dtcm_ram_dout(fi_dtcm_dout),
`else

   .dtcm_ram_dout (dtcm_ram_dout[gs*`E203_DTCM_RAM_DW +: `E203_DTCM_RAM_DW]),
`endif
   .clk_dtcm_ram  (clk_dtcm_ram [gs]),
   .rst_dtcm(rst_dtcm),
  `endif

  `ifdef E203_HAS_ITCM
   .itcm_ram_sd (tcm_sd),
   .itcm_ram_ds (tcm_ds),
   .itcm_ram_ls (itcm_ls),
`ifdef TMRO_BOARD_FI
 .itcm_ram_cs(fi_itcm_cs),
`else


   .itcm_ram_cs   (itcm_ram_cs  [gs]),
`endif
`ifdef TMRO_BOARD_FI
 .itcm_ram_we(fi_itcm_we),
`else

   .itcm_ram_we   (itcm_ram_we  [gs]),
`endif
`ifdef TMRO_BOARD_FI
 .itcm_ram_addr(fi_itcm_addr),
`else

   .itcm_ram_addr (itcm_ram_addr[gs*`E203_ITCM_RAM_AW +: `E203_ITCM_RAM_AW]),
`endif
`ifdef TMRO_BOARD_FI
 .itcm_ram_wem(fi_itcm_wem),
`else

   .itcm_ram_wem  (itcm_ram_wem [gs*`E203_ITCM_RAM_MW +: `E203_ITCM_RAM_MW]),
`endif
`ifdef TMRO_BOARD_FI
 .itcm_ram_din(fi_itcm_din),
`else

   .itcm_ram_din  (itcm_ram_din [gs*`E203_ITCM_RAM_DW +: `E203_ITCM_RAM_DW]),
`endif
`ifdef TMRO_BOARD_FI
 .itcm_ram_dout(fi_itcm_dout),
`else

   .itcm_ram_dout (itcm_ram_dout[gs*`E203_ITCM_RAM_DW +: `E203_ITCM_RAM_DW]),
`endif
   .clk_itcm_ram  (clk_itcm_ram [gs]),
   .rst_itcm(rst_itcm),
  `endif
   .test_mode (test_mode)
  );
  end
  endgenerate

endmodule
