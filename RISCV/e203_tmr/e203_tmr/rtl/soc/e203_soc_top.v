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

// HMR/TMR portability: keep conditional TCM ports consistent across compilers.
`include "e203_defines.v"

// HMR/TMR F-2: board-specific actuator-safe pad configuration.
module e203_soc_top #(
  parameter [31:0] SAFE_GPIOA_VALUE = 0,
  parameter [31:0] SAFE_GPIOB_VALUE = 0,
  parameter [31:0] SAFE_GPIOA_OE = 32'hffffffff,
  parameter [31:0] SAFE_GPIOB_OE = 32'hffffffff
) (
`include "tmro_fi_bus_ports.vh"
`include "tmro_fi_observe_ports.vh"
`ifdef TMRO_BOARD_FI
 input wire lab_mem_valid,lab_mem_read,lab_mem_rsp_ready,
 input wire [16:0] lab_mem_addr,input wire [31:0] lab_mem_wdata,
 output wire lab_mem_ready,lab_mem_rsp_valid,lab_mem_error,
 output wire [31:0] lab_mem_rdata,
`endif

  input  hfextclk,
  output hfxoscen,

  input  lfextclk,
  output lfxoscen,

  input   io_pads_jtag_TCK_i_ival,

  input   io_pads_jtag_TMS_i_ival,

  input   io_pads_jtag_TDI_i_ival,

  output  io_pads_jtag_TDO_o_oval,
  output  io_pads_jtag_TDO_o_oe,

  `ifdef FPGA_BOARD

  inout  [8:1] io_pads_gpioA_pad,

  inout  [8:1] io_pads_gpioB_pad,
  `else
  input  [32-1:0] io_pads_gpioA_i_ival,
  output [32-1:0] io_pads_gpioA_o_oval,
  output [32-1:0] io_pads_gpioA_o_oe,

  input  [32-1:0] io_pads_gpioB_i_ival,
  output [32-1:0] io_pads_gpioB_o_oval,
  output [32-1:0] io_pads_gpioB_o_oe,
`endif

  output  io_pads_qspi0_sck_o_oval,
  output  io_pads_qspi0_cs_0_o_oval,

      `ifdef FPGA_BOARD
    inout  [3:0]  io_pads_qspi0_dq_pad,
    `else
  input   io_pads_qspi0_dq_0_i_ival,
  output  io_pads_qspi0_dq_0_o_oval,
  output  io_pads_qspi0_dq_0_o_oe,
  input   io_pads_qspi0_dq_1_i_ival,
  output  io_pads_qspi0_dq_1_o_oval,
  output  io_pads_qspi0_dq_1_o_oe,
  input   io_pads_qspi0_dq_2_i_ival,
  output  io_pads_qspi0_dq_2_o_oval,
  output  io_pads_qspi0_dq_2_o_oe,
  input   io_pads_qspi0_dq_3_i_ival,
  output  io_pads_qspi0_dq_3_o_oval,
  output  io_pads_qspi0_dq_3_o_oe,
  `endif

  input   io_pads_aon_erst_n_i_ival,

  input  io_pads_dbgmode0_n_i_ival,
  input  io_pads_dbgmode1_n_i_ival,
  input  io_pads_dbgmode2_n_i_ival,

  input  io_pads_bootrom_n_i_ival,

  input  io_pads_aon_pmu_dwakeup_n_i_ival,

  output io_pads_aon_pmu_padrst_o_oval,
  output io_pads_aon_pmu_vddpaden_o_oval
);

`ifdef TMRO_BOARD_FI
wire lab_it_ready,lab_it_valid,lab_it_error,lab_dt_ready,lab_dt_valid,lab_dt_error;
wire [31:0] lab_it_data,lab_dt_data;
assign lab_mem_ready=lab_mem_addr[16]?lab_dt_ready:lab_it_ready;
assign lab_mem_rsp_valid=lab_mem_addr[16]?lab_dt_valid:lab_it_valid;
assign lab_mem_error=lab_mem_addr[16]?lab_dt_error:lab_it_error;
assign lab_mem_rdata=lab_mem_addr[16]?lab_dt_data:lab_it_data;
`endif
 wire sysper_icb_cmd_valid;
 wire sysper_icb_cmd_ready;

 wire sysfio_icb_cmd_valid;
 wire sysfio_icb_cmd_ready;

 wire sysmem_icb_cmd_valid;
 wire sysmem_icb_cmd_ready;

 e203_subsys_top #(
    .SAFE_GPIOA_VALUE(SAFE_GPIOA_VALUE), .SAFE_GPIOB_VALUE(SAFE_GPIOB_VALUE),
    .SAFE_GPIOA_OE(SAFE_GPIOA_OE), .SAFE_GPIOB_OE(SAFE_GPIOB_OE)
  ) u_e203_subsys_top(
`include "tmro_fi_bus_connect.vh"
`include "tmro_fi_observe_connect.vh"

    .core_mhartid      (1'b0),

  `ifdef E203_HAS_ITCM_EXTITF
