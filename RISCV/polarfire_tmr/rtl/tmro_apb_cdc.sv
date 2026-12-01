// APB3 wait-state bridge. Bundle is held until the response toggle returns.
// Global laboratory reset only: a DUT operational reset must not reset this link.
module tmro_apb_cdc(
 input wire pclk, preset_n, input wire [15:0] paddr,
 input wire psel,penable,pwrite,input wire [31:0] pwdata,
 output wire [31:0] prdata,output wire pready,pslverr,
 input wire dclk, input wire reset_n,
 output wire valid,write,output wire [15:0] addr,output wire [31:0] wdata,
 input wire [31:0] rdata,input wire error
);
 reg req,active,issued;reg [48:0] command;
 (* async_reg="true" *) reg [1:0] ack_sync,req_sync;
 reg seen,ack;reg [31:0] reply;reg reply_error;
 assign valid=req_sync[1]!=seen;
 assign {write,addr,wdata}=command;
 assign pready=active && ack_sync[1]==req;
 assign prdata=reply;assign pslverr=pready && reply_error;
 always @(posedge pclk or negedge preset_n) begin
  if(!preset_n) begin req<=0;active<=0;issued<=0;command<=0;ack_sync<=0;end
  else begin
   ack_sync<={ack_sync[0],ack};
   if(!penable) issued<=0;
   if(psel && penable && !issued && !active) begin
    command<={pwrite,paddr,pwdata};req<=~req;active<=1;issued<=1;
   end
   if(pready) active<=0;
  end
 end
 always @(posedge dclk or negedge reset_n) begin
  if(!reset_n) begin req_sync<=0;seen<=0;ack<=0;reply<=0;reply_error<=0;end
  else begin
   req_sync<={req_sync[0],req};
   if(valid) begin reply<=rdata;reply_error<=error;seen<=req_sync[1];ack<=req_sync[1];end
  end
 end
endmodule
