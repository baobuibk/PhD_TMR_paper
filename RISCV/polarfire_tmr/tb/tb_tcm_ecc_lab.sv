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
module tb_tcm_ecc_lab;
`define ECC_CPU `LAB.u_soc.u_e203_subsys_top.u_e203_subsys_main.u_e203_cpu_top
`define ECC_RAM(n) `ECC_CPU.gen_srams[n].u_e203_srams.u_e203_dtcm_ram.u_e203_dtcm_gnrl_ram.u_sirv_sim_ram
reg parity_phase=0;integer parity_events=0,majority_parity_events=0;
reg pclk=0,reset_n=0,clk_50mhz=0,clk_32khz=0;
always @(posedge `LAB.clk_50mhz)if(parity_phase && (|`ECC_CPU.u_e203_cpu.dtcm_err_ev))begin
 parity_events++;
 if(`ECC_CPU.u_e203_cpu.dtcm_err_ev===3'b111 && `ECC_CPU.dtcm_ecc_double===3'b111)majority_parity_events++;
 if(`ECC_CPU.u_e203_cpu.dtcm_err_addr!==16'h100)$fatal(1,"TEST_FAIL parity-only error address");
end

`ifndef TMRO_COMPONENT
always #7 pclk=~pclk;always #(2*`DSCALE) clk_50mhz=~clk_50mhz;always #(10*`DSCALE) clk_32khz=~clk_32khz;
`endif
reg [31:0] paddr=0;reg psel=0,penable=0,pwrite=0;reg [31:0] pwdata=0;
wire [31:0] prdata;wire pready,pslverr,irq;reg [31:0] v,pre,post;
integer checks=0,attempts,busy_samples=0,fd;
wire ram_busy=(|`LAB.u_soc.u_e203_subsys_top.u_e203_subsys_main.u_e203_cpu_top.fi_itcm_busy) ||
 (|`LAB.u_soc.u_e203_subsys_top.u_e203_subsys_main.u_e203_cpu_top.fi_dtcm_busy);
always @(posedge `LAB.clk_50mhz)if(reset_n && ram_busy)begin
 busy_samples++;
 if(`LAB.lab_quiet)$fatal(1,"TEST_FAIL QUIET while RAM mutation is active");
 if((|`LAB.u_soc.u_e203_subsys_top.u_e203_subsys_main.u_e203_cpu_top.itcm_ram_cs) ||
    (|`LAB.u_soc.u_e203_subsys_top.u_e203_subsys_main.u_e203_cpu_top.dtcm_ram_cs))$fatal(1,"TEST_FAIL normal RAM access collided with FI");
end
`ifdef TMRO_COMPONENT
`include "tmro_component_clocks.vh"
`else
tmro_mss_lab_top dut(.*);
`endif
task apb(input bit wr,input[31:0]a,input[31:0]d,output[31:0]result,input bit expect_error=0);
 @(negedge pclk);paddr=a;pwdata=d;pwrite=wr;psel=1;penable=0;
 @(negedge pclk);penable=1;
 do @(posedge pclk);while(!pready);
 if(pslverr!==expect_error)$fatal(1,"TEST_FAIL APB %h expected=%b got=%b checks=%d quiet=%b",a,expect_error,pslverr,checks,`LAB.lab_quiet);
 result=prdata;@(negedge pclk);penable=0;psel=0;
endtask
task wr(input[31:0]a,input[31:0]d);apb(1,a,d,v);endtask
task rd(input[31:0]a);apb(0,a,0,v);endtask
task memop(input bit read_op,input[16:0]addr,input[31:0]data);
 wr('hb0,addr);wr('hb4,data);wr('hb8,read_op);
 do rd('hbc);while(v[0]);
 if(v[2])$fatal(1,"TEST_FAIL TCM transaction");
endtask

task operation(input integer domain,input integer replica,input [31:0] address,input [31:0] mask,input [31:0] expected);
$display("[TCM_FI] domain=%d replica=%d addr=%h mask=%h checks=%d",domain,replica,address,mask,checks);
 wr('hd0,domain);attempts=0;
 do begin rd('hc4);attempts++;if(attempts>5000)$fatal(1,"TEST_FAIL memory quiet");end while(v[1:0]!=3);
 wr(8,4);wr(16,1);wr(32,replica);wr(36,mask);wr('hd4,address);wr(8,1);
 attempts=0;do begin rd(12);attempts++;if(attempts>500)$fatal(1,"TEST_FAIL memory ACK timeout");end while(v[0]);
 if(v[3:0]!=2 || v[11:10]!=1)$fatal(1,"TEST_FAIL memory FI status %h",v);
 // Locate the actual ACK, not a monitor-change record.
 rd(72);while(v!==0)begin
  rd('h80);
  if(v[1:0]!=0)begin
   if(v[10] || v[9:8]!=domain)$fatal(1,"TEST_FAIL memory event domain/error");
   rd('h98);pre=v;rd('h9c);post=v;
   if(post!==expected || post!==(pre^mask))$fatal(1,"TEST_FAIL raw memory readback domain=%d replica=%d pre=%h post=%h expected=%h",domain,replica,pre,post,expected);
   $fwrite(fd,"%0d,%0d,%08h,%08h,%08h,%08h,%08h\n",domain,replica,address,mask,pre,post,expected);
   checks++;
  end
  wr('ha0,1);rd(72);
 end
endtask
initial begin
 fd=$fopen("tcm-operations.csv","w");$fwrite(fd,"domain,replica,address,mask,pre,post,expected\n");
 #100;reset_n=1;do rd('hc4);while(v[1:0]!=3);
 // Whole ITCM 64-bit line has two independently addressable 32-bit lanes.
 memop(0,17'h00400,32'h11223344);memop(0,17'h00404,32'h55667788);
 memop(0,17'h10100,32'hdeadbeef);
 operation(2,0,'h404,8,32'h55667780);
 for(integer i=0;i<3;i++)begin
  operation(2,i,'h400,0,32'h11223344);
  operation(2,i,'h404,0,i==0?32'h55667780:32'h55667788);
 end
 operation(3,1,'h100,16,32'hdeadbeff);
 for(integer i=0;i<3;i++)operation(3,i,'h100,0,i==1?32'hdeadbeff:32'hdeadbeef);
 // Two different replica corruptions at the same address are independently confirmed.
 operation(3,2,'h100,8,32'hdeadbee7);
 operation(3,0,'h100,0,32'hdeadbeef);
 operation(3,1,'h100,0,32'hdeadbeff);
 operation(3,2,'h100,0,32'hdeadbee7);
 // ECC corrects each replica before voting, even when raw majority is wrong.
 operation(3,0,'h100,16,32'hdeadbeff);
 wr('hd0,0);memop(1,17'h10100,0);rd('hc0);
 if(v!==32'hdeadbeef)$fatal(1,"TEST_FAIL ECC-before-voting raw majority corruption %h",v);
 if(`LAB.u_soc.u_e203_subsys_top.u_e203_subsys_main.u_e203_cpu_top.dtcm_ecc_single!==3'b111)
   $fatal(1,"TEST_FAIL missing per-replica ECC correction");
 // Software repair rewrites payload and parity in all replicas.
 memop(0,17'h10100,32'hdeadbeef);memop(1,17'h10100,0);rd('hc0);
 if(v!==32'hdeadbeef || `LAB.u_soc.u_e203_subsys_top.u_e203_subsys_main.u_e203_cpu_top.dtcm_ecc_single!==0)
   $fatal(1,"TEST_FAIL DTCM rewrite failed to clear ECC condition");
 // Parity-only errors must be reported even though payloads still agree.
 parity_phase=1;
 `ECC_RAM(0).gen_ecc.check_r[64]^=3;
 memop(1,17'h10100,0);rd('hc0);
 if(v!==32'hdeadbeef || `ECC_CPU.dtcm_ecc_double!==3'b001 || parity_events==0)
   $fatal(1,"TEST_FAIL parity-only UE reporting");
 memop(0,17'h10100,32'hdeadbeef);memop(1,17'h10100,0);
 if(`ECC_CPU.dtcm_ecc_double!==0)$fatal(1,"TEST_FAIL parity repair");
 // All three replicas can agree on payload yet have uncorrectable codewords.
 `ECC_RAM(0).gen_ecc.check_r[64]^=3;
 `ECC_RAM(1).gen_ecc.check_r[64]^=3;
 `ECC_RAM(2).gen_ecc.check_r[64]^=3;
 wr('hb0,17'h10100);wr('hb8,1);do rd('hbc);while(v[0]);
 if(!v[2] || `ECC_CPU.dtcm_ecc_double!==3'b111 || majority_parity_events==0)$fatal(1,"TEST_FAIL missing majority ECC bus error");
 memop(0,17'h10100,32'hdeadbeef);memop(1,17'h10100,0);
 if(`ECC_CPU.dtcm_ecc_double!==0)$fatal(1,"TEST_FAIL majority parity repair");
 parity_phase=0;
 // Re-enter the held FI mode before checking descriptor guards.
 wr('hd0,3);do rd('hc4);while(v[1:0]!=3);
 // Unaligned/out-of-range descriptors and mutation without HOLD are rejected.
 wr('hd4,3);apb(1,8,1,v,1);wr('hd4,'h10000);apb(1,8,1,v,1);
 wr('hd0,0);memop(1,17'h00404,0);rd('hc0);
 if(v!==32'h55667788)$fatal(1,"TEST_FAIL majority ITCM changed after one replica error");
 if(busy_samples==0)$fatal(1,"TEST_FAIL missing RAM busy samples");
 if(checks!=16)$fatal(1,"TEST_FAIL missing memory operations %d",checks);
 $fclose(fd);
 $display("TEST_PASS [TCM_ECC_LAB] 16 raw operations, correction before voting with three corrupted replicas, rewrite repair, parity-only events, majority UE bus error and address guards");$finish;
end
initial begin #(2000000*`DSCALE);$fatal(1,"TEST_FAIL TCM timeout");end
endmodule
