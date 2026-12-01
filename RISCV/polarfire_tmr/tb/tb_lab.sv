// DSCALE=1 keeps the original clocks; run_lab_tests.py --board-clocks sets 14.
`ifdef TMRO_BOARD_CLOCKS
 `define DSCALE 14
 `define SLOW_DCLK_HALF 28
`else
 `define DSCALE 1
 `define SLOW_DCLK_HALF 5
`endif
`timescale 1ns/10ps
module tb_lab;
reg pclk=0,reset_n=0,dclk=0;always #7 pclk=~pclk;always #(`SLOW_DCLK_HALF) dclk=~dclk;
reg [15:0] paddr=0;reg psel=0,penable=0,pwrite=0;reg [31:0] pwdata=0;
wire [31:0] prdata;wire pready,pslverr;reg [31:0] monitor=32'h40000,pc=0,gpio_a=0,gpio_b=0;
wire [1:0] fi_domain;wire [31:0] fi_address;wire [2:0] hook_error=0;
wire [2:0] fire;wire [4:0] rf_index;wire [31:0] xor_mask;
reg ack_enable=1;reg [2:0] rf_ack=0;reg [95:0] rf_pre=0,rf_post=0;
wire dut_reset_n,irq,lab_hold,lab_resume,lab_irq,lab_started;wire [31:0] gpio_input_a,gpio_input_b,lab_entry;
wire lab_mem_valid,lab_mem_read,lab_mem_rsp_ready;wire [16:0] lab_mem_addr;wire [31:0]lab_mem_wdata;
reg lab_mem_ready=1,lab_mem_rsp_valid=0,respond=1;wire lab_mem_error=0;reg [31:0] lab_mem_rdata=0;
reg [31:0] q[0:2];reg [31:0] value;integer events=0,fd;
reg [31:0] baseline_q0,baseline_q1;
tmro_fi_lab #(.FIFO_DEPTH(16),.MEM_TIMEOUT_CYCLES(128)) dut(.*,.boot(32'd1),.ready(32'h1234),.lab_quiet(1'b1));
always @(posedge dclk) begin
 rf_ack<=ack_enable?fire:0;
 for(integer i=0;i<3;i=i+1) if(fire[i]) begin rf_pre[32*i+:32]<=q[i];q[i]<=q[i]^xor_mask;rf_post[32*i+:32]<=q[i]^xor_mask;end
 lab_mem_rsp_valid<=respond && lab_mem_valid && lab_mem_ready;
 if(lab_mem_valid) lab_mem_rdata<=32'hdeadbeef;
end
task apb(input bit wr,input [15:0] addr,input [31:0] data,output [31:0] result,input bit expect_error=0);
 @(negedge pclk);psel=1;pwrite=wr;paddr=addr;pwdata=data;penable=0;
 @(negedge pclk);penable=1;
 do @(posedge pclk);while(!pready);
 if(pslverr!==expect_error)$fatal(1,"TEST_FAIL APB error addr=%h",addr);
 result=prdata;@(negedge pclk);psel=0;penable=0;
