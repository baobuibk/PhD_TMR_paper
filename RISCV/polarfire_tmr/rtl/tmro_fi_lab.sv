`include "e203_defines.v"
// Linux-controlled RF/CSR/TCM stored-state emulation and retained event capture, ABI 1.0.
module tmro_fi_lab #(parameter integer FIFO_DEPTH=256,
 parameter integer MEM_TIMEOUT_CYCLES=65536)(
 input wire pclk,reset_n,input wire [15:0] paddr,
 input wire psel,penable,pwrite,input wire [31:0] pwdata,
 output wire [31:0] prdata,output wire pready,pslverr,
 input wire dclk,input wire [31:0] monitor,pc,gpio_a,gpio_b,boot,ready,
 output reg [2:0] fire,output reg [1:0] fi_domain,output wire [31:0] fi_address,output wire [4:0] rf_index,output wire [31:0] xor_mask,
 input wire [2:0] rf_ack,hook_error,input wire [95:0] rf_pre,rf_post,
 output wire dut_reset_n,output wire irq,output reg [31:0] gpio_input_a,gpio_input_b,output reg lab_irq,
 output reg lab_hold,lab_resume,lab_started,output reg [31:0] lab_entry,input wire lab_quiet,
 output wire lab_mem_valid,output reg lab_mem_read,output wire lab_mem_rsp_ready,
 output reg [16:0] lab_mem_addr,output reg [31:0] lab_mem_wdata,
 input wire lab_mem_ready,lab_mem_rsp_valid,lab_mem_error,input wire [31:0] lab_mem_rdata
);
 localparam integer AW=$clog2(FIFO_DEPTH);
 localparam IDLE=0,TRIGGER=1,DELAY=2,ISSUE=3,ACK=4;
 wire valid,write,error;wire [15:0] addr;wire [31:0] wdata;reg [31:0] rdata;
 tmro_apb_cdc cdc(.*,.preset_n(reset_n));
 reg capture_enabled;
 reg [31:0] cfg,timeout_cycles,sample_period,trial_id;
 reg [31:0] descriptor[0:1],mask[0:1],delay_cycles[0:1],object_address[0:1];
`include "tmro_fi_csr_masks.vh"
 function automatic target_ok(input [1:0] domain,input [31:0] desc,obj,maskv,input quiescent);
  begin
   case(domain)
    0:target_ok=desc[12:8]!=0 && maskv!=0;
    1:target_ok=obj[31:12]==0 && maskv!=0 && (maskv&~tmro_fi_csr_mask(obj[11:0]))==0;
    default:target_ok=obj[31:16]==0 && obj[1:0]==0 && quiescent;
   endcase
  end
 endfunction
 reg [2:0] state;reg slot,done,failed,overflow,previous_done;
 assign fi_address=object_address[slot];
 reg [31:0] wait_count,delay_count,dropped;reg [1:0] injected;
 reg [63:0] ticks;
 reg [31:0] previous_monitor,previous_a,previous_b,sample_count;
 reg [4:0] reset_count;
 reg [255:0] fifo[0:FIFO_DEPTH-1];reg [AW-1:0] rdptr,wrptr;reg [AW:0] count;
 // F-6: timeout quarantines the loader until lab reset. A late response must
 // never be mistaken for the response to a subsequent experiment.
 reg [1:0] mem_state;reg mem_done,mem_error;reg [31:0] mem_result,mem_wait;
 assign lab_mem_valid=mem_state==1;
 assign lab_mem_rsp_ready=mem_state==2;
 wire busy=state!=IDLE;
 wire abort_cmd=valid && write && addr==8 && wdata==2;
 wire pop=valid && write && addr==16'ha0 && count!=0;
 wire clear=valid && write && addr==8 && wdata==4 && !busy;
 wire [1:0] core_id=descriptor[slot][1:0];
 wire config_ok=timeout_cycles!=0 && cfg[1:0]<=2 && cfg[3:2]!=3 &&
   (cfg[1:0]==0 || (descriptor[0][1:0]<3 && target_ok(fi_domain,descriptor[0],object_address[0],mask[0],lab_hold && lab_quiet))) &&
   (cfg[1:0]!=2 || (descriptor[1][1:0]<3 && target_ok(fi_domain,descriptor[1],object_address[1],mask[1],lab_hold && lab_quiet)));
 wire arm=valid && write && addr==8 && wdata==1 && !busy && config_ok;
 assign error=valid && (addr[1:0]!=0 || addr>16'hd8 ||
   (write && addr==16'hd0 && wdata>3) ||
   (write && busy && addr!=8 && addr!=16'ha0 && addr!=104 && addr!=108 && addr!=112 && addr!=120) ||
   (write && addr==8 && ((wdata!=1 && wdata!=2 && wdata!=4 && wdata!=8) ||
      ((wdata==1 || wdata==4 || wdata==8) && busy) || (wdata==1 && !config_ok))));
 assign rf_index=descriptor[slot][12:8];assign xor_mask=mask[slot];
 assign dut_reset_n=reset_count==0;
 assign irq=done || overflow || count!=0;
 wire acknowledged=state==ACK && rf_ack[core_id];
 wire change=monitor!=previous_monitor;
 wire gpio_change=gpio_a!=previous_a || gpio_b!=previous_b;
 wire sample=sample_period!=0 && sample_count>=sample_period-1;
 wire timeout_event=busy && wait_count>=timeout_cycles;
 wire [15:0] event_target=fi_domain==0 ? descriptor[slot][15:0] :
   fi_domain==1 ? {2'b0,fi_address[11:0],core_id} : {fi_address[15:2],core_id};
 wire [31:0] event_flags={acknowledged?event_target:16'b0,5'b0,(acknowledged && hook_error[core_id]),(acknowledged ? fi_domain : 2'b0),timeout_event,done && !previous_done,arm,sample,gpio_change,change,
                         (acknowledged && slot),(acknowledged && !slot)};
 wire capture=(|event_flags) && capture_enabled;
 reg [31:0] pre_value,post_value;
 always @* begin
  fire=0;if(state==ISSUE && monitor[18]) fire[core_id]=1;
  pre_value=rf_pre[32*core_id+:32];post_value=rf_post[32*core_id+:32];
  rdata=0;
  case(addr)
   0:rdata=32'h54464931;4:rdata=32'h00010000;
   8:rdata=0;12:rdata={20'b0,injected,6'b0,overflow,failed,done,busy};
   16:rdata=cfg;20:rdata=timeout_cycles;24:rdata=sample_period;28:rdata=trial_id;
   32:rdata=descriptor[0];36:rdata=mask[0];40:rdata=delay_cycles[0];
   48:rdata=descriptor[1];52:rdata=mask[1];56:rdata=delay_cycles[1];
   64:rdata=ticks[31:0];68:rdata=ticks[63:32];72:rdata=count;76:rdata=dropped;
   80:rdata=ready;84:rdata=boot;88:rdata=monitor;92:rdata=pc;
   96:rdata=gpio_a;100:rdata=gpio_b;104:rdata=gpio_input_a;108:rdata=gpio_input_b;112:rdata={31'b0,lab_irq};120:rdata={31'b0,capture_enabled};
   176:rdata={15'b0,lab_mem_addr};180:rdata=lab_mem_wdata;
   188:rdata={28'b0,(mem_state==3),mem_error,mem_done,(mem_state==1 || mem_state==2)};192:rdata=mem_result;
   196:rdata={30'b0,lab_quiet,lab_hold};200:rdata=lab_entry;
   204:rdata=15; // additive ABI 1.0 capabilities: bit0 zero-fault, bit1 loader watchdog
   208:rdata={30'b0,fi_domain};212:rdata=object_address[0];216:rdata=object_address[1];
   default:if(addr>=16'h80 && addr<=16'h9c && count!=0) rdata=fifo[rdptr][32*((addr-16'h80)>>2)+:32];
  endcase
 end
 always @(posedge dclk or negedge reset_n) begin
  if(!reset_n) begin
   lab_started<=0;capture_enabled<=1;state<=IDLE;slot<=0;done<=0;previous_done<=0;lab_hold<=1;lab_resume<=0;lab_entry<=32'h80000000;fi_domain<=0;object_address[0]<=32'h340;object_address[1]<=32'h340;
   gpio_input_a<=0;gpio_input_b<=0;lab_irq<=0;mem_state<=0;mem_done<=0;mem_error<=0;mem_result<=0;mem_wait<=0;lab_mem_addr<=0;lab_mem_wdata<=0;lab_mem_read<=0;failed<=0;overflow<=0;cfg<=1;
   timeout_cycles<=1000000;sample_period<=0;trial_id<=0;wait_count<=0;delay_count<=0;
   injected<=0;ticks<=0;previous_monitor<=0;previous_a<=0;previous_b<=0;sample_count<=0;
   reset_count<=0;rdptr<=0;wrptr<=0;count<=0;dropped<=0;
   descriptor[0]<=32'h1500;descriptor[1]<=32'h1501;mask[0]<=8;mask[1]<=16;
   delay_cycles[0]<=0;delay_cycles[1]<=8;
  end else begin
   if(monitor[0])lab_irq<=0;
   ticks<=ticks+1;previous_done<=done;lab_resume<=0;
   if(mem_state==1 && lab_mem_ready) mem_state<=2;
   if(mem_state==2 && lab_mem_rsp_valid) begin mem_state<=0;mem_done<=1;mem_error<=lab_mem_error;mem_result<=lab_mem_rdata;end
   if(mem_state==1 || mem_state==2) begin
    mem_wait<=mem_wait+1;
    if(mem_wait>=MEM_TIMEOUT_CYCLES-1 && !(mem_state==2 && lab_mem_rsp_valid)) begin
     mem_state<=3;mem_done<=1;mem_error<=1;
    end
   end
   previous_monitor<=monitor;previous_a<=gpio_a;previous_b<=gpio_b;
   if(sample || sample_period==0) sample_count<=0;else sample_count<=sample_count+1;
   if(reset_count!=0) reset_count<=reset_count-1;
   if(valid && write && !error) begin
    case(addr)
     8: begin
      
      if(wdata==8) reset_count<=16;
     end
     16:cfg<=wdata;20:timeout_cycles<=wdata;24:sample_period<=wdata;28:trial_id<=wdata;
     32:descriptor[0]<=wdata;36:mask[0]<=wdata;40:delay_cycles[0]<=wdata;
     48:descriptor[1]<=wdata;52:mask[1]<=wdata;56:delay_cycles[1]<=wdata;
     104:gpio_input_a<=wdata;108:gpio_input_b<=wdata;112:lab_irq<=wdata[0];120:capture_enabled<=wdata[0];
     176:if(mem_state==0)lab_mem_addr<=wdata[16:0];
     180:if(mem_state==0)lab_mem_wdata<=wdata;
     184:if(mem_state==0 && lab_hold && lab_quiet && monitor[18]) begin
       mem_state<=1;mem_done<=0;mem_error<=0;mem_wait<=0;lab_mem_read<=wdata[0];
     end else begin mem_done<=1;mem_error<=1;end
     196:if(wdata==1) lab_hold<=1;
         else if(wdata==2 && lab_hold && lab_quiet && mem_state==0) begin lab_started<=1;lab_resume<=1;lab_hold<=0;end
     200:lab_entry<=wdata;
     208:fi_domain<=wdata[1:0];212:object_address[0]<=wdata;216:object_address[1]<=wdata;
    endcase
   end
   if(busy) wait_count<=wait_count+1;
   if(arm) begin state<=TRIGGER;slot<=0;injected<=0;done<=0;failed<=0;wait_count<=0;end
   else if(abort_cmd) begin state<=IDLE;failed<=1;done<=1;end
   else if(timeout_event) begin state<=IDLE;failed<=1;done<=1;end
   else case(state)
    TRIGGER:if(cfg[3:2]==0 || (cfg[3:2]==1 && monitor[0]) || (cfg[3:2]==2 && monitor[5])) begin
     if(cfg[1:0]==0) begin state<=IDLE;done<=1;end
     else begin delay_count<=delay_cycles[0];state<=DELAY;end
    end
    DELAY:if(delay_count==0) state<=ISSUE;else delay_count<=delay_count-1;
    ISSUE:if(monitor[18]) state<=ACK;
    ACK:if(acknowledged) begin
      injected<=injected+1;
      if(hook_error[core_id] || post_value!==(pre_value^mask[slot])) begin state<=IDLE;failed<=1;done<=1;end
      else if(!slot && cfg[1:0]==2) begin slot<=1;delay_count<=delay_cycles[1];state<=DELAY;end
      else begin state<=IDLE;done<=1;end
    end
   endcase
   if(clear) begin rdptr<=0;wrptr<=0;count<=0;overflow<=0;dropped<=0;done<=0;failed<=0;end
   else begin
    if(pop) rdptr<=rdptr+1;
    if(capture && (count<FIFO_DEPTH || pop)) begin
     // Words: flags, timestamp low/high, monitor, PC, GPIOB, payload0, payload1.
     fifo[wrptr]<={acknowledged?post_value:gpio_a,acknowledged?pre_value:trial_id,gpio_b,pc,monitor,ticks[63:32],ticks[31:0],event_flags};
     wrptr<=wrptr+1;
     if(!pop) count<=count+1;
    end else begin
     if(pop) count<=count-1;
     if(capture) begin overflow<=1;if(dropped!=32'hffffffff)dropped<=dropped+1;end
    end
   end
  end
 end
endmodule
