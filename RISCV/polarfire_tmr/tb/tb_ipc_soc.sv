// DSCALE=1 keeps the original clocks; run_lab_tests.py --board-clocks sets 14.
// LAB is the tmro_mss_lab_top instance; DSCALE stretches the global timeout.
`ifdef TMRO_COMPONENT
 `define LAB dut.u_lab
 `define DSCALE 20
 // Real LF/DUT ratio is 381.5 (5 in the other modes), so polls on LF-paced
 // boot and reset sequences need a larger bound.
 `define PSCALE 100
`else
 `define LAB dut
 `define PSCALE 1
 `ifdef TMRO_BOARD_CLOCKS
  `define DSCALE 14
  `define SLOW_DCLK_HALF 28
 `else
  `define DSCALE 1
  `define SLOW_DCLK_HALF 5
 `endif
`endif
`timescale 1ns/10ps
module tb_ipc_soc;
reg pclk=0,reset_n=0,clk_50mhz=0,clk_32khz=0;
`ifndef TMRO_COMPONENT
always #7 pclk=~pclk;always #(2*`DSCALE) clk_50mhz=~clk_50mhz;always #(10*`DSCALE) clk_32khz=~clk_32khz;
`endif
reg[31:0]paddr=0,pwdata=0;reg psel=0,penable=0,pwrite=0;
wire[31:0]prdata;wire pready,pslverr,irq;
reg[31:0] v,epoch,boot_before;reg[31:0] image[0:16383],tx[0:8],rx[0:8];
integer fd,scan,n=0,tries,checks=0,responses=0,trace;
bit recovered=0,doorbell_seen=0;
`ifdef TMRO_COMPONENT
`include "tmro_component_clocks.vh"
`else
tmro_mss_lab_top dut(.*);
`endif
always @(posedge `LAB.lab_clk)begin
 if(`LAB.lab_monitor[5])recovered<=1;
 if(`LAB.lab_ipc_irq)begin
  doorbell_seen<=1;
  if(!`LAB.u_soc.u_e203_subsys_top.u_e203_subsys_main.gpioB_irq)$fatal(1,"TEST_FAIL IPC doorbell disconnected from shared PLIC source");
 end
end
task check(input[31:0]actual,wanted);checks++;if(actual!==wanted)$fatal(1,"TEST_FAIL check %0d actual=%h expected=%h",checks,actual,wanted);endtask
task apb(input bit wr,input[31:0]a,d,input bit fail=0);
 @(negedge pclk);paddr=a;pwdata=d;pwrite=wr;psel=1;penable=0;
 @(negedge pclk);penable=1;do @(posedge pclk);while(!pready);
 if(pslverr!==fail)$fatal(1,"TEST_FAIL APB %h expected_error=%b actual=%b",a,fail,pslverr);
 v=prdata;@(negedge pclk);penable=0;psel=0;
endtask
task wr(input[31:0]a,d);apb(1,a,d);endtask
task rd(input[31:0]a);apb(0,a,0);endtask
task memop(input[16:0]a,input[31:0]d,input bit read_op);
 wr('hb0,a);wr('hb4,d);wr('hb8,read_op);tries=0;
 do begin rd('hbc);tries++;if(tries>1000*`PSCALE)$fatal(1,"TEST_FAIL loader timeout");end while(v[0]);
 if(v[2])$fatal(1,"TEST_FAIL loader error");
