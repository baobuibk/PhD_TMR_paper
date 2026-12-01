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
module tb_lab_pi;
reg pclk=0,reset_n=0,clk_50mhz=0,clk_32khz=0;
`ifndef TMRO_COMPONENT
always #7 pclk=~pclk;always #(2*`DSCALE) clk_50mhz=~clk_50mhz;always #(10*`DSCALE) clk_32khz=~clk_32khz;
`endif
reg [31:0] paddr=0;reg psel=0,penable=0,pwrite=0;reg[31:0]pwdata=0;
wire [31:0] prdata;wire pready,pslverr,irq;reg [31:0]v;
reg [31:0] program_words[0:4095];integer tries,fd,word_count,image_fd,scan,expected,integral,error_term,checksum;reg is_double,is_baseline,is_csr;reg[31:0]flags;
integer mem_fd,meta_fd,event_count;reg [31:0] initial_boot,final_boot,reload_seed;
reg recovery_seen=0;
always @(posedge `LAB.clk_50mhz)if(!reset_n)recovery_seen<=0;else if(`LAB.lab_monitor[5])recovery_seen<=1;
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
 word_count=0;image_fd=$fopen("program.hex","r");
 while(!$feof(image_fd))begin scan=$fscanf(image_fd,"%h",program_words[word_count]);if(scan==1)word_count++;end
 $fclose(image_fd);is_double=$test$plusargs("DOUBLE");is_baseline=$test$plusargs("BASELINE");is_csr=$test$plusargs("CSR");
 #100;reset_n=1;rd(0);if(v!=32'h54464931)$fatal(1,"TEST_FAIL id");
 tries=0;do begin rd('hc4);tries++;if(tries>2000*`PSCALE)$fatal(1,"TEST_FAIL initial quiet absent status=%h",v);end while(v[1:0]!=3);
 $display("[LAB_PI] quiet at %t after %0d polls",$time,tries);
 for(integer i=0;i<word_count;i++)memop(0,i*4,program_words[i]);
 for(integer i=0;i<word_count;i++)begin
  memop(1,i*4,0);rd('hc0);if(v!==program_words[i])$fatal(1,"TEST_FAIL ITCM readback word %0d",i);
 end
 memop(0,17'h10020,32'habcd1234);memop(1,17'h10020,0);rd('hc0);if(v!==32'habcd1234)$fatal(1,"TEST_FAIL DTCM readback");
 memop(0,17'h10000,0);
 $display("[LAB_PI] image loaded at %t",$time);wr('hc8,32'h80000000);wr('hc4,2);
 tries=0;do begin rd('h50);tries++;if(tries>3000*`PSCALE)$fatal(1,"TEST_FAIL firmware did not start");end while(v!==32'h1234);
 if($test$plusargs("RELOAD"))begin
  // A second launch retains old RF READY. Qualify the new boot counter too.
  wr('hc4,1);do rd('hc4);while(v[1:0]!=3);
  rd('h50);$display("[LAB_PI] held READY=%h",v);
  rd('h54);reload_seed=(v<32'hfffffffd) ? v+1 : 0;
  for(integer i=0;i<word_count;i++)begin
   memop(0,i*4,program_words[i]);memop(1,i*4,0);rd('hc0);
   if(v!==program_words[i])$fatal(1,"TEST_FAIL reload readback");
  end
  memop(0,17'h10000,reload_seed);wr('hc8,32'h80000000);wr('hc4,2);
  tries=0;do begin rd('h54);tries++;if(tries>3000*`PSCALE)$fatal(1,"TEST_FAIL fresh boot absent");end while(v!==reload_seed+1);
  tries=0;do begin rd('h50);tries++;if(tries>3000*`PSCALE)$fatal(1,"TEST_FAIL fresh READY absent");end while(v!==32'h1234);
 end
 if(is_csr)begin wr('hd0,1);wr('hd4,'h340);wr('hd8,'h340);end
 rd('h54);initial_boot=v;
 $display("[LAB_PI] ready at %t",$time);wr(8,4);wr(16,is_baseline?4:is_double?6:5);wr(32,32'h1500);wr(36,8);wr(48,32'h1501);wr(52,16);wr(56,is_csr?128:8);wr(8,1);wr('h70,1);
 do rd(12);while(v[0]);if(v[2] || v[11:10]!=(is_baseline?0:is_double?2:1))$fatal(1,"TEST_FAIL FI %h",v);
 $display("[LAB_PI] injection done at %t",$time);if(is_double)begin
  tries=0;do begin rd('h58);tries++;if(tries>500*`PSCALE)$fatal(1,"TEST_FAIL no safe reset");end while(!v[6]);
  if(`LAB.lab.injected!=2)$fatal(1,"TEST_FAIL lab state lost");
  // Reboot is a new job, distinct from completion of the interrupted job.
  tries=0;
  do begin
   rd('h54);if(v>initial_boot)begin rd('h50);if(v==32'h1234)begin rd('h58);if(!v[6])break;end end
   tries++;if(tries>10000*`PSCALE)begin rd('h54);$display("[LAB_PI] boot=%h",v);rd('h50);$display("[LAB_PI] ready=%h",v);rd('h58);$display("[LAB_PI] monitor=%h",v);rd('h5c);$fatal(1,"TEST_FAIL reboot/ready ACK absent pc=%h",v);end
  end while(1);
  wr('h70,1);tries=0;
  do begin rd('h58);tries++;if(tries>3000*`PSCALE)$fatal(1,"TEST_FAIL fresh critical task absent");end while(!v[0]);
 end
 begin
  tries=0;do begin rd('h58);tries++;if(tries>3000*`PSCALE)$fatal(1,"TEST_FAIL PI did not complete");end while(v[0]);
  if(!is_baseline && !is_double)begin
   tries=0;do begin rd('h58);tries++;if(tries>3000*`PSCALE)$fatal(1,"TEST_FAIL recovery absent");end while(!recovery_seen);
  end
  wr('hc4,1);do rd('hc4);while(v[1:0]!=3);
  mem_fd=$fopen("memory.csv","w");$fwrite(mem_fd,"offset,value\n");
  integral=0;checksum=0;
  for(integer i=0;i<32;i++)begin
   error_term=220-(180+(i*7)%50);integral=integral+error_term;
   if(integral>128)integral=128;if(integral< -128)integral= -128;
   expected=3*error_term+integral;if(expected<0)expected=0;if(expected>255)expected=255;
   checksum=checksum+(i+1)*expected;
   memop(1,17'h10100+i*4,0);rd('hc0);if(v!==expected)$fatal(1,"TEST_FAIL PI sample %d got %h expected %h",i,v,expected);
   $fwrite(mem_fd,"%08h,%08h\n",32'h100+i*4,v);
   memop(1,17'h10300+i*4,0);rd('hc0);if(v!==32'h55aa33cc)$fatal(1,"TEST_FAIL CSR echo");
   $fwrite(mem_fd,"%08h,%08h\n",32'h300+i*4,v);
  end
  memop(1,17'h10200,0);rd('hc0);if(v!==checksum)$fatal(1,"TEST_FAIL checksum");
  $fwrite(mem_fd,"00000200,%08h\n",v);
  memop(1,17'h10204,0);rd('hc0);if(v!==1)$fatal(1,"TEST_FAIL done marker");
  $fwrite(mem_fd,"00000204,%08h\n",v);$fclose(mem_fd);
 end
 wr('h78,0);
 fd=$fopen("events.hex","w");event_count=0;rd(72);
 while(v!==0)begin
  for(integer j=0;j<8;j++)begin rd('h80+j*4);if($isunknown(v))$fatal(1,"TEST_FAIL unknown event word %h",v);$fwrite(fd,"%08h ",v);end
  $fwrite(fd,"\n");event_count++;wr('ha0,1);rd(72);
 end
 $fclose(fd);rd(0);if(v!=32'h54464931)$fatal(1,"TEST_FAIL collector reset");
 rd('h54);final_boot=v;rd(12);flags=v;rd(76);
 if(v!=0 || flags[3:0]!=2)$fatal(1,"TEST_FAIL incomplete acquisition");
 meta_fd=$fopen("metadata.json","w");
 $fwrite(meta_fd,"{\"origin\":\"RTL simulation, not Linux board acquisition\",\"records\":%0d,\"requested_count\":%0d,\"core\":0,\"register\":21,\"bit\":3,\"second_core\":1,\"second_bit\":4,\"domain\":%0d,\"address\":832,\"second_address\":832,\"dropped\":0,\"acquisition_valid\":true,\"initial_boot\":%0d,\"final_boot\":%0d,\"fresh_job_triggered\":%s}\n",event_count,is_baseline?0:is_double?2:1,is_csr?1:0,initial_boot,final_boot,is_double?"true":"false");
 $fclose(meta_fd);
 $display("TEST_PASS [LAB_PI] baseline=%0d double=%0d actual critical handler, full ITCM readback, signature/fail-safe and post-reboot job",is_baseline,is_double);$finish;
end
initial begin #(20000000*`DSCALE);$fatal(1,"TEST_FAIL global timeout");end
endmodule
