// PolarFire fabric-only integration; no MSS dependency and no Xilinx primitives.
// Board pin locations and voltage standards belong in a reviewed board PDC.
module polarfire_tmr_top (
  input wire clk_50mhz, input wire clk_32khz, input wire reset_n,
  input wire bootrom_n,
  input wire cpu_jtag_tck, cpu_jtag_tms, cpu_jtag_tdi,
  output wire cpu_jtag_tdo, output wire cpu_jtag_tdo_oe,
  inout wire [19:0] gpio_a, gpio_b,
  output wire qspi_sck, qspi_cs_n, inout wire [3:0] qspi_dq,
  output wire pmu_pad_reset, pmu_vdd_enable
);
  wire [31:0] a_out,a_oe,b_out,b_oe;
  wire [3:0] q_out,q_oe;
  for (genvar i=0;i<20;i=i+1) begin: pads
    assign gpio_a[i] = a_oe[i] ? a_out[i] : 1'bz;
    assign gpio_b[i] = b_oe[i] ? b_out[i] : 1'bz;
  end
  for (genvar i=0;i<4;i=i+1) begin: spi_pads
    assign qspi_dq[i] = q_oe[i] ? q_out[i] : 1'bz;
  end
  e203_soc_top u_soc (
    .hfextclk(clk_50mhz), .lfextclk(clk_32khz), .hfxoscen(), .lfxoscen(),
    .io_pads_jtag_TCK_i_ival(cpu_jtag_tck),
    .io_pads_jtag_TMS_i_ival(cpu_jtag_tms),
    .io_pads_jtag_TDI_i_ival(cpu_jtag_tdi),
    .io_pads_jtag_TDO_o_oval(cpu_jtag_tdo),
    .io_pads_jtag_TDO_o_oe(cpu_jtag_tdo_oe),
    .io_pads_gpioA_i_ival({12'b0,gpio_a}),
    .io_pads_gpioA_o_oval(a_out), .io_pads_gpioA_o_oe(a_oe),
    .io_pads_gpioB_i_ival({12'b0,gpio_b}),
    .io_pads_gpioB_o_oval(b_out), .io_pads_gpioB_o_oe(b_oe),
    .io_pads_qspi0_sck_o_oval(qspi_sck),
    .io_pads_qspi0_cs_0_o_oval(qspi_cs_n),
    .io_pads_qspi0_dq_0_i_ival(qspi_dq[0]), .io_pads_qspi0_dq_0_o_oval(q_out[0]), .io_pads_qspi0_dq_0_o_oe(q_oe[0]),
    .io_pads_qspi0_dq_1_i_ival(qspi_dq[1]), .io_pads_qspi0_dq_1_o_oval(q_out[1]), .io_pads_qspi0_dq_1_o_oe(q_oe[1]),
    .io_pads_qspi0_dq_2_i_ival(qspi_dq[2]), .io_pads_qspi0_dq_2_o_oval(q_out[2]), .io_pads_qspi0_dq_2_o_oe(q_oe[2]),
    .io_pads_qspi0_dq_3_i_ival(qspi_dq[3]), .io_pads_qspi0_dq_3_o_oval(q_out[3]), .io_pads_qspi0_dq_3_o_oe(q_oe[3]),
    .io_pads_aon_erst_n_i_ival(reset_n),
    .io_pads_dbgmode0_n_i_ival(1'b1), .io_pads_dbgmode1_n_i_ival(1'b1), .io_pads_dbgmode2_n_i_ival(1'b1),
    .io_pads_bootrom_n_i_ival(bootrom_n),
    .io_pads_aon_pmu_dwakeup_n_i_ival(1'b1),
    .io_pads_aon_pmu_padrst_o_oval(pmu_pad_reset),
    .io_pads_aon_pmu_vddpaden_o_oval(pmu_vdd_enable)
  );
endmodule