endtask
// Independent bit-serial CRC implementation over 32 bytes, least-significant byte first.
function automatic[31:0] crc(input bit incoming);
 reg[31:0]c;reg[7:0]b;c=32'hffffffff;
 for(integer i=0;i<32;i++)begin
  b=incoming?rx[i/4]>>(8*(i%4)):tx[i/4]>>(8*(i%4));c=c^{24'b0,b};
  repeat(8)c=c[0]?(c>>1)^32'hedb88320:c>>1;
 end
 return ~c;
endfunction
task send(input[31:0]seq,op,len,input bit corrupt=0,input bit full=0);
 tx[0]=epoch;tx[1]=seq;tx[2]=op;tx[3]=len;tx[4]=1;tx[5]=2;tx[6]=32'hffffffff;tx[7]=5;tx[8]=crc(0)^(corrupt?1:0);
 for(integer w=0;w<9;w++)wr('h1040+w*4,tx[w]);
 apb(1,'h1018,epoch);
 if(full)begin rd('h1024);check(v&2,2);end
endtask
task receive(input[31:0]seq,op,len,first);
 tries=0;do begin rd('h100c);tries++;if(tries>10000*`PSCALE)$fatal(1,"TEST_FAIL response timeout seq=%d pc=%h",seq,`LAB.lab_pc);end while(!v[2]);
 for(integer w=0;w<9;w++)begin rd('h1080+w*4);rx[w]=v;end
 check(rx[0],epoch);check(rx[1],seq);check(rx[2],op);check(rx[3],len);check(rx[4],first);check(rx[8],crc(1));
 if(op==32'h80000001 && len==16)begin check(rx[5],2);check(rx[6],32'hffffffff);check(rx[7],5);end
 wr('h1020,seq);wr('h101c,epoch);responses++;
 $fwrite(trace,"%0t,%0d,%0d,%08h,%0d,%08h\n",$time,epoch,seq,op,len,rx[4]);$fflush(trace);
endtask
task sync_link;
 rd('h1008);epoch=v;wr('h1010,epoch);wr('h1014,1);tries=0;
 do begin rd('h100c);tries++;if(tries>5000*`PSCALE)$fatal(1,"TEST_FAIL firmware IPC sync pc=%h status=%h",`LAB.lab_pc,v);end while(!v[0]);
endtask
initial begin
 $timeformat(-9,2,"",0);
 fd=$fopen("program.hex","r");while(!$feof(fd))begin scan=$fscanf(fd,"%h",image[n]);if(scan==1)n++;end $fclose(fd);
 trace=$fopen("messages.csv","w");$fwrite(trace,"time_ns,epoch,seq,operation,length,data0\n");
 #100;reset_n=1;tries=0;
 do begin rd('hc4);tries++;if(tries>3000*`PSCALE)$fatal(1,"TEST_FAIL initial hold");end while(v[1:0]!=3);
 $display("[IPC_SOC] quiet at %t after %0d polls",$time,tries);
 for(integer i=0;i<n;i++)begin memop(i*4,image[i],0);memop(i*4,0,1);rd('hc0);check(v,image[i]);end
 memop('h10000,0,0);wr('hc8,32'h80000000);wr('hc4,2);
 tries=0;do begin rd('h50);tries++;if(tries>5000*`PSCALE)$fatal(1,"TEST_FAIL boot pc=%h",`LAB.lab_pc);end while(v!==32'h1234);
 rd('h1000);check(v,32'h54495043);sync_link();
 send(1,1,16);receive(1,32'h80000001,16,1);
 send(2,2,16);receive(2,32'h80000002,4,7);
 send(3,3,0);receive(3,32'h80000003,4,2);
 send(2,2,16);receive(2,32'hc0000002,4,2); // duplicate, not executed
 send(4,3,0);receive(4,32'h80000003,4,2);
 send(5,2,16,1);receive(5,32'hc0000002,4,1); // bad CRC, sequence can be retried explicitly
 send(5,2,16);receive(5,32'h80000002,4,7);
 send(6,99,0);receive(6,32'hc0000063,4,3);
 send(7,3,0);receive(7,32'h80000003,4,3);
 send(8,2,3);receive(8,32'hc0000002,4,4);
 send(9,3,0);receive(9,32'h80000003,4,3);
 send(10,1,0);receive(10,32'h80000001,0,1);
 // Backpressure: responses fill; further requests stay queued without loss.
 for(integer i=11;i<15;i++)send(i,1,16);
 tries=0;do begin rd('h100c);tries++;if(tries>10000*`PSCALE)$fatal(1,"TEST_FAIL full response queue");end while(v[23:16]!=4);
 for(integer i=15;i<19;i++)send(i,1,16);
 send(19,1,16,0,1);wr('h1024,'1);
 for(integer i=11;i<19;i++)receive(i,32'h80000001,16,1);
 send(19,1,16);receive(19,32'h80000001,16,1);
 // One stored RF fault during continued application execution; IPC epoch survives restore.
 wr(8,4);wr(16,1);wr(32,32'h1500);wr(36,8);wr(8,1);
 send(20,2,16);receive(20,32'h80000002,4,7);
 rd(12);if(v[2] || v[11:10]!=1)$fatal(1,"TEST_FAIL RF mutation not acknowledged status=%h",v);
 tries=0;do begin rd('h58);tries++;if(tries>10000*`PSCALE)$fatal(1,"TEST_FAIL no RF recovery");end while(!recovered);
 rd('h1008);check(v,epoch);rd('h100c);check(v[23:16],0);
 // Discard an unconsumed old reply on operational reset; fresh firmware re-synchronizes.
 send(21,1,16);tries=0;do begin rd('h100c);tries++;if(tries>10000*`PSCALE)$fatal(1,"TEST_FAIL pending reply");end while(!v[2]);
 rd('h54);boot_before=v;wr(8,8);
 tries=0;do begin rd('h1008);tries++;if(tries>3000*`PSCALE)$fatal(1,"TEST_FAIL epoch did not change");end while(v==epoch);
 check(v,epoch+1);
 tries=0;do begin rd('h54);tries++;if(tries>10000*`PSCALE)$fatal(1,"TEST_FAIL reboot");end while(v!==boot_before+1);
 sync_link();rd('h100c);check(v[23:16],0);
 send(1,3,0);receive(1,32'h80000003,4,0);
 check(doorbell_seen,1);rd('h1024);check(v,0);
 $fclose(trace);
 $display("TEST_PASS [IPC_SOC] checks=%0d responses=%0d real 3-core firmware, CRC/seq/length rejection, bounded duplex queues, PLIC notification, RF recovery and operational reset epochs",checks,responses);$finish;
end
initial begin #(10000000*`DSCALE);$fatal(1,"TEST_FAIL global timeout");end
endmodule
