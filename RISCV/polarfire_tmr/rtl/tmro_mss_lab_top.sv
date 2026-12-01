// MSS FIC-facing laboratory component. The MSS, DDR, Ethernet and Linux
// remain in the vendor reference design, outside DUT reset.
module tmro_mss_lab_top(
 input wire pclk,reset_n, input wire clk_50mhz,clk_32khz,
 input wire [31:0] paddr, input wire psel,penable,pwrite,input wire [31:0] pwdata,
 output wire [31:0] prdata,output wire pready,pslverr,irq
);
 wire [2:0] lab_fire,lab_ack,lab_error,lab_critical;
 wire [1:0] lab_domain;wire [31:0] lab_address;
 wire [4:0] lab_reg;wire [31:0] lab_mask;
 wire [95:0] lab_pre,lab_post;
 wire [31:0] lab_boot,lab_ready,lab_monitor,lab_pc,lab_gpio_a,lab_gpio_b,lab_entry;
 wire lab_clk,lab_reset_n,lab_hold,lab_resume,lab_quiet,lab_irq,lab_started;
 wire lab_mem_valid,lab_mem_read,lab_mem_rsp_ready,lab_mem_ready,lab_mem_rsp_valid,lab_mem_error;
 wire [16:0] lab_mem_addr;wire [31:0] lab_mem_wdata,lab_mem_rdata;
 wire [31:0] gpio_input_a,gpio_input_b;
 wire [31:0] a_out,a_oe,b_out,b_oe;wire [3:0] q_out,q_oe;
 wire qspi_sck,qspi_cs_n,tdo,tdo_oe,pmu_pad_reset,pmu_vdd_enable,lab_dut_reset_n;
 wire dut_reset_n=reset_n & lab_dut_reset_n;
 // F-8: separate MSS page for IPC; retain the original FI register ABI.
 wire [31:0] fi_prdata,ipc_prdata;wire fi_ready,fi_error,fi_irq,ipc_ready,ipc_error,ipc_irq;
 wire [11:0] lab_ipc_addr;wire lab_ipc_sel,lab_ipc_enable,lab_ipc_write,lab_ipc_irq;
 wire [31:0] lab_ipc_wdata,lab_ipc_rdata;
 assign prdata=paddr[12]?ipc_prdata:fi_prdata;
 assign pready=paddr[12]?ipc_ready:fi_ready;
 assign pslverr=paddr[12]?ipc_error:fi_error;
 assign irq=fi_irq | ipc_irq;
 tmro_ipc ipc(.pclk(pclk),.reset_n(reset_n),.dclk(lab_clk),.dut_reset_n(lab_reset_n),
 .paddr({4'b0,paddr[11:0]}),.psel(psel && paddr[12]),.penable(penable),.pwrite(pwrite),.pwdata(pwdata),
 .prdata(ipc_prdata),.pready(ipc_ready),.pslverr(ipc_error),.host_irq(ipc_irq),.cpu_irq(lab_ipc_irq),
 .c_addr(lab_ipc_addr),.c_sel(lab_ipc_sel),.c_enable(lab_ipc_enable),.c_write(lab_ipc_write),
 .c_wdata(lab_ipc_wdata),.c_rdata(lab_ipc_rdata));
 tmro_fi_lab lab(
 .pclk(pclk),.reset_n(reset_n),.paddr(paddr[15:0]),.psel(psel && !paddr[12]),.penable(penable),.pwrite(pwrite),.pwdata(pwdata),
 .prdata(fi_prdata),.pready(fi_ready),.pslverr(fi_error),.irq(fi_irq),.dclk(lab_clk),
 .monitor(lab_monitor),.pc(lab_pc),.gpio_a(lab_gpio_a),.gpio_b(lab_gpio_b),.boot(lab_boot),.ready(lab_ready),
 .fire(lab_fire),.fi_domain(lab_domain),.fi_address(lab_address),.hook_error(lab_error),.rf_index(lab_reg),.xor_mask(lab_mask),.rf_ack(lab_ack),.rf_pre(lab_pre),.rf_post(lab_post),
 .lab_irq(lab_irq),.dut_reset_n(lab_dut_reset_n),.gpio_input_a(gpio_input_a),.gpio_input_b(gpio_input_b),
 .lab_started(lab_started),.lab_hold(lab_hold),.lab_resume(lab_resume),.lab_entry(lab_entry),.lab_quiet(lab_quiet),
 .lab_mem_valid(lab_mem_valid),.lab_mem_read(lab_mem_read),.lab_mem_rsp_ready(lab_mem_rsp_ready),
 .lab_mem_addr(lab_mem_addr),.lab_mem_wdata(lab_mem_wdata),.lab_mem_ready(lab_mem_ready),
 .lab_mem_rsp_valid(lab_mem_rsp_valid),.lab_mem_error(lab_mem_error),.lab_mem_rdata(lab_mem_rdata));
  e203_soc_top u_soc (
`include "tmro_fi_bus_connect.vh"
`include "tmro_fi_observe_connect.vh"
 .lab_mem_valid(lab_mem_valid),.lab_mem_read(lab_mem_read),.lab_mem_rsp_ready(lab_mem_rsp_ready),
 .lab_mem_addr(lab_mem_addr),.lab_mem_wdata(lab_mem_wdata),.lab_mem_ready(lab_mem_ready),
 .lab_mem_rsp_valid(lab_mem_rsp_valid),.lab_mem_error(lab_mem_error),.lab_mem_rdata(lab_mem_rdata),
    .hfextclk(clk_50mhz), .lfextclk(clk_32khz), .hfxoscen(), .lfxoscen(),
    .io_pads_jtag_TCK_i_ival(1'b0),
    .io_pads_jtag_TMS_i_ival(1'b1),
    .io_pads_jtag_TDI_i_ival(1'b0),
    .io_pads_jtag_TDO_o_oval(tdo),
    .io_pads_jtag_TDO_o_oe(tdo_oe),
    .io_pads_gpioA_i_ival(gpio_input_a),
    .io_pads_gpioA_o_oval(a_out), .io_pads_gpioA_o_oe(a_oe),
    .io_pads_gpioB_i_ival(gpio_input_b),
    .io_pads_gpioB_o_oval(b_out), .io_pads_gpioB_o_oe(b_oe),
    .io_pads_qspi0_sck_o_oval(qspi_sck),
    .io_pads_qspi0_cs_0_o_oval(qspi_cs_n),
    .io_pads_qspi0_dq_0_i_ival(1'b1), .io_pads_qspi0_dq_0_o_oval(q_out[0]), .io_pads_qspi0_dq_0_o_oe(q_oe[0]),
    .io_pads_qspi0_dq_1_i_ival(1'b1), .io_pads_qspi0_dq_1_o_oval(q_out[1]), .io_pads_qspi0_dq_1_o_oe(q_oe[1]),
    .io_pads_qspi0_dq_2_i_ival(1'b1), .io_pads_qspi0_dq_2_o_oval(q_out[2]), .io_pads_qspi0_dq_2_o_oe(q_oe[2]),
    .io_pads_qspi0_dq_3_i_ival(1'b1), .io_pads_qspi0_dq_3_o_oval(q_out[3]), .io_pads_qspi0_dq_3_o_oe(q_oe[3]),
    .io_pads_aon_erst_n_i_ival(dut_reset_n),
    .io_pads_dbgmode0_n_i_ival(1'b1), .io_pads_dbgmode1_n_i_ival(1'b1), .io_pads_dbgmode2_n_i_ival(1'b1),
    .io_pads_bootrom_n_i_ival(1'b1),
    .io_pads_aon_pmu_dwakeup_n_i_ival(1'b1),
    .io_pads_aon_pmu_padrst_o_oval(pmu_pad_reset),
    .io_pads_aon_pmu_vddpaden_o_oval(pmu_vdd_enable)
  );
endmodule
