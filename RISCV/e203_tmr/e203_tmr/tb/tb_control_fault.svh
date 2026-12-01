// HMR/TMR: replay representative formal control faults on the integrated SoC.
// +CONTROL_AUDIT enables independent monitors; +CONTROL_FI=state|reset_count|pc_issued.
// A normal FI_TARGET=pcout request triggers recovery; the control upset is a
// SECOND fault in this system-level scenario. It is not a single-SEU CPU trial.
bit control_audit=0, control_injected=0, control_pending=0;
string control_target="";
integer control_failures=0, control_reset_edges=0;
integer control_rcv_age=0;
reg [31:0] control_pre, control_post;
wire pw_control_injected=control_injected;
wire [31:0] pw_control_failures=control_failures;
wire pw_control_pending=control_pending;
initial begin
    control_audit=$test$plusargs("CONTROL_AUDIT");
    if($value$plusargs("CONTROL_FI=%s",control_target)) control_audit=1;
    if(control_target!="" && control_target!="state" && control_target!="reset_count" && control_target!="pc_issued")
        $fatal(1,"unknown CONTROL_FI target");
    if(control_target!="") begin
        wait(rst_n===1'b1);
        wait(`FI_RCV_SIG===1'b1);
        if(control_target=="state") begin
            @(posedge fi_clk_w); #0.02;
            control_pre={30'b0,`FI_CTRL.state_q};
            // Enum bit select deposit preserves the existing enum type.
            `FI_CTRL.state_q[0]=~`FI_CTRL.state_q[0];
            control_post={30'b0,`FI_CTRL.state_q};
        end else if(control_target=="reset_count") begin
            wait(`FI_SHDW.o_core_rst===1'b1); #0.02;
            control_pre={30'b0,`FI_SHDW.crst_cnt_q};
            `FI_SHDW.crst_cnt_q[0]=~`FI_SHDW.crst_cnt_q[0];
            control_post={30'b0,`FI_SHDW.crst_cnt_q};
        end else begin
            wait(`FI_SHDW.restore_go_q===1'b1); #0.02;
            control_pre={31'b0,`FI_SHDW.pc_reload_issued_q};
            `FI_SHDW.pc_reload_issued_q=~`FI_SHDW.pc_reload_issued_q;
            control_post={31'b0,`FI_SHDW.pc_reload_issued_q};
        end
        control_injected=1;
        $display("[CONTROL-INJECT] target=%s bit=0 pre=%08h post=%08h confirmed=%0d cycle=%0d",control_target,control_pre,control_post,(!$isunknown({control_pre,control_post}) && ((control_pre^control_post)==1)),fi_cyc);
        if($isunknown({control_pre,control_post}) || (control_pre^control_post)!=1)
            $fatal(1,"CONTROL injection not confirmed");
    end
end
always @(posedge fi_clk_w) if(control_audit && rst_n) begin
    if(control_pending && !`FI_RCV_SIG) begin
        control_failures++;
        $display("TEST_FAIL [CONTROL] recovery dropped before done cycle=%0d",fi_cyc);
        control_pending=0;
    end
    if(`FI_RCV_SIG) begin
        control_rcv_age++;
        if(`FI_SHDW.o_core_rst) control_reset_edges++;
        if((`FI_SHDW.o_rf_we || `FI_SHDW.o_csr_we) && control_reset_edges!=3) begin
            if(control_failures==0) $display("TEST_FAIL [CONTROL] restore after %0d reset edges, expected 3",control_reset_edges);
            control_failures++;
        end
        if(control_rcv_age==350) begin
            control_failures++;
            $display("TEST_FAIL [CONTROL] recovery did not complete in 350 cycles");
        end
        control_pending=!`FI_DONE_SIG;
    end else begin
        control_rcv_age=0;control_reset_edges=0;
    end
end
final begin
    if(control_audit) begin
        if(control_target!="" && !control_injected) $display("TEST_FAIL [CONTROL] injection never reached");
        $display("[CONTROL-RESULT] injected=%0d violations=%0d pending=%0d",control_injected,control_failures,control_pending);
    end
end
