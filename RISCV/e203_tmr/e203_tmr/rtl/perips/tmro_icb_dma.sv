// SPDX-License-Identifier: Apache-2.0
// HMR/TMR F-5: project-authored DMA. This module is not stock E203 IP.
// One aligned 32-bit read followed by one write; one outstanding transaction.
module tmro_icb_dma (
 input wire clk,rst_n,kill,
 input wire cfg_cmd_valid,output wire cfg_cmd_ready,
 input wire [31:0] cfg_cmd_addr,cfg_cmd_wdata,input wire cfg_cmd_read,
 input wire [3:0] cfg_cmd_wmask,
 output reg cfg_rsp_valid,input wire cfg_rsp_ready,
 output reg [31:0] cfg_rsp_rdata,output reg cfg_rsp_err,
 output wire cmd_valid,input wire cmd_ready,
 output wire [31:0] cmd_addr,cmd_wdata,output wire cmd_read,
 output wire [3:0] cmd_wmask,
 input wire rsp_valid,output wire rsp_ready,input wire [31:0] rsp_rdata,input wire rsp_err,
 output wire irq
);
 localparam IDLE=3'd0,READ_CMD=3'd1,READ_RSP=3'd2,WRITE_CMD=3'd3,WRITE_RSP=3'd4;
 reg [2:0] state;
 reg [31:0] source,destination,length,src_run,dst_run,remaining,completed,data;
 reg [3:0] control;
 reg done,error,aborted,abort_pending;
 wire busy=state!=IDLE;
 wire cfg_fire=cfg_cmd_valid && cfg_cmd_ready;
 wire sw_abort=cfg_fire && !cfg_cmd_read && cfg_cmd_addr[11:0]==12'h004 &&
               cfg_cmd_wmask==4'hf && cfg_cmd_wdata[4];
 wire stop=kill || abort_pending || sw_abort;
 function automatic allowed(input [31:0] a);
 begin
  // DMA cannot write CPU CSRs, PLIC priorities, DMA descriptors or boot flash.
  allowed=(a[1:0]==0) && ((a[31:16]==16'h9000) ||
          a[31:12]==20'h10013 || a[31:12]==20'h10023 || a[31:12]==20'h10033 ||
          a[31:12]==20'h10024 || a[31:12]==20'h10034 ||
          a[31:12]==20'h10025 || a[31:12]==20'h10035 || a[31:12]==20'h10015);
 end
 endfunction
 wire addresses_ok=allowed(src_run) && allowed(dst_run);
 assign cmd_valid=((state==READ_CMD)||(state==WRITE_CMD)) && !stop && addresses_ok;
 assign cmd_read=(state==READ_CMD)||(state==READ_RSP);
 assign cmd_addr=cmd_read ? src_run : dst_run;
 assign cmd_wdata=data;
 assign cmd_wmask=4'hf;
 assign rsp_ready=(state==READ_RSP)||(state==WRITE_RSP);
 assign cfg_cmd_ready=!cfg_rsp_valid;
 assign irq=control[1] && (done || error || aborted);
 always @(posedge clk or negedge rst_n) begin
  if(!rst_n) begin
   state<=IDLE;source<=0;destination<=0;length<=0;src_run<=0;dst_run<=0;
   remaining<=0;completed<=0;data<=0;control<=4'hc;
   done<=0;error<=0;aborted<=0;abort_pending<=0;
   cfg_rsp_valid<=0;cfg_rsp_rdata<=0;cfg_rsp_err<=0;
  end else begin
   if(cfg_rsp_valid && cfg_rsp_ready) cfg_rsp_valid<=0;
   if(cfg_fire) begin
    cfg_rsp_valid<=1;cfg_rsp_rdata<=0;cfg_rsp_err<=0;
    if(cfg_cmd_addr[1:0]!=0 || (!cfg_cmd_read && cfg_cmd_wmask!=4'hf)) cfg_rsp_err<=1;
    else if(cfg_cmd_read) begin
     case(cfg_cmd_addr[11:0])
      12'h000:cfg_rsp_rdata<=32'h54444d31;
      12'h004:cfg_rsp_rdata<={28'b0,control[3:1],1'b0};
      12'h008:cfg_rsp_rdata<={28'b0,aborted,error,done,busy};
      12'h00c:cfg_rsp_rdata<=source;
      12'h010:cfg_rsp_rdata<=destination;
      12'h014:cfg_rsp_rdata<=length;
      12'h018:cfg_rsp_rdata<=remaining;
      12'h01c:cfg_rsp_rdata<=completed;
      default:cfg_rsp_err<=1;
     endcase
    end else begin
     case(cfg_cmd_addr[11:0])
      12'h004:begin
       if(busy) begin if(!cfg_cmd_wdata[4]) cfg_rsp_err<=1; end
       else begin
        control<={cfg_cmd_wdata[3:1],1'b0};
        if(cfg_cmd_wdata[0]) begin
         done<=0;error<=0;aborted<=0;completed<=0;abort_pending<=0;
         if(kill) aborted<=1;
         else if(length==0 || length>16384 || !allowed(source) || !allowed(destination)) error<=1;
         else begin src_run<=source;dst_run<=destination;remaining<=length;state<=READ_CMD;end
        end
       end
      end
      12'h008:begin
       if(cfg_cmd_wdata[1])done<=0;
       if(cfg_cmd_wdata[2])error<=0;
       if(cfg_cmd_wdata[3])aborted<=0;
      end
      12'h00c:if(!busy)source<=cfg_cmd_wdata;else cfg_rsp_err<=1;
      12'h010:if(!busy)destination<=cfg_cmd_wdata;else cfg_rsp_err<=1;
      12'h014:if(!busy)length<=cfg_cmd_wdata;else cfg_rsp_err<=1;
      default:cfg_rsp_err<=1;
     endcase
    end
   end
   if(busy && (kill || sw_abort)) abort_pending<=1;
   case(state)
    IDLE:begin end
    READ_CMD,WRITE_CMD:begin
     if(stop)begin state<=IDLE;aborted<=1;abort_pending<=0;end
     else if(!addresses_ok)begin state<=IDLE;error<=1;end
     else if(cmd_valid && cmd_ready)state<=state==READ_CMD ? READ_RSP : WRITE_RSP;
    end
    READ_RSP:if(rsp_valid)begin
     if(stop)begin state<=IDLE;aborted<=1;abort_pending<=0;end
     else if(rsp_err)begin state<=IDLE;error<=1;end
     else begin data<=rsp_rdata;state<=WRITE_CMD;end
    end
    WRITE_RSP:if(rsp_valid)begin
     // Accepted writes cannot be retracted; completed counts acknowledged writes.
     if(!rsp_err)begin completed<=completed+1;remaining<=remaining-1;end
     if(stop)begin state<=IDLE;aborted<=1;abort_pending<=0;end
     else if(rsp_err)begin state<=IDLE;error<=1;end
     else if(remaining==1)begin state<=IDLE;done<=1;end
     else begin
      if(control[2])src_run<=src_run+4;
      if(control[3])dst_run<=dst_run+4;
      state<=READ_CMD;
     end
    end
    default:begin state<=IDLE;error<=1;end
   endcase
  end
 end
endmodule
