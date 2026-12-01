`timescale 1ns/1ps
`include "e203_defines.v"
module tb_dtcm_ecc_ctrl;
 reg clk=0;always #5 clk=~clk;
 reg rst_n=0,valid=0,read=0,ready=0;
 reg [`E203_DTCM_ADDR_WIDTH-1:0] address=0;
 reg [31:0] data=0;reg [3:0] mask=0;
 wire cmd_ready,rsp_valid,rsp_err;wire [31:0] rsp_data;
 wire cs,we,ramclk,ce,ue,active;
 wire [`E203_DTCM_RAM_AW-1:0] addr;
 wire [3:0] wem;wire [31:0] din,dout;
 e203_dtcm_ctrl ctrl(
 .clk(clk),.rst_n(rst_n),.test_mode(1'b0),.tcm_cgstop(1'b0),.dtcm_active(active),
 .lsu2dtcm_icb_cmd_valid(valid),.lsu2dtcm_icb_cmd_ready(cmd_ready),
 .lsu2dtcm_icb_cmd_addr(address),.lsu2dtcm_icb_cmd_read(read),
 .lsu2dtcm_icb_cmd_wdata(data),.lsu2dtcm_icb_cmd_wmask(mask),
 .lsu2dtcm_icb_rsp_valid(rsp_valid),.lsu2dtcm_icb_rsp_ready(ready),
 .lsu2dtcm_icb_rsp_err(rsp_err),.lsu2dtcm_icb_rsp_rdata(rsp_data),
 .ext2dtcm_icb_cmd_valid(1'b0),.ext2dtcm_icb_cmd_ready(),
 .ext2dtcm_icb_cmd_addr({`E203_DTCM_ADDR_WIDTH{1'b0}}),.ext2dtcm_icb_cmd_read(1'b0),
 .ext2dtcm_icb_cmd_wdata(32'b0),.ext2dtcm_icb_cmd_wmask(4'b0),
 .ext2dtcm_icb_rsp_valid(),.ext2dtcm_icb_rsp_ready(1'b1),
 .ext2dtcm_icb_rsp_err(),.ext2dtcm_icb_rsp_rdata(),
 .dtcm_ram_cs(cs),.dtcm_ram_we(we),.dtcm_ram_addr(addr),.dtcm_ram_wem(wem),
 .dtcm_ram_din(din),.dtcm_ram_dout(dout),.dtcm_ecc_double(ue),.clk_dtcm_ram(ramclk));
 e203_dtcm_ram ram(.clk(ramclk),.rst_n(rst_n),.sd(1'b0),.ds(1'b0),.ls(1'b0),
 .cs(cs),.we(we),.addr(addr),.wem(wem),.din(din),.dout(dout),
 .ecc_raw(1'b0),.ecc_single(ce),.ecc_double(ue));
 integer checks=0;
 task txn(input bit rd,input [31:0] value,input [3:0] wm,input [31:0] expected,input bit error);
   @(negedge clk);valid=1;read=rd;address=0;data=value;mask=wm;ready=0;
   do @(posedge clk);while(!cmd_ready);
   @(negedge clk);valid=0;
   while(!rsp_valid)@(negedge clk);
   repeat(4)begin
     #1;if(!rsp_valid || rsp_err!==error || (rd && rsp_data!==expected))
       $fatal(1,"TEST_FAIL controller rd=%b data=%h err=%b expected=%h err=%b",rd,rsp_data,rsp_err,expected,error);
     checks++;@(negedge clk);
   end
   ready=1;@(posedge clk);@(negedge clk);ready=0;
 endtask
 initial begin
   repeat(3)@(negedge clk);rst_n=1;
   txn(0,32'h12345678,15,0,0);txn(1,0,0,32'h12345678,0);
   // A data-bit correction is transparent to LSU, including stalled response.
   ram.u_e203_dtcm_gnrl_ram.u_sirv_sim_ram.mem_r[0]^=1;
   txn(1,0,0,32'h12345678,0);
   if(ce!==1)$fatal(1,"TEST_FAIL missing corrected indication");
   // Two parity-bit errors leave payload unchanged but must raise bus error.
   txn(0,32'h12345678,15,0,0);
   ram.u_e203_dtcm_gnrl_ram.u_sirv_sim_ram.gen_ecc.check_r[0]^=3;
   txn(1,0,0,32'h12345678,1);
   // A store must not inherit the previous read's uncorrectable status.
   txn(0,32'h000000ab,1,0,0);txn(1,0,0,32'h123456ab,0);
   // ECC RAM contents persist across operational reset along with data.
   rst_n=0;repeat(3)@(negedge clk);rst_n=1;
   txn(1,0,0,32'h123456ab,0);
   $display("TEST_PASS [DTCM_ECC_CTRL] checks=%0d corrected reads, parity-only UE, read-response backpressure, masked store, reset retention",checks);$finish;
 end
 initial begin #100000;$fatal(1,"TEST_FAIL timeout");end
endmodule
