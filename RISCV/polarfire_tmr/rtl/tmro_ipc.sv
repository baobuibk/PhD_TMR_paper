// HMR/TMR F-8: two bounded message queues, atomic publication and reset epochs.
// Storage/control are shared fabric resources, not part of the core TMR sphere.
module tmro_ipc #(parameter integer DEPTH=4)(
 input wire pclk,reset_n,dclk,dut_reset_n,
 input wire [15:0] paddr,input wire psel,penable,pwrite,input wire [31:0] pwdata,
 output wire [31:0] prdata,output wire pready,pslverr,
 input wire [11:0] c_addr,input wire c_sel,c_enable,c_write,input wire [31:0] c_wdata,
 output wire [31:0] c_rdata,output wire host_irq,cpu_irq
);
 localparam integer PW=$clog2(DEPTH),CW=$clog2(DEPTH+1),WORDS=9;
 wire h_valid,h_write,h_error;wire [15:0] h_addr;wire [31:0] h_data,h_rdata;
 tmro_apb_cdc host_bridge(.pclk(pclk),.preset_n(reset_n),.paddr(paddr),
  .psel(psel),.penable(penable),.pwrite(pwrite),.pwdata(pwdata),
  .prdata(prdata),.pready(pready),.pslverr(pslverr),.dclk(dclk),.reset_n(reset_n),
  .valid(h_valid),.write(h_write),.addr(h_addr),.wdata(h_data),.rdata(h_rdata),.error(h_error));
 wire [1:0] valid={c_sel && c_enable,h_valid},wr={c_write,h_write};
 wire [15:0] addr[0:1];wire [31:0] data[0:1];
 assign addr[0]=h_addr;assign addr[1]={4'b0,c_addr};
 assign data[0]=h_data;assign data[1]=c_wdata;
 reg [31:0] epoch;reg previous_dut;
 reg [1:0] synced,irq_enable;
 reg [31:0] errors[0:1],ack_seq[0:1],stage[0:1][0:WORDS-1];
 reg [31:0] queue[0:1][0:DEPTH-1][0:WORDS-1];
 reg [PW-1:0] head[0:1],tail[0:1];reg [CW-1:0] count[0:1];
 wire up=(&synced) && dut_reset_n;
 reg [31:0] rd[0:1],err[0:1];reg [1:0] push,pop;
 wire session_reset=valid[0] && wr[0] && addr[0]==16'h28 && data[0]==32'h49504352;
 // Queue/session errors are protocol status, not Linux MMIO bus aborts.
 assign h_rdata=rd[0];assign c_rdata=rd[1];assign h_error=err[0][0];
 assign cpu_irq=up && irq_enable[1] && count[0]!=0;
 assign host_irq=up && irq_enable[0] && count[1]!=0;
 initial if(DEPTH<2 || (DEPTH&(DEPTH-1))!=0 || DEPTH>128)$fatal(1,"IPC DEPTH must be power of two, 2..128");
 always @* begin
  push=0;pop=0;
  for(integer e=0;e<2;e++)begin
   rd[e]=0;err[e]=0;
   case(addr[e])
    'h00:rd[e]=32'h54495043;
    'h04:rd[e]=32'h00010000;
    'h08:rd[e]=epoch;
    'h0c:begin
     rd[e][0]=up;rd[e][1]=up && count[e]<DEPTH;rd[e][2]=up && count[1-e]!=0;
     rd[e][3]=synced[0];rd[e][4]=synced[1];rd[e][5]=dut_reset_n;
     rd[e][15:8]=8'(DEPTH-count[e]);rd[e][23:16]=8'(count[1-e]);
    end
    'h14:rd[e]={31'b0,irq_enable[e]};
    'h24:rd[e]=errors[e];
    'h10,'h18,'h1c,'h20,'h28:begin end
    default:begin
     if(addr[e]>='h40 && addr[e]<='h60)rd[e]=stage[e][(addr[e]-'h40)>>2];
     else if(addr[e]>='h80 && addr[e]<='ha0 && count[1-e]!=0)
      rd[e]=queue[1-e][head[1-e]][(addr[e]-'h80)>>2];
     else if(!(addr[e]>='h80 && addr[e]<='ha0))err[e]=1;
    end
   endcase
   if(addr[e][1:0]!=0)err[e]=1;
   if(wr[e])begin
    case(addr[e])
     'h10:if(data[e]!=epoch || !dut_reset_n)err[e]=8;
     'h14:if(data[e]>1)err[e]=1;
     'h18:begin
      if(!up || data[e]!=epoch || stage[e][0]!=epoch || stage[e][3]>16 || count[e]==DEPTH)err[e]=2;
      else push[e]=1;
     end
     'h1c:begin
      if(!up || data[e]!=epoch || count[1-e]==0 || ack_seq[e]!=queue[1-e][head[1-e]][1])err[e]=4;
      else pop[e]=1;
     end
     'h20,'h24:begin end
     'h28:if(e!=0 || data[e]!=32'h49504352)err[e]=1;
     default:if(!(addr[e]>='h40 && addr[e]<='h60))err[e]=1;
    endcase
   end
   if(!valid[e] || !wr[e] || |err[e])begin push[e]=0;pop[e]=0;end
  end
 end
 always @(posedge dclk or negedge reset_n)begin
  if(!reset_n)begin
   epoch<=1;previous_dut<=0;synced<=0;irq_enable<=0;
   for(integer e=0;e<2;e++)begin
    errors[e]<=0;ack_seq[e]<=0;head[e]<=0;tail[e]<=0;count[e]<=0;
    for(integer w=0;w<WORDS;w++)stage[e][w]<=0;
   end
  end else begin
   previous_dut<=dut_reset_n;
   // Operational reset clears both queues and invalidates both participants.
   // Correctable pipeline restoration does not assert dut_reset_n.
   if(!dut_reset_n || session_reset)begin
    if(previous_dut && !dut_reset_n || session_reset)epoch<=epoch+1;
    synced<=0;irq_enable<=0;
    for(integer e=0;e<2;e++)begin
     errors[e]<=0;ack_seq[e]<=0;head[e]<=0;tail[e]<=0;count[e]<=0;
     for(integer w=0;w<WORDS;w++)stage[e][w]<=0;
    end
   end else begin
    for(integer e=0;e<2;e++)begin
     case({push[e],pop[1-e]})
      2'b10:count[e]<=count[e]+1;
      2'b01:count[e]<=count[e]-1;
      default:begin end
     endcase
     if(push[e])begin
      for(integer w=0;w<WORDS;w++)queue[e][tail[e]][w]<=stage[e][w];
      tail[e]<=tail[e]+1'b1;
     end
     if(pop[1-e])head[e]<=head[e]+1'b1;
     if(valid[e])begin
      if(|err[e])errors[e]<=errors[e]|err[e];
      else if(wr[e])case(addr[e])
       'h10:synced[e]<=1;
       'h14:irq_enable[e]<=data[e][0];
       'h20:ack_seq[e]<=data[e];
       'h24:errors[e]<=errors[e]&~data[e];
       default:if(addr[e]>='h40 && addr[e]<='h60)stage[e][(addr[e]-'h40)>>2]<=data[e];
      endcase
     end
    end
   end
  end
 end
endmodule
