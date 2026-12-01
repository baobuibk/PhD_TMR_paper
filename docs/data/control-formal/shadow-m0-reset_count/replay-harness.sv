// Restore sequence checker counts actual write transactions, not DUT done flags.
module formal_top(input clk, input fi_fire, input [7:0] fi_index, input [7:0] env,
                  output [7:0] bad);
parameter FI_ENABLE=1, FI_WIDTH=2, FI_FIRST=4, FI_LAST=40, MODE=0;
wire rf_we, csr_we, pc_ena, done, core_reset, restore;
wire [4:0] rf_addr;
wire [11:0] csr_addr;
wire [31:0] rf_data, csr_data;
wire mon_go, mon_rf_done, mon_csr_done;
reg completed=0;
`include "/home/buildmachine/TMR_FPGA/PhD_TMR_paper/RISCV/e203_tmr/e203_tmr/build/formal/runs/20261105_112923_final/shadow/shadow-m0-reset_count/common.svh"
wire recovery = cycle >= 3;
// Independent environment: quiet may arrive during cycles 4..8, remains high.
reg quiet_seen=0;
wire quiet = quiet_seen || (cycle>=4 && env[0]) || cycle>=8;
always @(posedge clk) if (quiet) quiet_seen<=1;
reg [31:0] rf_seen=0;
reg [20:0] csr_seen=0;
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
      12'h343:csr_slot=6; 12'h344:csr_slot=7; 12'h301:csr_slot=8;
      12'hf11:csr_slot=9; 12'hf12:csr_slot=10; 12'hf13:csr_slot=11;
      12'hf14:csr_slot=12;12'hb00:csr_slot=13;12'hb80:csr_slot=14;
      12'hb02:csr_slot=15;12'hb82:csr_slot=16;12'hbff:csr_slot=17;
      12'hbfe:csr_slot=18;12'hbfd:csr_slot=19;12'hbf0:csr_slot=20;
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
        if(rf_seen!=32'hffffffff || csr_seen!=21'h1fffff || rf_count!=32 || csr_count!=21) errors[3]<=1;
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
shadow_register dut (.clk(clk),
.rst_n(reset_n),
.pc_we(1'b0),
.pc_wdata(32'b0),
.i_rf_we(1'b0),
.i_rf_waddr(5'b0),
.i_rf_wdata(32'b0),
.csr_ena(1'b0),
.csr_idx(12'b0),
.csr_rd_en(1'b0),
.csr_wr_en(1'b0),
.read_csr_dat(),
.wbck_csr_dat(32'b0),
.rd_sel(2'b0),
.rd_rf_addr(5'b0),
.rd_csr_addr(6'b0),
.r_data(),
.r_data_valid(),
.single_err(),
.double_err(),
.o_rf_we(rf_we),
.o_rf_waddr(rf_addr),
.o_rf_wdata(rf_data),
.o_csr_we(csr_we),
.o_csr_waddr(csr_addr),
.o_csr_wdata(csr_data),
.recover_en(recovery),
.i_hmr_quiet(quiet),
.i_resume_pc(32'h80000100),
.o_restore_active(restore),
.o_core_rst(core_reset),
.o_drain_tmo(),
.i_cmt_badaddr(32'b0),
.i_cmt_badaddr_ena(1'b0),
.i_cmt_epc(32'b0),
.i_cmt_epc_ena(1'b0),
.i_cmt_cause(32'b0),
.i_cmt_cause_ena(1'b0),
.i_cmt_instret_ena(1'b0),
.i_cmt_status_ena(1'b0),
.i_cmt_mret_ena(1'b0),
.o_pc_shadow(),
.o_pc_ena(pc_ena),
.o_recover_done(done));
assign mon_go=dut.restore_go_q;
assign mon_rf_done=dut.done_rf;
assign mon_csr_done=dut.done_csr;

endmodule
