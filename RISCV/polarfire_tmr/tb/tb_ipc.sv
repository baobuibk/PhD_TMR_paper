// DSCALE=1 keeps the original clocks; run_lab_tests.py --board-clocks sets 14.
`ifdef TMRO_BOARD_CLOCKS
 `define DSCALE 14
 `define SLOW_DCLK_HALF 28
`else
 `define DSCALE 1
 `define SLOW_DCLK_HALF 5
`endif
`timescale 1ns/10ps
module tb_ipc;
reg pclk=0,dclk=0,reset_n=0,dut_reset_n=0;
always #7 pclk=~pclk;always #(`SLOW_DCLK_HALF) dclk=~dclk;
reg[15:0]paddr=0;reg psel=0,penable=0,pwrite=0;reg[31:0]pwdata=0;
wire[31:0]prdata,c_rdata;wire pready,pslverr,host_irq,cpu_irq;
reg[11:0]c_addr=0;reg c_sel=0,c_enable=0,c_write=0;reg[31:0]c_wdata=0;
reg[31:0]v,cv,epoch;integer checks=0;
tmro_ipc dut(.*);
task expect_word(input[31:0]actual,wanted);checks++;if(actual!==wanted)$fatal(1,"TEST_FAIL check=%0d actual=%h expected=%h",checks,actual,wanted);endtask
task host(input bit wr,input[15:0]a,input[31:0]d,input bit fail);
 @(negedge pclk);paddr=a;pwdata=d;pwrite=wr;psel=1;penable=0;
 @(negedge pclk);penable=1;do @(posedge pclk);while(!pready);
 if(pslverr!==fail)$fatal(1,"TEST_FAIL host error addr=%h error=%b",a,pslverr);
 v=prdata;@(negedge pclk);psel=0;penable=0;
endtask
task cpu(input bit wr,input[11:0]a,input[31:0]d);
 @(negedge dclk);c_addr=a;c_wdata=d;c_write=wr;c_sel=1;c_enable=0;
 @(negedge dclk);c_enable=1;@(posedge dclk);cv=c_rdata;
 @(negedge dclk);c_sel=0;c_enable=0;
endtask
task hs(input[31:0]seq);
 for(integer w=0;w<9;w++)host(1,'h40+4*w,w==0?epoch:w==1?seq:w==3?16:32'habc00000+w,0);
endtask
task cs(input[31:0]seq);
 for(integer w=0;w<9;w++)cpu(1,'h40+4*w,w==0?epoch:w==1?seq:w==3?16:32'hdef00000+w);
endtask
task handshake;
 host(0,8,0,0);epoch=v;host(1,'h10,epoch,0);cpu(1,'h10,epoch);
 host(0,12,0,0);expect_word(v&1,1);
endtask
initial begin
 #50;reset_n=1;#30;dut_reset_n=1;handshake();
 host(0,0,0,0);expect_word(v,32'h54495043);cpu(0,4,0);expect_word(cv,32'h10000);
 host(1,'h10,epoch-1,0);host(0,'h24,0,0);expect_word(v,8);host(1,'h24,'1,0);
 host(1,'h14,1,0);cpu(1,'h14,1);
 // Staging is private and invisible until PUSH.
 hs(1);cpu(0,12,0);expect_word((cv>>16)&255,0);
 host(1,'h18,epoch,0);#1;expect_word(cpu_irq,1);
 cpu(0,'h84,0);expect_word(cv,1);cpu(0,'h84,0);expect_word(cv,1);
 cpu(1,'h20,999);cpu(1,'h1c,epoch);cpu(0,'h24,0);expect_word(cv,4);
 cpu(1,'h20,1);cpu(1,'h1c,epoch);#1;expect_word(cpu_irq,0);
 // Fill, reject overflow without overwriting, then wrap both queues.
 for(integer i=2;i<6;i++)begin hs(i);host(1,'h18,epoch,0);end
 hs(6);host(1,'h18,epoch,0);cpu(0,'h84,0);expect_word(cv,2);
 for(integer i=2;i<6;i++)begin cpu(0,'h84,0);expect_word(cv,i);cpu(1,'h20,i);cpu(1,'h1c,epoch);end
 for(integer i=6;i<18;i++)begin
  fork begin hs(i);host(1,'h18,epoch,0);end begin cs(i);cpu(1,'h18,epoch);end join
  host(0,'h84,0,0);expect_word(v,i);expect_word(host_irq,1);
  cpu(0,'h84,0);expect_word(cv,i);
  fork begin host(1,'h20,i,0);host(1,'h1c,epoch,0);end begin cpu(1,'h20,i);cpu(1,'h1c,epoch);end join
 end
 // A real CDC request and CPU POP on exactly the same dclk edge.
 hs(200);host(1,'h18,epoch,0);cpu(1,'h20,200);hs(201);
 fork
  host(1,'h18,epoch,0);
  begin
   do @(negedge dclk);while(!(dut.h_valid && dut.h_write && dut.h_addr=='h18));
   c_addr='h1c;c_wdata=epoch;c_write=1;c_sel=1;c_enable=1;
   @(posedge dclk);if(!(dut.push[0] && dut.pop[1]))$fatal(1,"TEST_FAIL concurrent-edge coverage");
   @(negedge dclk);c_sel=0;c_enable=0;
  end
 join
 cpu(0,12,0);expect_word((cv>>16)&255,1);cpu(0,'h84,0);expect_word(cv,201);
 cpu(1,'h20,201);cpu(1,'h1c,epoch);
 // Operational reset flushes in-flight data; bridge remains alive.
 hs(99);host(1,'h18,epoch,0);cs(99);cpu(1,'h18,epoch);
 @(negedge dclk);dut_reset_n=0;repeat(4)@(posedge dclk);
 host(0,8,0,0);expect_word(v,epoch+1);host(0,12,0,0);expect_word(v&7,0);
 host(1,'h18,epoch,0);dut_reset_n=1;host(1,'h10,epoch,0);handshake();
 host(0,12,0,0);expect_word((v>>16)&255,0);cpu(0,12,0);expect_word((cv>>16)&255,0);
 // Linux restart is an explicit session boundary, even without CPU reset.
 hs(77);host(1,'h18,epoch,0);cs(77);cpu(1,'h18,epoch);
 host(1,'h28,32'h49504352,0);host(0,8,0,0);expect_word(v,epoch+1);handshake();
 host(0,12,0,0);expect_word((v>>16)&255,0);cpu(0,12,0);expect_word((cv>>16)&255,0);
 hs(1);host(1,'h4c,17,0);host(1,'h18,epoch,0); // oversized packet
 host(1,'h00,123,1);host(0,'h03,0,1);cpu(1,'h28,32'h49504352);cpu(0,'h24,0);expect_word(cv,1);
 host(1,'h1c,epoch,0);host(0,'h24,0,0);if((v&7)!=7)$fatal(1,"TEST_FAIL sticky errors");
 $display("TEST_PASS [IPC_UNIT] checks=%0d asynchronous APB, atomic queues, full/empty, duplex, wrap, IRQ, epoch/reset and malformed access",checks);$finish;
end
initial begin #(3000000*`DSCALE);$fatal(1,"TEST_FAIL timeout");end
endmodule
