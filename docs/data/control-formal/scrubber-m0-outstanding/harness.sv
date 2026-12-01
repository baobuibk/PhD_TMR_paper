// One outstanding memory transaction; owner tracked independently of scrubber.
module formal_top(input clk, input fi_fire, input [7:0] fi_index, input [7:0] env,
                  output [7:0] bad);
parameter FI_ENABLE=1, FI_WIDTH=1, FI_FIRST=4, FI_LAST=24, MODE=0;
wire xv,xready,xrv,mv,mrv,mrr,scrub_rsp;
wire xrr=env[3];
wire mready=env[1];
wire [15:0] ma;
wire mr;
wire [1:0] mon_state;
wire mon_outs;
reg completed=0;
`define COVER_CYCLE 28
`include "/home/buildmachine/TMR_FPGA/PhD_TMR_paper/RISCV/e203_tmr/e203_tmr/build/formal/runs/20261105_112923_final/scrubber/scrubber-m0-outstanding/common.svh"
reg pending=0, owner=0;
reg [3:0] age=0;
reg xwaiting=0;
reg [15:0] expected_scrub_addr=0;
reg [7:0] errors=0;
// External source holds valid until accepted, never pipelines requests.
assign xv=reset_n && !xwaiting && (env[0] || offered);
reg offered=0;
always @(posedge clk) begin
    if(!reset_n) offered<=0;
    else if(xv && !xready) offered<=1;
    else if(xv && xready) offered<=0;
end
assign mrv=pending && (age>=3 || env[2]);
always @(posedge clk) if(reset_n) begin
    if(xv && xready) xwaiting<=1;
    if(xrv && xrr) begin xwaiting<=0;completed<=1;end
    if(mv && mready) begin
        if(pending) errors[0]<=1;
        pending<=1;owner<=xv && xready;age<=0;
        if (!(xv && xready) && (ma!=expected_scrub_addr || !mr)) errors[4]<=1;
    end
    if(pending && age<15) age<=age+1;
    if(pending && age>=6) errors[5]<=1; // bounded response with ready receiver
    if(mrv && mrr) begin
        if(owner && !(xrv && xrr)) errors[1]<=1; // lost CPU response
        if(!owner && xrv) errors[2]<=1; // scrub response leaked to CPU
        pending<=0;
        if(!owner) expected_scrub_addr<=expected_scrub_addr+16'd4;
    end
    if(xrv && (!pending || !owner)) errors[2]<=1;
    if(mv && mready && xv && xready && (ma!=16'h0040 || !mr)) errors[3]<=1;
end
`ifdef FORMAL
// Ready can stall; memory accepts at most one outstanding request.
always @* begin
    assume(xrr);
    if(pending) assume(!mready);
end
`endif
assign bad=errors;
tcm_scrubber_fi dut (.clk(clk),
.rst_n(reset_n),
.scrub_en(1'b1),
.interval(16'd2),
.x_cmd_valid(xv),
.x_cmd_ready(xready),
.x_cmd_addr(16'h0040),
.x_cmd_read(1'b1),
.x_cmd_wdata(32'b0),
.x_cmd_wmask(4'b0),
.x_rsp_valid(xrv),
.x_rsp_ready(xrr),
.x_rsp_err(),
.x_rsp_rdata(),
.m_cmd_valid(mv),
.m_cmd_ready(mready),
.m_cmd_addr(ma),
.m_cmd_read(mr),
.m_cmd_wdata(),
.m_cmd_wmask(),
.m_rsp_valid(mrv),
.m_rsp_ready(mrr),
.m_rsp_err(1'b0),
.m_rsp_rdata(32'b0),
.scrub_rsp(scrub_rsp),
.scrub_pass_ev(),
.fi_mask(fi_mask),.mon_state(mon_state),.mon_outs(mon_outs));
endmodule
