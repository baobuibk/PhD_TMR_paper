// Restore sequence checker counts actual write transactions, not DUT done flags.
module formal_top(input clk, input fi_fire, input [7:0] fi_index, input [7:0] env,
                  output [7:0] bad);
parameter FI_ENABLE=0, FI_WIDTH=1, FI_FIRST=4, FI_LAST=40, MODE=0;
wire rf_we, csr_we, pc_ena, done, core_reset, restore;
wire [4:0] rf_addr;
wire [11:0] csr_addr;
wire [31:0] rf_data, csr_data;
wire mon_go, mon_rf_done, mon_csr_done;
reg completed=0;
`include "common.svh"
wire recovery = cycle >= 3;
// Independent environment: quiet may arrive during cycles 4..8, remains high.
reg quiet_seen=0;
wire quiet = quiet_seen || (cycle>=4 && env[0]) || cycle>=8;
always @(posedge clk) if (quiet) quiet_seen<=1;
reg [31:0] rf_seen=0;
reg [15:0] csr_seen=0;
reg [5:0] rf_count=0, csr_count=0;
reg [3:0] reset_count=0;
reg [1:0] pc_count=0;
reg quiet_observed=0, pc_observed=0;
reg [7:0] errors=0;
integer csr_slot;
always @* begin
    case(csr_addr)
      12'h300:csr_slot=0; 12'h304:csr_slot=1; 12'h305:csr_slot=2;
      12'h340:csr_slot=3; 12'h341:csr_slot=4; 12'h342:csr_slot=5;
      12'h343:csr_slot=6; 12'h344:csr_slot=7;
      // HMR/TMR V1: 16-slot inventory (tmro_core_pkg::restore_address with
      // TMRO_V1); misa and the four identity CSRs are no longer restored.
      12'hb00:csr_slot=8; 12'hb80:csr_slot=9; 12'hb02:csr_slot=10;
      12'hb82:csr_slot=11;12'hbff:csr_slot=12;12'hbfe:csr_slot=13;
      12'hbfd:csr_slot=14;12'hbf0:csr_slot=15;
      default:csr_slot=-1;
    endcase
end
always @(posedge clk) if(reset_n) begin
    if(recovery && quiet) quiet_observed<=1;
    if(core_reset) reset_count<=reset_count+1;
    if((restore || core_reset) && !quiet_observed) errors[0]<=1;
    if((rf_we || csr_we) && (reset_count!=3 || core_reset)) errors[1]<=1;
    if(rf_we) begin
        if(rf_seen[rf_addr]) errors[2]<=1;
        rf_seen[rf_addr]<=1;rf_count<=rf_count+1;
    end
    if(csr_we) begin
        if(csr_slot<0) errors[2]<=1;
        else begin
            if(csr_seen[csr_slot]) errors[2]<=1;
            csr_seen[csr_slot]<=1;
        end
        csr_count<=csr_count+1;
    end
    if(pc_ena) begin
        if(rf_seen!=32'hffffffff || csr_seen!=16'hffff || rf_count!=32 || csr_count!=16) errors[3]<=1;
        if(pc_count!=0) errors[4]<=1;
        pc_count<=pc_count+1;pc_observed<=1;
    end
    if(done) begin
        if(!pc_observed || !restore) errors[5]<=1;
        completed<=1;
    end
    if(cycle==58 && !completed) errors[6]<=1;
end
assign bad=errors;
// @DUT@
endmodule
