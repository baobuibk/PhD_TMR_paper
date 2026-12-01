// DSCALE=1 keeps the original clocks; run_lab_tests.py --board-clocks sets 14.
// LAB is the tmro_mss_lab_top instance; DSCALE stretches the global timeout.
`ifdef TMRO_COMPONENT
 `define LAB dut.u_lab
 `define DSCALE 20
`else
 `define LAB dut
 `ifdef TMRO_BOARD_CLOCKS
  `define DSCALE 14
  `define SLOW_DCLK_HALF 28
 `else
  `define DSCALE 1
  `define SLOW_DCLK_HALF 5
 `endif
`endif
`timescale 1ns/10ps
module tb_lab_soc;
reg pclk=0,reset_n=0,clk_50mhz=0,clk_32khz=0;
`ifndef TMRO_COMPONENT
always #7 pclk=~pclk;always #(2*`DSCALE) clk_50mhz=~clk_50mhz;always #(10*`DSCALE) clk_32khz=~clk_32khz;
`endif
reg [31:0] paddr=0;reg psel=0,penable=0,pwrite=0;reg[31:0]pwdata=0;
wire [31:0] prdata;wire pready,pslverr,irq;reg [31:0]v;
reg [31:0] program_words[0:63];integer tries,fd;reg[31:0]flags;
`ifdef TMRO_COMPONENT
`include "tmro_component_clocks.vh"
`else
tmro_mss_lab_top dut(.*);
`endif
task apb(input bit wr,input[31:0]a,input[31:0]d,output[31:0]result);
 @(negedge pclk);paddr=a;pwdata=d;pwrite=wr;psel=1;penable=0;
 @(negedge pclk);penable=1;
 do @(posedge pclk);while(!pready);
 if(pslverr)$fatal(1,"TEST_FAIL APB %h",a);
 result=prdata;@(negedge pclk);penable=0;psel=0;
endtask
task wr(input[31:0]a,input[31:0]d);apb(1,a,d,v);endtask
task rd(input[31:0]a);apb(0,a,0,v);endtask
task memop(input bit read_op,input[16:0]addr,input[31:0]data);
 wr('hb0,addr);wr('hb4,data);wr('hb8,read_op);
 do rd('hbc);while(v[0]);
 if(v[2])$fatal(1,"TEST_FAIL TCM transaction");
endtask
initial begin
 for(integer i=0;i<64;i++)program_words[i]=32'h00000013;
 $readmemh("program.hex",program_words);
 #100;reset_n=1;rd(0);if(v!=32'h54464931)$fatal(1,"TEST_FAIL id");
 do rd('hc4);while(v[1:0]!=3);
 for(integer i=0;i<64;i++)memop(0,i*4,program_words[i]);
 memop(1,0,0);rd('hc0);if(v!==program_words[0])$fatal(1,"TEST_FAIL ITCM readback");
 memop(0,17'h10020,32'habcd1234);memop(1,17'h10020,0);rd('hc0);if(v!==32'habcd1234)$fatal(1,"TEST_FAIL DTCM readback");
 wr('hc8,32'h80000000);wr('hc4,2);
 tries=0;do begin rd('h50);tries++;if(tries>3000)$fatal(1,"TEST_FAIL firmware did not start");end while(v!==32'h1234);
 wr(8,4);wr(16,6);wr(32,32'h1500);wr(36,8);wr(48,32'h1501);wr(52,16);wr(56,8);wr(8,1);
 do rd(12);while(v[0]);if(v[2] || v[11:10]!=2)$fatal(1,"TEST_FAIL FI %h",v);
 tries=0;do begin rd('h58);tries++;if(tries>500)$fatal(1,"TEST_FAIL no safe reset");end while(!v[6]);
 if(`LAB.lab.injected!=2)$fatal(1,"TEST_FAIL lost lab state during DUT reset");
 fd=$fopen("events.hex","w");rd(72);
 while(v!==0)begin
  for(integer j=0;j<8;j++)begin rd('h80+j*4);if($isunknown(v))$fatal(1,"TEST_FAIL unknown event word %h",v);$fwrite(fd,"%08h ",v);end
  $fwrite(fd,"\n");wr('ha0,1);rd(72);
 end
 $fclose(fd);rd(0);if(v!=32'h54464931)$fatal(1,"TEST_FAIL collector reset");
 $display("TEST_PASS [LAB_SOC] APB-loaded ITCM/DTCM, CPU execution, two stored RF mutations, fail-safe, retained capture");$finish;
end
initial begin #(2000000*`DSCALE);$fatal(1,"TEST_FAIL global timeout");end
endmodule
