// One clock input for vendor SmartDesign; LF is approximately 32.765 kHz.
module tmro_mss_lab_component(
 input wire pclk,reset_n,clk_50mhz,
 input wire [31:0] paddr,input wire psel,penable,pwrite,input wire [31:0]pwdata,
 output wire [31:0]prdata,output wire pready,pslverr,irq
);
 reg [9:0] divider;reg lfclk;
 always @(posedge clk_50mhz or negedge reset_n)
  if(!reset_n)begin divider<=0;lfclk<=0;end
  else if(divider==762)begin divider<=0;lfclk<=~lfclk;end
  else divider<=divider+1;
 // DUT clock = 50 MHz / 4 = 12.5 MHz: the TMR CPU does not close timing at 50 MHz.
 // The laboratory APB/IPC bridges are asynchronous to pclk by design. The port
 // of tmro_mss_lab_top keeps its historical name; it is the DUT clock.
 (* syn_preserve=1, syn_keep=1 *) reg core_clk;
 reg core_div;
 always @(posedge clk_50mhz or negedge reset_n)
  if(!reset_n)begin core_div<=0;core_clk<=0;end
  else begin core_div<=~core_div;if(core_div)core_clk<=~core_clk;end
 tmro_mss_lab_top u_lab(.pclk(pclk),.reset_n(reset_n),.clk_50mhz(core_clk),.clk_32khz(lfclk),
  .paddr(paddr),.psel(psel),.penable(penable),.pwrite(pwrite),.pwdata(pwdata),
  .prdata(prdata),.pready(pready),.pslverr(pslverr),.irq(irq));
endmodule
