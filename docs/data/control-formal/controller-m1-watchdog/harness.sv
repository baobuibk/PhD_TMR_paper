// Specification monitor is outside the fault population. No golden DUT copy.
module formal_top(input clk, input fi_fire, input [7:0] fi_index, input [7:0] env,
                  output [7:0] bad);
parameter FI_ENABLE=1, FI_WIDTH=32, FI_FIRST=7, FI_LAST=20, MODE=1;
wire enabled, irq;
wire [1:0] mon_state;
wire [31:0] mon_wd;
wire [31:0] prdata;
reg completed = 0;
`include "/home/buildmachine/TMR_FPGA/PhD_TMR_paper/RISCV/e203_tmr/e203_tmr/build/formal/runs/20261105_112923_final/controller/controller-m1-watchdog/common.svh"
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
csr_triple_controller_fi dut (.PCLK(clk),
.PRESETn(reset_n),
.PADDR(paddr),
.PWDATA(pwdata),
.PWRITE(1'b1),
.PSEL(psel),
.PENABLE(penable),
.PRDATA(prdata),
.PREADY(),
.PSLVERR(),
.enable(enabled),
.error_mask(),
.error({2'b0,request}),
.recover_done(done),
.hmr_claim(claim),
.o_hmr_irq(irq),
.o_hmr_irq_retract(),
.drain_tmo(1'b0),
.itcm_err_ev(3'b0),
.dtcm_err_ev(3'b0),
.tcm_ctrl_err_ev(1'b0),
.itcm_scrub_hit(1'b0),
.itcm_err_addr(16'b0),
.dtcm_err_addr(16'b0),
.scrub_pass_ev(1'b0),
.dtcm_resync_ev(1'b0),
.o_scrub_en(),
.o_scrub_interval(),
.o_hmr_mem_irq(),
.fi_mask(fi_mask),.mon_state(mon_state),.mon_wd(mon_wd));
endmodule
