// HMR/TMR: observational MC support. Mutations remain in the existing injector.
// A golden run exports initialized target/cycle tuples; no outcome-based resampling.
integer mc_golden_fd=0,mc_window_first=64,mc_window_last=512,mc_horizon=12000;
integer mc_samples=0,mc_disagree=0,mc_unknown=0;
longint mc_arm_cycle=-1;
bit mc_observe=0,mc_reported=0;
string mc_golden_path;
initial begin
  mc_observe=$test$plusargs("MC_OBSERVE");
  if($value$plusargs("MC_FIRST=%d",mc_window_first));
  if($value$plusargs("MC_LAST=%d",mc_window_last));
  if($value$plusargs("MC_HORIZON=%d",mc_horizon));
  if(mc_horizon<1 || mc_window_first<1 || mc_window_last<mc_window_first)
    $fatal(1,"TEST_FAIL invalid MC observation configuration");
  if($value$plusargs("MC_GOLDEN=%s",mc_golden_path))begin
    mc_golden_fd=$fopen(mc_golden_path,"w");
    if(!mc_golden_fd)$fatal(1,"TEST_FAIL cannot open MC golden CSV");
    $fwrite(mc_golden_fd,"offset,core,target,reg,known\n");
  end
end
always @(posedge bench_active) if(mc_golden_fd) mc_arm_cycle=fi_cyc;
// Same sampling edge as mutation, after the injector's post-XOR readback delay.
always @(negedge `U_CPU.clk)begin: mc_sample
  integer offset;reg [31:0] a,b,c;
  #0.02;
  if(mc_golden_fd && bench_active && mc_arm_cycle>=0)begin
    offset=fi_cyc-mc_arm_cycle;
    if(offset>=mc_window_first && offset<=mc_window_last)begin
      for(integer core=0;core<3;core++)begin
        $fwrite(mc_golden_fd,"%0d,%0d,rf,10,%0d\n",offset,core,!$isunknown(fi_rf_w[core][10]));
        $fwrite(mc_golden_fd,"%0d,%0d,rf,14,%0d\n",offset,core,!$isunknown(fi_rf_w[core][14]));
        $fwrite(mc_golden_fd,"%0d,%0d,rf,15,%0d\n",offset,core,!$isunknown(fi_rf_w[core][15]));
        $fwrite(mc_golden_fd,"%0d,%0d,csr,mscratch,%0d\n",offset,core,!$isunknown(fi_mscr_w[core]));
        $fwrite(mc_golden_fd,"%0d,%0d,csr,mtvec,%0d\n",offset,core,!$isunknown(fi_mtvec_w[core]));
      end
    end
  end
  if(mc_observe && fi_injected && fi_cyc-fi_inj_cyc<mc_horizon)begin
    if(fi_target==FI_T_RF)begin a=fi_rf_w[0][fi_reg];b=fi_rf_w[1][fi_reg];c=fi_rf_w[2][fi_reg];end
    else if(fi_reg==0)begin a=fi_mscr_w[0];b=fi_mscr_w[1];c=fi_mscr_w[2];end
    else begin a=fi_mtvec_w[0];b=fi_mtvec_w[1];c=fi_mtvec_w[2];end
    mc_samples++;
    if($isunknown({a,b,c}))mc_unknown++;
    if($isunknown({a,b,c}) || a!==b || b!==c)mc_disagree++;
  end
end

task automatic mc_final_report;
  if(!mc_reported)begin
    mc_reported=1;
    $display("[MC-OBS] horizon=%0d samples=%0d disagreement_cycles=%0d unknown_samples=%0d",mc_horizon,mc_samples,mc_disagree,mc_unknown);
  end
endtask
