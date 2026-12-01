// SPDX-License-Identifier: Apache-2.0
// HMR/TMR F-5: DMA at 0x10043000; stock E203 ICB arbitration and decoding.
// CPU PPI and external TCM loader have priority over the shared DMA.
module tmro_soc_bus (
 input wire clk,rst_n,kill,output wire dma_irq,
 input wire cpu_cmd_valid,
 output wire cpu_cmd_ready,
 input wire [31:0] cpu_cmd_addr,
 input wire cpu_cmd_read,
 input wire [31:0] cpu_cmd_wdata,
 input wire [3:0] cpu_cmd_wmask,
 output wire cpu_rsp_valid,
 input wire cpu_rsp_ready,
 output wire cpu_rsp_err,
 output wire [31:0] cpu_rsp_rdata,
 output wire per_cmd_valid,
 input wire per_cmd_ready,
 output wire [31:0] per_cmd_addr,
 output wire per_cmd_read,
 output wire [31:0] per_cmd_wdata,
 output wire [3:0] per_cmd_wmask,
 input wire per_rsp_valid,
 output wire per_rsp_ready,
 input wire per_rsp_err,
 input wire [31:0] per_rsp_rdata,
 input wire loader_cmd_valid,
 output wire loader_cmd_ready,
 input wire [31:0] loader_cmd_addr,
 input wire loader_cmd_read,
 input wire [31:0] loader_cmd_wdata,
 input wire [3:0] loader_cmd_wmask,
 output wire loader_rsp_valid,
 input wire loader_rsp_ready,
 output wire loader_rsp_err,
 output wire [31:0] loader_rsp_rdata,
 output wire tcm_cmd_valid,
 input wire tcm_cmd_ready,
 output wire [31:0] tcm_cmd_addr,
 output wire tcm_cmd_read,
 output wire [31:0] tcm_cmd_wdata,
 output wire [3:0] tcm_cmd_wmask,
 input wire tcm_rsp_valid,
 output wire tcm_rsp_ready,
 input wire tcm_rsp_err,
 input wire [31:0] tcm_rsp_rdata
);
 wire cfg_cmd_valid;
 wire cfg_cmd_ready;
 wire [31:0] cfg_cmd_addr;
 wire cfg_cmd_read;
 wire [31:0] cfg_cmd_wdata;
 wire [3:0] cfg_cmd_wmask;
 wire cfg_rsp_valid;
 wire cfg_rsp_ready;
 wire cfg_rsp_err;
 wire [31:0] cfg_rsp_rdata;
 wire pio_cmd_valid;
 wire pio_cmd_ready;
 wire [31:0] pio_cmd_addr;
 wire pio_cmd_read;
 wire [31:0] pio_cmd_wdata;
 wire [3:0] pio_cmd_wmask;
 wire pio_rsp_valid;
 wire pio_rsp_ready;
 wire pio_rsp_err;
 wire [31:0] pio_rsp_rdata;
 wire dma_cmd_valid;
 wire dma_cmd_ready;
 wire [31:0] dma_cmd_addr;
 wire dma_cmd_read;
 wire [31:0] dma_cmd_wdata;
 wire [3:0] dma_cmd_wmask;
 wire dma_rsp_valid;
 wire dma_rsp_ready;
 wire dma_rsp_err;
 wire [31:0] dma_rsp_rdata;
 wire dmem_cmd_valid;
 wire dmem_cmd_ready;
 wire [31:0] dmem_cmd_addr;
 wire dmem_cmd_read;
 wire [31:0] dmem_cmd_wdata;
 wire [3:0] dmem_cmd_wmask;
 wire dmem_rsp_valid;
 wire dmem_rsp_ready;
 wire dmem_rsp_err;
 wire [31:0] dmem_rsp_rdata;
 wire dio_cmd_valid;
 wire dio_cmd_ready;
 wire [31:0] dio_cmd_addr;
 wire dio_cmd_read;
 wire [31:0] dio_cmd_wdata;
 wire [3:0] dio_cmd_wmask;
 wire dio_rsp_valid;
 wire dio_rsp_ready;
 wire dio_rsp_err;
 wire [31:0] dio_rsp_rdata;
 sirv_icb1to2_bus #(.AW(32),.DW(32),.ICB_FIFO_DP(0),
  .SPLT_FIFO_OUTS_NUM(1),.O0_BASE_ADDR(32'h10043000),.O0_BASE_REGION_LSB(12)) u_cfg_decode (
  .i_icb_cmd_valid(cpu_cmd_valid),
  .i_icb_cmd_ready(cpu_cmd_ready),
  .i_icb_cmd_addr(cpu_cmd_addr),
  .i_icb_cmd_read(cpu_cmd_read),
  .i_icb_cmd_wdata(cpu_cmd_wdata),
  .i_icb_cmd_wmask(cpu_cmd_wmask),
  .i_icb_rsp_valid(cpu_rsp_valid),
  .i_icb_rsp_ready(cpu_rsp_ready),
  .i_icb_rsp_err(cpu_rsp_err),
  .i_icb_rsp_rdata(cpu_rsp_rdata),
  .i_icb_cmd_burst(2'b0),.i_icb_cmd_beat(2'b0),.i_icb_cmd_lock(1'b0),.i_icb_cmd_excl(1'b0),.i_icb_cmd_size(2'b0),.i_icb_rsp_excl_ok(),
  .o0_icb_cmd_valid(cfg_cmd_valid),
  .o0_icb_cmd_ready(cfg_cmd_ready),
  .o0_icb_cmd_addr(cfg_cmd_addr),
  .o0_icb_cmd_read(cfg_cmd_read),
  .o0_icb_cmd_wdata(cfg_cmd_wdata),
  .o0_icb_cmd_wmask(cfg_cmd_wmask),
  .o0_icb_rsp_valid(cfg_rsp_valid),
  .o0_icb_rsp_ready(cfg_rsp_ready),
  .o0_icb_rsp_err(cfg_rsp_err),
  .o0_icb_rsp_rdata(cfg_rsp_rdata),
  .o0_icb_cmd_burst(),.o0_icb_cmd_beat(),.o0_icb_cmd_lock(),.o0_icb_cmd_excl(),.o0_icb_cmd_size(),.o0_icb_rsp_excl_ok(1'b0),
  .o1_icb_cmd_valid(pio_cmd_valid),
  .o1_icb_cmd_ready(pio_cmd_ready),
  .o1_icb_cmd_addr(pio_cmd_addr),
  .o1_icb_cmd_read(pio_cmd_read),
  .o1_icb_cmd_wdata(pio_cmd_wdata),
  .o1_icb_cmd_wmask(pio_cmd_wmask),
  .o1_icb_rsp_valid(pio_rsp_valid),
  .o1_icb_rsp_ready(pio_rsp_ready),
  .o1_icb_rsp_err(pio_rsp_err),
  .o1_icb_rsp_rdata(pio_rsp_rdata),
  .o1_icb_cmd_burst(),.o1_icb_cmd_beat(),.o1_icb_cmd_lock(),.o1_icb_cmd_excl(),.o1_icb_cmd_size(),.o1_icb_rsp_excl_ok(1'b0),
  .clk(clk),.rst_n(rst_n)
 );
 tmro_icb_dma u_dma (
  .clk(clk),.rst_n(rst_n),.kill(kill),.irq(dma_irq),
  .cfg_cmd_valid(cfg_cmd_valid),
  .cfg_cmd_ready(cfg_cmd_ready),
  .cfg_cmd_addr(cfg_cmd_addr),
  .cfg_cmd_read(cfg_cmd_read),
  .cfg_cmd_wdata(cfg_cmd_wdata),
  .cfg_cmd_wmask(cfg_cmd_wmask),
  .cfg_rsp_valid(cfg_rsp_valid),
  .cfg_rsp_ready(cfg_rsp_ready),
  .cfg_rsp_err(cfg_rsp_err),
  .cfg_rsp_rdata(cfg_rsp_rdata),
  .cmd_valid(dma_cmd_valid),
  .cmd_ready(dma_cmd_ready),
  .cmd_addr(dma_cmd_addr),
  .cmd_read(dma_cmd_read),
  .cmd_wdata(dma_cmd_wdata),
  .cmd_wmask(dma_cmd_wmask),
  .rsp_valid(dma_rsp_valid),
  .rsp_ready(dma_rsp_ready),
  .rsp_err(dma_rsp_err),
  .rsp_rdata(dma_rsp_rdata)
 );
 wire dma_memory=dma_cmd_addr[31:16]==16'h9000;
 assign dmem_cmd_valid=dma_cmd_valid && dma_memory;
 assign dio_cmd_valid=dma_cmd_valid && !dma_memory;
 assign dma_cmd_ready=dma_memory ? dmem_cmd_ready : dio_cmd_ready;
 assign dmem_cmd_addr=dma_cmd_addr;
 assign dio_cmd_addr=dma_cmd_addr;
 assign dmem_cmd_read=dma_cmd_read;
 assign dio_cmd_read=dma_cmd_read;
 assign dmem_cmd_wdata=dma_cmd_wdata;
 assign dio_cmd_wdata=dma_cmd_wdata;
 assign dmem_cmd_wmask=dma_cmd_wmask;
 assign dio_cmd_wmask=dma_cmd_wmask;
 assign dma_rsp_valid=dma_memory ? dmem_rsp_valid : dio_rsp_valid;
 assign dmem_rsp_ready=dma_rsp_ready && dma_memory;
 assign dio_rsp_ready=dma_rsp_ready && !dma_memory;
 assign dma_rsp_err=dma_memory ? dmem_rsp_err : dio_rsp_err;
 assign dma_rsp_rdata=dma_memory ? dmem_rsp_rdata : dio_rsp_rdata;
 sirv_gnrl_icb_arbt #(.AW(32),.DW(32),.ARBT_NUM(2),.ARBT_PTR_W(1),
  .ARBT_SCHEME(0),.FIFO_OUTS_NUM(1),.FIFO_CUT_READY(1),.ALLOW_0CYCL_RSP(1)) u_ppi_arb (
  .o_icb_cmd_valid(per_cmd_valid),
  .o_icb_cmd_ready(per_cmd_ready),
  .o_icb_cmd_addr(per_cmd_addr),
  .o_icb_cmd_read(per_cmd_read),
  .o_icb_cmd_wdata(per_cmd_wdata),
  .o_icb_cmd_wmask(per_cmd_wmask),
  .o_icb_rsp_valid(per_rsp_valid),
  .o_icb_rsp_ready(per_rsp_ready),
  .o_icb_rsp_err(per_rsp_err),
  .o_icb_rsp_rdata(per_rsp_rdata),
  .i_bus_icb_cmd_valid({dio_cmd_valid,pio_cmd_valid}),
  .i_bus_icb_cmd_ready({dio_cmd_ready,pio_cmd_ready}),
  .i_bus_icb_cmd_addr({dio_cmd_addr,pio_cmd_addr}),
  .i_bus_icb_cmd_read({dio_cmd_read,pio_cmd_read}),
  .i_bus_icb_cmd_wdata({dio_cmd_wdata,pio_cmd_wdata}),
  .i_bus_icb_cmd_wmask({dio_cmd_wmask,pio_cmd_wmask}),
  .i_bus_icb_rsp_valid({dio_rsp_valid,pio_rsp_valid}),
  .i_bus_icb_rsp_ready({dio_rsp_ready,pio_rsp_ready}),
  .i_bus_icb_rsp_err({dio_rsp_err,pio_rsp_err}),
  .i_bus_icb_rsp_rdata({dio_rsp_rdata,pio_rsp_rdata}),
  .o_icb_cmd_burst(),.o_icb_cmd_beat(),.o_icb_cmd_lock(),.o_icb_cmd_excl(),.o_icb_cmd_size(),.o_icb_cmd_usr(),
  .o_icb_rsp_excl_ok(1'b0),.o_icb_rsp_usr(1'b0),.i_bus_icb_rsp_excl_ok(),.i_bus_icb_rsp_usr(),
  .i_bus_icb_cmd_burst(4'b0),.i_bus_icb_cmd_beat(4'b0),.i_bus_icb_cmd_lock(2'b0),.i_bus_icb_cmd_excl(2'b0),.i_bus_icb_cmd_size(4'b0),.i_bus_icb_cmd_usr(2'b0),
  .clk(clk),.rst_n(rst_n)
 );
 sirv_gnrl_icb_arbt #(.AW(32),.DW(32),.ARBT_NUM(2),.ARBT_PTR_W(1),
  .ARBT_SCHEME(0),.FIFO_OUTS_NUM(1),.FIFO_CUT_READY(1),.ALLOW_0CYCL_RSP(1)) u_tcm_arb (
  .o_icb_cmd_valid(tcm_cmd_valid),
  .o_icb_cmd_ready(tcm_cmd_ready),
  .o_icb_cmd_addr(tcm_cmd_addr),
  .o_icb_cmd_read(tcm_cmd_read),
  .o_icb_cmd_wdata(tcm_cmd_wdata),
  .o_icb_cmd_wmask(tcm_cmd_wmask),
  .o_icb_rsp_valid(tcm_rsp_valid),
  .o_icb_rsp_ready(tcm_rsp_ready),
  .o_icb_rsp_err(tcm_rsp_err),
  .o_icb_rsp_rdata(tcm_rsp_rdata),
  .i_bus_icb_cmd_valid({dmem_cmd_valid,loader_cmd_valid}),
  .i_bus_icb_cmd_ready({dmem_cmd_ready,loader_cmd_ready}),
  .i_bus_icb_cmd_addr({dmem_cmd_addr,loader_cmd_addr}),
  .i_bus_icb_cmd_read({dmem_cmd_read,loader_cmd_read}),
  .i_bus_icb_cmd_wdata({dmem_cmd_wdata,loader_cmd_wdata}),
  .i_bus_icb_cmd_wmask({dmem_cmd_wmask,loader_cmd_wmask}),
  .i_bus_icb_rsp_valid({dmem_rsp_valid,loader_rsp_valid}),
  .i_bus_icb_rsp_ready({dmem_rsp_ready,loader_rsp_ready}),
  .i_bus_icb_rsp_err({dmem_rsp_err,loader_rsp_err}),
  .i_bus_icb_rsp_rdata({dmem_rsp_rdata,loader_rsp_rdata}),
  .o_icb_cmd_burst(),.o_icb_cmd_beat(),.o_icb_cmd_lock(),.o_icb_cmd_excl(),.o_icb_cmd_size(),.o_icb_cmd_usr(),
  .o_icb_rsp_excl_ok(1'b0),.o_icb_rsp_usr(1'b0),.i_bus_icb_rsp_excl_ok(),.i_bus_icb_rsp_usr(),
  .i_bus_icb_cmd_burst(4'b0),.i_bus_icb_cmd_beat(4'b0),.i_bus_icb_cmd_lock(2'b0),.i_bus_icb_cmd_excl(2'b0),.i_bus_icb_cmd_size(4'b0),.i_bus_icb_cmd_usr(2'b0),
  .clk(clk),.rst_n(rst_n)
 );
endmodule
