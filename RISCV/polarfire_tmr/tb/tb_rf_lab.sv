`timescale 1ns/10ps
module tb_rf_lab;
 reg clk=0,rst_n=0;always #5 clk=~clk;
 wire lab_error;reg [1:0] lab_domain=0;reg [31:0] lab_address=0;
 reg lab_fire=0;reg[4:0]lab_reg=21;reg[31:0]lab_mask=8;
 wire lab_ack,lab_critical;wire[31:0]lab_pre,lab_post,lab_boot,lab_ready;
 reg wbck_dest_wen=0;reg[4:0]wbck_dest_idx=21;reg[31:0]wbck_dest_dat=0;
 wire[31:0]read_src1_dat,read_src2_dat,x1_r;
 e203_exu_regfile dut(.*,.read_src1_idx(5'd21),.read_src2_idx(5'd0),.test_mode(1'b0));
 task edge_tick;@(posedge clk);#2;endtask
 initial begin
  edge_tick();rst_n=1;@(negedge clk);wbck_dest_wen=1;wbck_dest_dat=32'h1234;edge_tick();
  @(negedge clk);wbck_dest_wen=0;lab_fire=1;edge_tick();
  if(read_src1_dat!==32'h123c || lab_pre!==32'h1234 || lab_post!==32'h123c || !lab_ack)$fatal(1,"TEST_FAIL held register mutation");
  @(negedge clk);wbck_dest_wen=1;wbck_dest_dat=32'hdeadbeef;lab_mask=32'h80000000;edge_tick();
  if(lab_pre!==32'hdeadbeef || lab_post!==32'h5eadbeef)$fatal(1,"TEST_FAIL normal-write collision priority");
  @(negedge clk);wbck_dest_wen=0;lab_reg=0;edge_tick();
  if(lab_ack || read_src2_dat!==0)$fatal(1,"TEST_FAIL x0 mutated");
  @(negedge clk);lab_reg=21;rst_n=0;edge_tick();
  if(read_src1_dat!==32'h5eadbeef || lab_ack)$fatal(1,"TEST_FAIL reset qualified mutation");
  $display("TEST_PASS [RF_LAB] held storage, write collision, x0 and reset qualification");$finish;
 end
endmodule
