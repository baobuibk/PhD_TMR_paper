// SPDX-License-Identifier: Apache-2.0
// HMR/TMR F-7: quiesced physical RAM RMW and independent replica readback.
// The parent blocks new TCM transactions and drains accepted transactions first.
module tmro_tcm_fi #(parameter integer DW=32,AW=14,MW=DW/8)(
 input wire clk,rst_n,fi_fire,fi_safe,
 input wire [31:0] fi_address,fi_mask,
 output wire fi_busy,output reg fi_ack,fi_error,output reg [31:0] fi_pre,fi_post,
 input wire n_cs,n_we,input wire [AW-1:0] n_addr,input wire [MW-1:0] n_wem,
 input wire [DW-1:0] n_din,output wire [DW-1:0] n_dout,
 output wire r_cs,r_we,output wire [AW-1:0] r_addr,output wire [MW-1:0] r_wem,
 output wire [DW-1:0] r_din,input wire [DW-1:0] r_dout
);
 localparam integer SHIFT=$clog2(DW/8);
 localparam IDLE=0,READ=1,CAPTURE=2,WRITE=3,VERIFY=4,CHECK=5;
 reg [2:0] state;
 reg [AW-1:0] address_q;reg [5:0] lane_q;
 reg [31:0] mask_q;reg [DW-1:0] data_q;
 assign fi_busy=state!=IDLE;
 wire [31:0] selected=(r_dout >> lane_q);
 assign n_dout=r_dout;
 assign r_cs=state==IDLE ? n_cs : (state==READ || state==WRITE || state==VERIFY);
 assign r_we=state==IDLE ? n_we : state==WRITE;
 assign r_addr=state==IDLE ? n_addr : address_q;
 assign r_wem=state==IDLE ? n_wem : {MW{1'b1}};
 assign r_din=state==IDLE ? n_din : data_q;
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin state<=IDLE;fi_ack<=0;fi_error<=0;fi_pre<=0;fi_post<=0;address_q<=0;lane_q<=0;mask_q<=0;data_q<=0;end
  else begin
   fi_ack<=0;
   case(state)
    IDLE:if(fi_fire)begin
     if(!fi_safe || n_cs || fi_address[31:16]!=0 || fi_address[1:0]!=0)begin fi_ack<=1;fi_error<=1;fi_pre<=0;fi_post<=0;end
     else begin
      address_q<=fi_address>>SHIFT;lane_q<=(fi_address & (DW/8-1))*8;
      mask_q<=fi_mask;fi_error<=0;state<=READ;
     end
    end
    READ:state<=CAPTURE;
    CAPTURE:begin
     fi_pre<=selected;
     data_q<=r_dout ^ ({{(DW-32){1'b0}},mask_q} << lane_q);
     state<=mask_q==0 ? VERIFY : WRITE;
    end
    WRITE:state<=VERIFY;
    VERIFY:state<=CHECK;
    CHECK:begin fi_post<=selected;fi_error<=selected!=(fi_pre^mask_q);fi_ack<=1;state<=IDLE;end
    default:begin state<=IDLE;fi_ack<=1;fi_error<=1;end
   endcase
  end
 end
endmodule
