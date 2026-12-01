`timescale 1ns/10ps
module tb_csr_lab;
 reg clk=0,rst_n=0;always #5 clk=~clk;
 reg fi_fire=0;reg [11:0] fi_address=0;reg [31:0] fi_mask=0;
 wire fi_ack,fi_error;wire [31:0] fi_pre,fi_post,read_csr_dat;
 reg csr_ena=0,csr_wr_en=0,csr_rd_en=0;reg [11:0] csr_idx=0;reg [31:0] wbck_csr_dat=0;
 reg [11:0] addresses[0:16];reg [31:0] masks[0:16];reg [31:0] saved;
 e203_exu_csr dut(.fi_fire(fi_fire),.fi_address(fi_address),.fi_mask(fi_mask),.fi_ack(fi_ack),.fi_error(fi_error),.fi_pre(fi_pre),.fi_post(fi_post),
 .csr_ena(csr_ena),.csr_wr_en(csr_wr_en),.csr_rd_en(csr_rd_en),.csr_idx(csr_idx),.wbck_csr_dat(wbck_csr_dat),.read_csr_dat(read_csr_dat),.clk(clk),.clk_aon(clk),.rst_n(rst_n),
.nonflush_cmt_ena('0),
.core_mhartid('0),
.ext_irq_r('0),
.sft_irq_r('0),
.tmr_irq_r('0),
.dcsr_r('0),
.dpc_r('0),
.dscratch_r('0),
.dbg_mode('0),
.dbg_stopcycle('0),
.cmt_badaddr('0),
.cmt_badaddr_ena('0),
.cmt_epc('0),
.cmt_epc_ena('0),
.cmt_cause('0),
.cmt_cause_ena('0),
.cmt_status_ena('0),
.cmt_instret_ena('0),
.cmt_mret_ena('0));
 task tick;@(posedge clk);#2;endtask
 task put(input [11:0] address,input [31:0] data);
  @(negedge clk);csr_ena=1;csr_wr_en=1;csr_idx=address;wbck_csr_dat=data;
  tick();@(negedge clk);csr_wr_en=0;csr_ena=0;
 endtask
 task mutate(input [11:0] address,input [31:0] mask,input bit invalid=0);
  @(negedge clk);fi_fire=1;fi_address=address;fi_mask=mask;tick();
  if(!fi_ack || fi_error!==invalid)$fatal(1,"TEST_FAIL CSR ACK/error %h",address);
  if(!invalid && fi_post!==(fi_pre^mask))$fatal(1,"TEST_FAIL CSR mutation %h pre=%h post=%h",address,fi_pre,fi_post);
  @(negedge clk);fi_fire=0;tick();
 endtask
 initial begin
  addresses='{12'h300,12'h304,12'h305,12'h340,12'h341,12'h342,12'h343,12'h344,12'hb00,12'hb80,12'hb02,12'hb82,12'hbff,12'hbfe,12'hbfd,12'hbf0,12'h340};
  masks='{32'h88,32'h888,32'h100,32'h8,32'h2,32'h80000001,32'h4,32'h888,32'h8,32'h10,32'h20,32'h40,32'h7,32'h3,32'h1,32'h1,32'h80000000};
  tick();rst_n=1;put(12'h340,32'h55aa33cc);
  for(integer i=0;i<17;i++)mutate(addresses[i],masks[i]);
  mutate(12'h301,1,1);mutate(12'h341,1,1);mutate(12'h300,2,1);mutate(12'h342,16,1);mutate(12'hfff,1,1);
  // Concurrent architectural write is applied before XOR.
  @(negedge clk);csr_ena=1;csr_wr_en=1;csr_idx=12'h340;wbck_csr_dat=32'h12345678;
  fi_fire=1;fi_address=12'h340;fi_mask=8;tick();
  if(fi_pre!==32'h12345678 || fi_post!==32'h12345670)$fatal(1,"TEST_FAIL CSR normal-write priority");
  @(negedge clk);fi_fire=0;csr_ena=0;csr_wr_en=0;rst_n=0;tick();
  if(fi_ack || fi_post!==0)$fatal(1,"TEST_FAIL CSR reset qualification");
  $display("TEST_PASS [CSR_LAB] 17 field mutations, masks/constants rejected, held storage, write collision and reset");$finish;
 end
 initial begin #100000;$fatal(1,"TEST_FAIL CSR timeout");end
endmodule