`ifdef TMRO_BOARD_FI
    .ext2itcm_icb_cmd_valid(lab_mem_valid && !lab_mem_addr[16]),.ext2itcm_icb_cmd_ready(lab_it_ready),
    .ext2itcm_icb_cmd_addr(lab_mem_addr[15:0]),.ext2itcm_icb_cmd_read(lab_mem_read),
    .ext2itcm_icb_cmd_wdata(lab_mem_wdata),.ext2itcm_icb_cmd_wmask(4'hf),
    .ext2itcm_icb_rsp_valid(lab_it_valid),.ext2itcm_icb_rsp_ready(lab_mem_rsp_ready && !lab_mem_addr[16]),
    .ext2itcm_icb_rsp_err(lab_it_error),.ext2itcm_icb_rsp_rdata(lab_it_data),
`else
    .ext2itcm_icb_cmd_valid  (1'b0),
    .ext2itcm_icb_cmd_ready  (),
    .ext2itcm_icb_cmd_addr   (`E203_ITCM_ADDR_WIDTH'b0 ),
    .ext2itcm_icb_cmd_read   (1'b0 ),
    .ext2itcm_icb_cmd_wdata  (32'b0),
    .ext2itcm_icb_cmd_wmask  (4'b0),

    .ext2itcm_icb_rsp_valid  (),
    .ext2itcm_icb_rsp_ready  (1'b0),
    .ext2itcm_icb_rsp_err    (),
    .ext2itcm_icb_rsp_rdata  (),
`endif
  `endif

  `ifdef E203_HAS_DTCM_EXTITF
`ifdef TMRO_BOARD_FI
    .ext2dtcm_icb_cmd_valid(lab_mem_valid && lab_mem_addr[16]),.ext2dtcm_icb_cmd_ready(lab_dt_ready),
    .ext2dtcm_icb_cmd_addr(lab_mem_addr[15:0]),.ext2dtcm_icb_cmd_read(lab_mem_read),
    .ext2dtcm_icb_cmd_wdata(lab_mem_wdata),.ext2dtcm_icb_cmd_wmask(4'hf),
    .ext2dtcm_icb_rsp_valid(lab_dt_valid),.ext2dtcm_icb_rsp_ready(lab_mem_rsp_ready && lab_mem_addr[16]),
    .ext2dtcm_icb_rsp_err(lab_dt_error),.ext2dtcm_icb_rsp_rdata(lab_dt_data),
`else
    .ext2dtcm_icb_cmd_valid  (1'b0),
    .ext2dtcm_icb_cmd_ready  (),
    .ext2dtcm_icb_cmd_addr   (`E203_DTCM_ADDR_WIDTH'b0 ),
    .ext2dtcm_icb_cmd_read   (1'b0 ),
    .ext2dtcm_icb_cmd_wdata  (32'b0),
    .ext2dtcm_icb_cmd_wmask  (4'b0),

    .ext2dtcm_icb_rsp_valid  (),
    .ext2dtcm_icb_rsp_ready  (1'b0),
    .ext2dtcm_icb_rsp_err    (),
    .ext2dtcm_icb_rsp_rdata  (),
`endif
  `endif

  .sysper_icb_cmd_valid (sysper_icb_cmd_valid),
  .sysper_icb_cmd_ready (sysper_icb_cmd_ready),
  .sysper_icb_cmd_read  (),
  .sysper_icb_cmd_addr  (),
  .sysper_icb_cmd_wdata (),
  .sysper_icb_cmd_wmask (),

  .sysper_icb_rsp_valid (sysper_icb_cmd_valid),
  .sysper_icb_rsp_ready (sysper_icb_cmd_ready),
  .sysper_icb_rsp_err   (1'b0  ),
  .sysper_icb_rsp_rdata (32'b0),

  .sysfio_icb_cmd_valid(sysfio_icb_cmd_valid),
  .sysfio_icb_cmd_ready(sysfio_icb_cmd_ready),
  .sysfio_icb_cmd_read (),
  .sysfio_icb_cmd_addr (),
  .sysfio_icb_cmd_wdata(),
  .sysfio_icb_cmd_wmask(),

  .sysfio_icb_rsp_valid(sysfio_icb_cmd_valid),
  .sysfio_icb_rsp_ready(sysfio_icb_cmd_ready),
  .sysfio_icb_rsp_err  (1'b0  ),
  .sysfio_icb_rsp_rdata(32'b0),

  .sysmem_icb_cmd_valid(sysmem_icb_cmd_valid),
  .sysmem_icb_cmd_ready(sysmem_icb_cmd_ready),
  .sysmem_icb_cmd_read (),
  .sysmem_icb_cmd_addr (),
  .sysmem_icb_cmd_wdata(),
  .sysmem_icb_cmd_wmask(),

  .sysmem_icb_rsp_valid(sysmem_icb_cmd_valid),
  .sysmem_icb_rsp_ready(sysmem_icb_cmd_ready),
  .sysmem_icb_rsp_err  (1'b0  ),
  .sysmem_icb_rsp_rdata(32'b0),

  .io_pads_jtag_TCK_i_ival    (io_pads_jtag_TCK_i_ival    ),
  .io_pads_jtag_TCK_o_oval    (),
  .io_pads_jtag_TCK_o_oe      (),
  .io_pads_jtag_TCK_o_ie      (),
  .io_pads_jtag_TCK_o_pue     (),
  .io_pads_jtag_TCK_o_ds      (),

  .io_pads_jtag_TMS_i_ival    (io_pads_jtag_TMS_i_ival    ),
  .io_pads_jtag_TMS_o_oval    (),
  .io_pads_jtag_TMS_o_oe      (),
  .io_pads_jtag_TMS_o_ie      (),
  .io_pads_jtag_TMS_o_pue     (),
  .io_pads_jtag_TMS_o_ds      (),

  .io_pads_jtag_TDI_i_ival    (io_pads_jtag_TDI_i_ival    ),
  .io_pads_jtag_TDI_o_oval    (),
  .io_pads_jtag_TDI_o_oe      (),
  .io_pads_jtag_TDI_o_ie      (),
  .io_pads_jtag_TDI_o_pue     (),
  .io_pads_jtag_TDI_o_ds      (),

  .io_pads_jtag_TDO_i_ival    (1'b1    ),
  .io_pads_jtag_TDO_o_oval    (io_pads_jtag_TDO_o_oval    ),
  .io_pads_jtag_TDO_o_oe      (io_pads_jtag_TDO_o_oe      ),
  .io_pads_jtag_TDO_o_ie      (),
  .io_pads_jtag_TDO_o_pue     (),
  .io_pads_jtag_TDO_o_ds      (),

  .io_pads_jtag_TRST_n_i_ival (1'b1 ),
  .io_pads_jtag_TRST_n_o_oval (),
  .io_pads_jtag_TRST_n_o_oe   (),
  .io_pads_jtag_TRST_n_o_ie   (),
  .io_pads_jtag_TRST_n_o_pue  (),
  .io_pads_jtag_TRST_n_o_ds   (),

  .test_mode(1'b0),
  .test_iso_override(1'b0),

  .io_pads_gpioA_i_ival       (io_pads_gpioA_i_ival),
  .io_pads_gpioA_o_oval       (io_pads_gpioA_o_oval),
  .io_pads_gpioA_o_oe         (io_pads_gpioA_o_oe),

  .io_pads_gpioB_i_ival       (io_pads_gpioB_i_ival),
  .io_pads_gpioB_o_oval       (io_pads_gpioB_o_oval),
  .io_pads_gpioB_o_oe         (io_pads_gpioB_o_oe),

  .io_pads_qspi0_sck_i_ival   (1'b1),
  .io_pads_qspi0_sck_o_oval   (io_pads_qspi0_sck_o_oval),
  .io_pads_qspi0_sck_o_oe     (),
  .io_pads_qspi0_dq_0_i_ival  (io_pads_qspi0_dq_0_i_ival),
  .io_pads_qspi0_dq_0_o_oval  (io_pads_qspi0_dq_0_o_oval),
  .io_pads_qspi0_dq_0_o_oe    (io_pads_qspi0_dq_0_o_oe),
  .io_pads_qspi0_dq_1_i_ival  (io_pads_qspi0_dq_1_i_ival),
  .io_pads_qspi0_dq_1_o_oval  (io_pads_qspi0_dq_1_o_oval),
  .io_pads_qspi0_dq_1_o_oe    (io_pads_qspi0_dq_1_o_oe),
  .io_pads_qspi0_dq_2_i_ival  (io_pads_qspi0_dq_2_i_ival),
  .io_pads_qspi0_dq_2_o_oval  (io_pads_qspi0_dq_2_o_oval),
  .io_pads_qspi0_dq_2_o_oe    (io_pads_qspi0_dq_2_o_oe),
  .io_pads_qspi0_dq_3_i_ival  (io_pads_qspi0_dq_3_i_ival),
  .io_pads_qspi0_dq_3_o_oval  (io_pads_qspi0_dq_3_o_oval),
  .io_pads_qspi0_dq_3_o_oe    (io_pads_qspi0_dq_3_o_oe),
  .io_pads_qspi0_cs_0_i_ival  (1'b1),
  .io_pads_qspi0_cs_0_o_oval  (io_pads_qspi0_cs_0_o_oval),
  .io_pads_qspi0_cs_0_o_oe    (),

    .hfextclk        (hfextclk),
    .hfxoscen        (hfxoscen),
    .lfextclk        (lfextclk),
    .lfxoscen        (lfxoscen),

  .io_pads_aon_erst_n_i_ival        (io_pads_aon_erst_n_i_ival       ),
  .io_pads_aon_erst_n_o_oval        (),
  .io_pads_aon_erst_n_o_oe          (),
  .io_pads_aon_erst_n_o_ie          (),
  .io_pads_aon_erst_n_o_pue         (),
  .io_pads_aon_erst_n_o_ds          (),
  .io_pads_aon_pmu_dwakeup_n_i_ival (io_pads_aon_pmu_dwakeup_n_i_ival),
  .io_pads_aon_pmu_dwakeup_n_o_oval (),
  .io_pads_aon_pmu_dwakeup_n_o_oe   (),
  .io_pads_aon_pmu_dwakeup_n_o_ie   (),
  .io_pads_aon_pmu_dwakeup_n_o_pue  (),
  .io_pads_aon_pmu_dwakeup_n_o_ds   (),
  .io_pads_aon_pmu_vddpaden_i_ival  (1'b1 ),
  .io_pads_aon_pmu_vddpaden_o_oval  (io_pads_aon_pmu_vddpaden_o_oval ),
  .io_pads_aon_pmu_vddpaden_o_oe    (),
  .io_pads_aon_pmu_vddpaden_o_ie    (),
  .io_pads_aon_pmu_vddpaden_o_pue   (),
  .io_pads_aon_pmu_vddpaden_o_ds    (),

    .io_pads_aon_pmu_padrst_i_ival    (1'b1 ),
    .io_pads_aon_pmu_padrst_o_oval    (io_pads_aon_pmu_padrst_o_oval ),
    .io_pads_aon_pmu_padrst_o_oe      (),
    .io_pads_aon_pmu_padrst_o_ie      (),
    .io_pads_aon_pmu_padrst_o_pue     (),
    .io_pads_aon_pmu_padrst_o_ds      (),

    .io_pads_bootrom_n_i_ival       (io_pads_bootrom_n_i_ival),
    .io_pads_bootrom_n_o_oval       (),
    .io_pads_bootrom_n_o_oe         (),
    .io_pads_bootrom_n_o_ie         (),
    .io_pads_bootrom_n_o_pue        (),
    .io_pads_bootrom_n_o_ds         (),

    .io_pads_dbgmode0_n_i_ival       (io_pads_dbgmode0_n_i_ival),

    .io_pads_dbgmode1_n_i_ival       (io_pads_dbgmode1_n_i_ival),

    .io_pads_dbgmode2_n_i_ival       (io_pads_dbgmode2_n_i_ival)

  );
  `ifdef FPGA_BOARD

wire [8:1] gpioA_pad;

genvar i;
generate
    for (i = 1; i <= 8; i = i + 1) begin : gen_gpioA_iobuf
        iobuf_wrapper u_gpioA (
            .io_o   (io_pads_gpioA_o_oval[i]),
            .io_oe  (io_pads_gpioA_o_oe[i]),
            .io_i   (io_pads_gpioA_i_ival[i]),
            .io_pad (io_pads_gpioA_pad[i])
        );
    end
endgenerate

wire [8:1] gpioB_pad;
generate
    for (i = 1; i <= 8; i = i + 1) begin : gen_gpioB_iobuf
        iobuf_wrapper u_gpioB (
            .io_o   (io_pads_gpioB_o_oval[i]),
            .io_oe  (io_pads_gpioB_o_oe[i]),
            .io_i   (io_pads_gpioB_i_ival[i]),
            .io_pad (io_pads_gpioB_pad[i])
        );
    end
endgenerate

wire [3:0] qspi0_dq_pad;

IOBUF u_qspi_dq0 (
    .IO (io_pads_qspi0_dq_pad[0]),
    .I  (qspi0_dq_0_o_oval),
    .O  (qspi0_dq_0_i_ival),
    .T  (~qspi0_dq_0_o_oe)
);

IOBUF u_qspi_dq1 (
    .IO (io_pads_qspi0_dq_pad[1]),
    .I  (qspi0_dq_1_o_oval),
    .O  (qspi0_dq_1_i_ival),
    .T  (~qspi0_dq_1_o_oe)
);

IOBUF u_qspi_dq2 (
    .IO (io_pads_qspi0_dq_pad[2]),
    .I  (qspi0_dq_2_o_oval),
    .O  (qspi0_dq_2_i_ival),
    .T  (~qspi0_dq_2_o_oe)
);

IOBUF u_qspi_dq3 (
    .IO (io_pads_qspi0_dq_pad[3]),
    .I  (qspi0_dq_3_o_oval),
    .O  (qspi0_dq_3_i_ival),
    .T  (~qspi0_dq_3_o_oe)
);
`endif
endmodule

`ifdef FPGA_BOARD
module iobuf_wrapper (
    input  wire io_o,
    input  wire io_oe,
    output wire io_i,
    inout  wire io_pad
);
    IOBUF u_iobuf (
        .O  (io_i),
        .I  (io_o),
        .T  (~io_oe),
        .IO (io_pad)
    );
endmodule
`endif
