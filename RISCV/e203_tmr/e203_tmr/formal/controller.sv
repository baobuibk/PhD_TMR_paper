// Specification monitor is outside the fault population. No golden DUT copy.
module formal_top(input clk, input fi_fire, input [7:0] fi_index, input [7:0] env,
                  output [7:0] bad);
parameter FI_ENABLE=0, FI_WIDTH=2, FI_FIRST=7, FI_LAST=20, MODE=0;
wire enabled, irq;
wire [1:0] mon_state;
wire [31:0] mon_wd;
wire [31:0] prdata;
reg completed = 0;
`include "common.svh"
// Legal two-cycle APB writes: watchdog=4, then mode/enable/IRQ.
wire psel = cycle>=2 && cycle<=5;
wire penable = cycle==3 || cycle==5;
wire [11:0] paddr = cycle<=3 ? 12'h014 : 12'h000;
wire [31:0] pwdata = cycle<=3 ? 32'd4 : (MODE==0 ? 32'd1 : 32'd7);
wire request = cycle==7;
wire claim = MODE==1 && cycle==10;
reg [3:0] service_age = 0;
wire done = service_age==8;
always @(posedge clk) begin
    if (!reset_n || !enabled) service_age <= 0;
    else if (service_age < 8) service_age <= service_age+1;
    if (enabled && done) completed <= 1;
end
// Track acceptance independently of the injected FSM state.
reg outstanding = 0;
reg started = 0;
reg [7:0] errors = 0;
always @(posedge clk) if (reset_n) begin
    if (enabled && !done) outstanding <= 1;
    if (done) outstanding <= 0;
    if (enabled) started <= 1;
    if (outstanding && !enabled) errors[0] <= 1; // dropped before service done
    if (cycle==16 && !started) errors[1] <= 1; // missed request/watchdog
    if (cycle==32 && !completed) errors[2] <= 1; // bounded completion
    if (cycle==8 && MODE!=0 && !irq) errors[3] <= 1;
    if (enabled && cycle < (MODE==0 ? 8 : MODE==1 ? 11 : 12)) errors[4]<=1; // no recovery before mode trigger
end
assign bad=errors;
// @DUT@
endmodule
