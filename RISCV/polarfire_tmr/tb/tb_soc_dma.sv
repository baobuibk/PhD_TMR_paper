`timescale 1ns/10ps
module tb_soc_dma;
 reg clk=0,rst_n=0,kill=0;always #5 clk=~clk;
 reg cfg_cmd_valid=0,cfg_cmd_read=0,cfg_rsp_ready=1;
 reg [31:0]cfg_cmd_addr=0,cfg_cmd_wdata=0;reg[3:0]cfg_cmd_wmask=15;
 wire cfg_cmd_ready,cfg_rsp_valid,cfg_rsp_err;wire[31:0]cfg_rsp_rdata;
 wire cmd_valid,cmd_read,rsp_ready,irq;wire[31:0]cmd_addr,cmd_wdata;wire[3:0]cmd_wmask;
 reg rsp_valid=0,rsp_err=0;reg[31:0]rsp_rdata=0;
 reg stall=0,hold_response=0,inject_error=0,pending=0;integer delay_count=0,ticks=0,commands=0,writes=0;
 wire cmd_ready=!stall && !pending && !rsp_valid && ticks%4!=0;
 reg[31:0]mem[0:16383];reg[31:0]sink=0;reg[31:0]v;integer baseline,before_writes;
 tmro_icb_dma dut(.*);
 always @(posedge clk) begin
  if(!rst_n)begin rsp_valid<=0;pending<=0;ticks<=0;commands<=0;writes<=0;end
  else begin
   ticks<=ticks+1;
   if(rsp_valid && rsp_ready)rsp_valid<=0;
   if(cmd_valid && cmd_ready)begin
    commands<=commands+1;pending<=1;delay_count<=1+ticks%5;rsp_err<=inject_error;
    if(cmd_wmask!=15 || cmd_addr[1:0]!=0)$fatal(1,"TEST_FAIL unaligned DMA command");
    if(cmd_read)rsp_rdata<=cmd_addr[31:16]==16'h9000 ? mem[cmd_addr[15:2]] : 32'h76543210;
    else if(!inject_error)begin
     writes<=writes+1;
     if(cmd_addr[31:16]==16'h9000)mem[cmd_addr[15:2]]<=cmd_wdata;else sink<=cmd_wdata;
    end
   end
   if(pending && !hold_response)begin
    if(delay_count==0)begin pending<=0;rsp_valid<=1;end
    else delay_count<=delay_count-1;
   end
  end
 end
 task cfg(input bit read_op,input[31:0]addr,input[31:0]data,input bit expected_error=0,input[3:0]mask=15);
  @(negedge clk);cfg_cmd_valid=1;cfg_cmd_read=read_op;cfg_cmd_addr=addr;cfg_cmd_wdata=data;cfg_cmd_wmask=mask;
  do @(posedge clk);while(!cfg_cmd_ready);
  @(negedge clk);cfg_cmd_valid=0;
  do @(posedge clk);while(!cfg_rsp_valid);
  v=cfg_rsp_rdata;if(cfg_rsp_err!==expected_error)$fatal(1,"TEST_FAIL config response %h error=%b",addr,cfg_rsp_err);
  @(negedge clk);
 endtask
 task setup(input[31:0]src,input[31:0]dst,input[31:0]words,input[31:0]ctrl=15);
  cfg(0,12,src);cfg(0,16,dst);cfg(0,20,words);cfg(0,4,ctrl);
 endtask
 task finished(input[3:0]expected);
  do cfg(1,8,0);while(v[0]);
  if(v[3:0]!==expected)$fatal(1,"TEST_FAIL DMA status %h expected=%h",v,expected);
 endtask
 initial begin
  for(integer i=0;i<16384;i++)mem[i]=32'h12340000+i;
  repeat(4)@(negedge clk);rst_n=1;
  cfg(1,0,0);if(v!=32'h54444d31)$fatal(1,"TEST_FAIL ID");
  setup('h90000100,'h90000200,16);finished(2);
  for(integer i=0;i<16;i++)if(mem[128+i]!==32'h12340040+i)$fatal(1,"TEST_FAIL copy data");
  if(!irq)$fatal(1,"TEST_FAIL missing IRQ");cfg(0,8,2);if(irq)$fatal(1,"TEST_FAIL sticky IRQ clear");
  // Fixed FIFO destination and fixed FIFO source, with randomized stalls.
  setup('h90000100,'h10024018,4,7);finished(2);if(sink!==32'h12340043)$fatal(1,"TEST_FAIL FIFO destination");
  setup('h10013000,'h90000400,4,11);finished(2);
  for(integer i=0;i<4;i++)if(mem[256+i]!==32'h76543210)$fatal(1,"TEST_FAIL FIFO source");
  // Reject bad descriptors/partial config before issuing any bus operation.
  baseline=commands;
  setup('h90000101,'h90000200,1);finished(4);
  setup('h90000100,'h0c000000,1);finished(4);
  setup('h90000100,'h90000200,0);finished(4);
  setup('h90000100,'h90000200,16385);finished(4);
  cfg(0,12,0,1,1);cfg(1,32,0,1);
  if(commands!=baseline)$fatal(1,"TEST_FAIL invalid descriptor issued command");
  // Check the end of the permitted TCM window on each word.
  setup('h9000fffc,'h90000500,2);finished(4);
  if(mem[320]!==32'h12343fff)$fatal(1,"TEST_FAIL boundary first word");
  inject_error=1;setup('h90000100,'h90000200,1);finished(4);inject_error=0;
  // Software abort with an accepted read outstanding: drain response, no write.
  hold_response=1;setup('h90000100,'h90000200,16);
  wait(dut.state==2);before_writes=writes;
  cfg(0,12,'h90000200,1);cfg(0,4,16);hold_response=0;finished(8);
  if(writes!=before_writes)$fatal(1,"TEST_FAIL write after software abort");
  // Fail-safe at every engine bus phase. Accepted writes may complete, but no new command follows kill.
  for(integer phase=1;phase<=4;phase++)begin
   setup('h90000100,'h90000200,16);
   wait(dut.state==phase);
   @(negedge clk);kill=1;baseline=commands;
   repeat(30)@(negedge clk);
   if(commands!=baseline)$fatal(1,"TEST_FAIL command after kill phase=%0d",phase);
   finished(8);kill=0;
  end
  // A stuck bus is contained by kill, but reset is required to recover it.
  hold_response=1;setup('h90000100,'h90000200,1);wait(dut.state==2);
  @(negedge clk);kill=1;
  repeat(10)@(negedge clk);if(cmd_valid)$fatal(1,"TEST_FAIL stuck target containment");
  rst_n=0;repeat(4)@(negedge clk);hold_response=0;kill=0;rst_n=1;
  cfg(1,8,0);if(v!=0)$fatal(1,"TEST_FAIL reset status");
  $display("TEST_PASS [SOC_DMA] memory/FIFO transfers, backpressure, config guards, range boundary, bus error, abort, four fail-safe phases and reset");$finish;
 end
 initial begin #1000000;$fatal(1,"TEST_FAIL global timeout state=%0d",dut.state);end
endmodule