endtask
task wr(input[15:0] a,input[31:0]d);apb(1,a,d,value);endtask
task rd(input[15:0] a);apb(0,a,0,value);endtask
initial begin
 q[0]=32'h10;q[1]=32'h20;q[2]=32'h40;fd=$fopen("events.hex","w");
 #30;reset_n=1;rd(0);if(value!=32'h54464931)$fatal(1,"TEST_FAIL ABI");
 wr(8,4);wr(16,2);wr(32,32'h1500);wr(36,8);wr(40,0);wr(48,32'h1501);wr(52,16);wr(56,8);wr(8,1);
 repeat(60)@(posedge dclk);rd(12);
 if(value[3:0]!=2 || value[11:10]!=2 || q[0]!=32'h18 || q[1]!=32'h30)$fatal(1,"TEST_FAIL mutations/status %h",value);
 rd(72);events=value;if(events<3)$fatal(1,"TEST_FAIL no events");
 while(events>0) begin
  for(integer j=0;j<8;j=j+1)begin rd(16'h80+j*4);$fwrite(fd,"%08h ",value);end
  $fwrite(fd,"\n");wr(16'ha0,1);rd(72);events=value;
 end
 // Reset of the DUT must not clear the lab ID or log state.
 wr(8,8);repeat(25)@(posedge dclk);rd(0);if(value!=32'h54464931)$fatal(1,"TEST_FAIL lab reset");
 // Invalid x0, missing ACK timeout and FIFO overflow are visible, never a pass.
 wr(32,0);apb(1,8,1,value,1);wr(32,32'h1500);wr(16,5);wr(20,8);monitor[0]=0;wr(8,1);
 repeat(20)@(posedge dclk);rd(12);if(!value[2])$fatal(1,"TEST_FAIL trigger timeout");
 // Lost acknowledgement must timeout even though the mutation was issued.
 wr(8,4);wr(16,1);wr(20,40);ack_enable=0;wr(8,1);
 repeat(70)@(posedge dclk);rd(12);if(!value[2] || !value[1] || value[11:10]!=0)$fatal(1,"TEST_FAIL missing ACK accepted");
 ack_enable=1;
 // Armed descriptors are immutable; abort explicitly terminates a pending trigger.
 wr(8,4);wr(16,5);wr(20,10000);wr(8,1);
 apb(1,32,32'h1502,value,1);wr(8,2);rd(12);if(value[0] || !value[1] || !value[2])$fatal(1,"TEST_FAIL abort");
 wr(8,4);wr(24,1);repeat(80)@(posedge dclk);wr(24,0);rd(76);if(value==0)$fatal(1,"TEST_FAIL overflow missing");
 // Zero-fault control follows the same trigger but cannot issue a mutation.
 baseline_q0=q[0];baseline_q1=q[1];
 wr(8,4);wr(16,4);wr(20,10000);monitor[0]=0;wr(8,1);
 repeat(10)@(posedge dclk);rd(12);if(!value[0])$fatal(1,"TEST_FAIL baseline trigger bypassed");
 monitor[0]=1;repeat(10)@(posedge dclk);rd(12);
 if(value[11:10]!=0 || value[2:0]!=2 || q[0]!=baseline_q0 || q[1]!=baseline_q1)$fatal(1,"TEST_FAIL zero-fault mutated RF");
 rd('hcc);if(value!=15)$fatal(1,"TEST_FAIL capabilities");
 // Successful loader read, then request-accept timeout and quarantined late reply.
 wr('hb0,0);wr('hb8,1);rd('hbc);if(value!=2)$fatal(1,"TEST_FAIL memory read");
 lab_mem_ready=0;wr('hb8,1);repeat(140)@(posedge dclk);rd('hbc);
 if(value!=14 || lab_mem_valid)$fatal(1,"TEST_FAIL request timeout/quarantine %h",value);
 lab_mem_ready=1;wr('hb8,1);wr('hc4,2);rd('hc4);
 if(value[0]!=1)$fatal(1,"TEST_FAIL quarantined launch accepted");
 // Only lab reset clears quarantine; a lost response has the same protection.
 @(negedge dclk);reset_n=0;repeat(4)@(posedge dclk);@(negedge dclk);reset_n=1;
 respond=0;wr('hb8,1);repeat(140)@(posedge dclk);rd('hbc);
 if(value!=14)$fatal(1,"TEST_FAIL response timeout %h",value);
 force lab_mem_rsp_valid=1;repeat(5)@(posedge dclk);release lab_mem_rsp_valid;
 rd('hbc);if(value!=14)$fatal(1,"TEST_FAIL late response escaped quarantine");
 $fclose(fd);$display("TEST_PASS [LAB] async APB, two mutations, FIFO, trigger/ACK timeouts, busy guard, abort, x0, reset and overflow");$finish;
end
initial begin #(100000*`DSCALE);$fatal(1,"TEST_FAIL timeout");end
endmodule
