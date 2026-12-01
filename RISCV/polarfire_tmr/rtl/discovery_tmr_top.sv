// SPDX-License-Identifier: Apache-2.0
// MPFS-DISCO-KIT standalone Bank-0 bring-up. See boards/discovery/README.md.
module discovery_tmr_top (
 input wire ref_clk_50mhz,
 input wire reset_button_n,
 input wire uart_rx,
 output wire uart_tx,
 output wire [6:0] leds
);
 wire fabric_por_n,hsio_active,sram_ready,usram_ready,uic_ready;
 INIT u_init (.FABRIC_POR_N(fabric_por_n),.HSIO_ACTIVE(hsio_active),
  .SRAM_INIT_DONE(sram_ready),.USRAM_INIT_DONE(usram_ready),.UIC_INIT_DONE(uic_ready),
  .GPIO_ACTIVE(),.PCIE_INIT_DONE(),.RFU());
 (* async_reg="true", syn_preserve=1 *) reg [1:0] clock_reset_sync;
 always @(posedge ref_clk_50mhz or negedge fabric_por_n)begin
  if(!fabric_por_n)clock_reset_sync<=0;
  else clock_reset_sync<={clock_reset_sync[0],1'b1};
 end
 wire clock_reset_n=clock_reset_sync[1];
 (* syn_preserve=1, syn_keep=1 *) reg core_clk;
 (* syn_preserve=1, syn_keep=1 *) reg lf_clk;
 reg core_div;
 reg [9:0] lf_div;
 always @(posedge ref_clk_50mhz or negedge clock_reset_n)begin
  if(!clock_reset_n)begin core_div<=0;core_clk<=0;lf_div<=0;lf_clk<=0;end
  else begin
   core_div<=~core_div;
   if(core_div)core_clk<=~core_clk;
   if(lf_div==762)begin lf_div<=0;lf_clk<=~lf_clk;end
   else lf_div<=lf_div+1'b1;
  end
 end
 wire ready=fabric_por_n && hsio_active && sram_ready && usram_ready && uic_ready;
 (* async_reg="true", syn_preserve=1 *) reg [1:0] reset_sync;
 wire reset_request_n=ready && reset_button_n;
 always @(posedge ref_clk_50mhz or negedge reset_request_n)begin
  if(!reset_request_n)reset_sync<=0;
  else reset_sync<={reset_sync[0],1'b1};
 end
 reg [15:0] reset_delay;
 always @(posedge ref_clk_50mhz or negedge reset_sync[1])begin
  if(!reset_sync[1])reset_delay<=0;
  else if(!(&reset_delay))reset_delay<=reset_delay+1'b1;
 end
 // Registered so the 16-bit decode cannot glitch the SoC's asynchronous reset.
 (* syn_preserve=1, syn_keep=1 *) reg soc_reset_n;
 always @(posedge ref_clk_50mhz or negedge reset_sync[1])begin
  if(!reset_sync[1])soc_reset_n<=0;
  else soc_reset_n<=&reset_delay;
 end
 wire [31:0] a_out,a_oe,b_out,b_oe;
 assign uart_tx=a_oe[17] ? a_out[17] : 1'b1;
 assign leds=b_out[6:0] & b_oe[6:0];
 e203_soc_top #(.SAFE_GPIOA_VALUE(32'h00020000),.SAFE_GPIOA_OE(32'h00020000),
  .SAFE_GPIOB_VALUE(0),.SAFE_GPIOB_OE(32'h7f)) u_soc (
 .hfextclk(core_clk),.lfextclk(lf_clk),.hfxoscen(),.lfxoscen(),
 .io_pads_jtag_TCK_i_ival(1'b0),.io_pads_jtag_TMS_i_ival(1'b1),.io_pads_jtag_TDI_i_ival(1'b0),
 .io_pads_jtag_TDO_o_oval(),.io_pads_jtag_TDO_o_oe(),
 .io_pads_gpioA_i_ival({15'b0,uart_rx,16'b0}),.io_pads_gpioA_o_oval(a_out),.io_pads_gpioA_o_oe(a_oe),
 .io_pads_gpioB_i_ival(32'b0),.io_pads_gpioB_o_oval(b_out),.io_pads_gpioB_o_oe(b_oe),
 .io_pads_qspi0_sck_o_oval(),.io_pads_qspi0_cs_0_o_oval(),
 .io_pads_qspi0_dq_0_i_ival(1'b1),.io_pads_qspi0_dq_0_o_oval(),.io_pads_qspi0_dq_0_o_oe(),
 .io_pads_qspi0_dq_1_i_ival(1'b1),.io_pads_qspi0_dq_1_o_oval(),.io_pads_qspi0_dq_1_o_oe(),
 .io_pads_qspi0_dq_2_i_ival(1'b1),.io_pads_qspi0_dq_2_o_oval(),.io_pads_qspi0_dq_2_o_oe(),
 .io_pads_qspi0_dq_3_i_ival(1'b1),.io_pads_qspi0_dq_3_o_oval(),.io_pads_qspi0_dq_3_o_oe(),
 .io_pads_aon_erst_n_i_ival(soc_reset_n),
 .io_pads_dbgmode0_n_i_ival(1'b1),.io_pads_dbgmode1_n_i_ival(1'b1),.io_pads_dbgmode2_n_i_ival(1'b1),
 .io_pads_bootrom_n_i_ival(1'b0),.io_pads_aon_pmu_dwakeup_n_i_ival(1'b1),
 .io_pads_aon_pmu_padrst_o_oval(),.io_pads_aon_pmu_vddpaden_o_oval());
endmodule
