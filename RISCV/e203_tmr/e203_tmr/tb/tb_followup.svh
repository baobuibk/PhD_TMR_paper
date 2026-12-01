// F-2 follow-up: stored-state SEU, PI control oracle inputs, phase/flash tests.
`define FMAIN u_e203_soc_top.u_e203_subsys_top.u_e203_subsys_main
`define FCPU `FMAIN.u_e203_cpu_top.u_e203_cpu
`define FCORE(c) `FCPU.gen_cores[c].u_e203_core
`define FRF(c,r) `FCORE(c).u_e203_exu.u_e203_exu_regfile.regfile[r].rfno0.rf_dffl.qout_r
`define FCSR(c) `FCORE(c).u_e203_exu.u_e203_exu_csr
`define FSH `FCPU.u_triple_unit.u_shadow_register
`define FSUP `FMAIN.u_safety_supervisor

integer f_case=0, f_cycle=0, f_csv=0, f_gpio_log=0, f_checks=0;
integer f_injections=0, f_core, f_target, f_bit, f_phase=-1;
integer f_first=-1, f_second=-1, f_fatal=-1, f_recoveries=0;
integer f_release=-1, f_start=-1, f_finish=-1, f_writes=0;
integer f_reset_pulses=0, f_reset_width=0, f_last_reset_width=0;
integer f_deadline=2400, f_delay=0, f_done_first=-1, f_gap_max=0, f_last_write=-1;
reg f_prev_critical=0, f_prev_done=0, f_prev_reset=0;
reg f_abort_requested=0;
reg [31:0] f_pre, f_post;
event f_seu;
wire f_crit0 = (`FCORE(0).u_e203_exu.u_e203_exu_regfile.rf_r[26] == 1);
wire f_crit1 = (`FCORE(1).u_e203_exu.u_e203_exu_regfile.rf_r[26] == 1);
wire f_crit2 = (`FCORE(2).u_e203_exu.u_e203_exu_regfile.rf_r[26] == 1);
wire pw_fu_critical = (f_crit0 & f_crit1) | (f_crit0 & f_crit2) | (f_crit1 & f_crit2);
wire [31:0] pw_fu_ready = `FCORE(0).u_e203_exu.u_e203_exu_regfile.rf_r[25];
wire [31:0] pw_fu_boot = `FCORE(0).u_e203_exu.u_e203_exu_regfile.rf_r[24];
wire [2:0] pw_fu_pair = `FMAIN.safety_pair_diff;
wire [2:0] pw_fu_suspect = `FMAIN.safety_suspect;
wire [2:0] pw_fu_state = `FMAIN.safety_state;
wire [2:0] pw_fu_state_raw = `FSUP.u_state.q0;
wire [31:0] pw_fu_timer_raw = `FSUP.u_timer.q0;
wire pw_fu_safe_latched = `FSUP.safe_q;
wire pw_fu_safe = `FMAIN.safety_safe_active;
wire pw_fu_reset = `FMAIN.safety_reset_req;
wire pw_fu_recover = `FCPU.hmr_drain;
wire pw_fu_restore = `FCPU.i_core_sel[0];
wire pw_fu_done = `FMAIN.safety_recover_done;
wire [31:0] pw_fu_gpio = u_e203_soc_top.io_pads_gpioB_o_oval;
wire [31:0] pw_fu_rf0 = `FRF(0,21);
wire [31:0] pw_fu_rf1 = `FRF(1,21);
wire [31:0] pw_fu_csr0 = `FCSR(0).mscratch_dfflr.qout_r;
wire [31:0] pw_fu_csr1 = `FCSR(1).mscratch_dfflr.qout_r;

task f_trace;
  if(f_csv) $fdisplay(f_csv,"%0d,%0.2f,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d",
    f_cycle,$realtime,pw_fu_state,pw_fu_pair,pw_fu_suspect,pw_fu_critical,
    `FMAIN.hmr_irq,`FMAIN.hmr_claim,pw_fu_recover,pw_fu_restore,pw_fu_done,
    pw_fu_safe,pw_fu_reset,pw_fu_gpio,f_injections,pw_fu_boot,f_phase,`FSUP.settle_q,pw_fu_state_raw,pw_fu_timer_raw,pw_fu_safe_latched);
endtask

task f_require(input bit condition, input string message);
  if (!condition) begin
    $display("TEST_FAIL [FOLLOWUP] case=%0d cycle=%0d %s",f_case,f_cycle,message);
    $fatal(1,"%s",message);
  end else f_checks=f_checks+1;
endtask

for(genvar fc=0; fc<3; fc++) begin: f_mutate
  always @(f_seu) if(f_core==fc) begin
    case(f_target)
      0: begin f_pre=`FRF(fc,21); `FRF(fc,21)=f_pre ^ (32'b1 << f_bit); f_post=`FRF(fc,21); end
      1: begin f_pre=`FCSR(fc).mscratch_dfflr.qout_r;
               `FCSR(fc).mscratch_dfflr.qout_r=f_pre ^ (32'b1 << f_bit);
               f_post=`FCSR(fc).mscratch_dfflr.qout_r; end
      2: begin f_pre=`FRF(fc,23); `FRF(fc,23)=f_pre ^ (32'b1 << f_bit); f_post=`FRF(fc,23); end
      3: begin f_pre=`FCORE(fc).u_e203_ifu.u_e203_ifu_ifetch.pc_dfflr.qout_r;
               `FCORE(fc).u_e203_ifu.u_e203_ifu_ifetch.pc_dfflr.qout_r=f_pre ^ (32'b1 << f_bit);
               f_post=`FCORE(fc).u_e203_ifu.u_e203_ifu_ifetch.pc_dfflr.qout_r; end
    endcase
  end
end

task f_inject(input integer core_id,input integer target_id,input integer bit_id);
  @(negedge `FMAIN.hfclk); #0.2;
  f_core=core_id;f_target=target_id;f_bit=bit_id;
  -> f_seu;
  #0.2;
  f_require(!$isunknown(f_pre) && !$isunknown(f_post),"unknown injection target");
  f_require(f_post === (f_pre ^ (32'b1 << f_bit)),"SEU not confirmed");
  f_injections=f_injections+1;
  if(f_first<0) f_first=f_cycle; else f_second=f_cycle;
  $display("[FOLLOWUP-INJECT] case=%0d cycle=%0d core=%0d target=%0d bit=%0d pre=%08h post=%08h phase=%0d",
    f_case,f_cycle,f_core,f_target,f_bit,f_pre,f_post,f_phase);
endtask

task f_trigger_job;
  wait(pw_fu_ready===32'h1234 && !pw_fu_critical && pw_fu_state==0);
  @(negedge `FMAIN.hfclk);
  f_release=f_cycle;f_start=-1;f_finish=-1;f_writes=0;f_last_write=-1;f_gap_max=0;
  force `FMAIN.gpioB_irq=1'b1;
  wait(pw_fu_critical);
  @(negedge `FMAIN.hfclk);
  release `FMAIN.gpioB_irq;
endtask

task f_dump_signature;
  integer word_id, fd;
  string filename;
  if(!$value$plusargs("FOLLOWUP_SIGNATURE=%s",filename)) filename="followup.sig";
  fd=$fopen(filename,"w");
  f_require(fd!=0,"signature file open");
  for(word_id=0; word_id<32;word_id=word_id+1) begin
    $fdisplay(fd,"%0d %08h %08h %08h %08h %08h %08h",word_id,
      `DTCM_N(0).mem_r[64+word_id],`DTCM_N(1).mem_r[64+word_id],`DTCM_N(2).mem_r[64+word_id],
      `DTCM_N(0).mem_r[192+word_id],`DTCM_N(1).mem_r[192+word_id],`DTCM_N(2).mem_r[192+word_id]);
  end
  $fdisplay(fd,"checksum %08h %08h %08h",`DTCM_N(0).mem_r[128],`DTCM_N(1).mem_r[128],`DTCM_N(2).mem_r[128]);
  $fclose(fd);
endtask

task f_wait_job;
  wait(f_finish>=0);
  f_require(f_finish-f_release <= f_deadline,"critical task missed synthetic deadline");
  f_require(f_writes==32,"GPIO command count does not match 32 samples");
  f_dump_signature();
endtask

always @(posedge `FMAIN.hfclk) begin: f_monitor
  reg gpio_write;
  reg [31:0] gpio_value;
  gpio_write = `FMAIN.u_e203_subsys_perips.gpioB_apb_pselx &&
      `FMAIN.u_e203_subsys_perips.gpioB_apb_penable &&
      `FMAIN.u_e203_subsys_perips.gpioB_apb_pwrite &&
      (`FMAIN.u_e203_subsys_perips.gpioB_apb_paddr[5:2]==2);
  gpio_value=`FMAIN.u_e203_subsys_perips.gpioB_apb_pwdata;
  #0.1;
  f_cycle=f_cycle+1;
  if(pw_fu_critical && !f_prev_critical) f_start=f_cycle;
  if(!pw_fu_critical && f_prev_critical && !pw_fu_safe &&
     `DTCM_N(0).mem_r[129]===1) f_finish=f_cycle;
  if(pw_fu_done && !f_prev_done) begin f_recoveries=f_recoveries+1; if(f_done_first<0) f_done_first=f_cycle; end
  if(pw_fu_reset && !f_prev_reset) f_reset_pulses=f_reset_pulses+1;
  if(pw_fu_reset) f_reset_width=f_reset_width+1;
  else if(f_prev_reset) begin f_last_reset_width=f_reset_width;f_reset_width=0;end
  f_prev_reset=pw_fu_reset; f_prev_done=pw_fu_done; f_prev_critical=pw_fu_critical;
  if(pw_fu_safe && f_fatal<0) f_fatal=f_cycle;
  if(gpio_write && pw_fu_critical && !pw_fu_safe) begin
    f_writes=f_writes+1;
    if(f_last_write>=0 && f_cycle-f_last_write>f_gap_max) f_gap_max=f_cycle-f_last_write;
    f_last_write=f_cycle;
    if(f_gpio_log) $fdisplay(f_gpio_log,"%0d,%0d,%0d,%0d,%0d",f_cycle,pw_fu_boot,f_writes-1,gpio_value,pw_fu_gpio);
    f_require(pw_fu_gpio===gpio_value,"accepted actuator command differs from pad");
  end
  if(rst_n && !`FMAIN.raw_main_rst) begin
    f_require(!$isunknown({pw_fu_state,pw_fu_safe,pw_fu_reset}),"unknown supervisor outputs");
    if(pw_fu_safe) f_require(pw_fu_gpio===0,"unsafe GPIO in fail-safe state");
    if(`FMAIN.safety_isolate) f_require(
      {`FCPU.ppi_icb_cmd_valid,`FCPU.plic_icb_cmd_valid,`FCPU.clint_icb_cmd_valid,
       `FCPU.fio_icb_cmd_valid,`FCPU.mem_icb_cmd_valid,`FCPU.ifu2itcm_icb_cmd_valid,
       `FCPU.lsu2itcm_icb_cmd_valid,`FCPU.lsu2dtcm_icb_cmd_valid}===8'b0,"command escaped isolation");
  end
  f_trace();
end

initial begin: f_driver
  string path;
  integer delay_cycles, k;
  bit signature_valid;
  string outcome;
  if(!$value$plusargs("FOLLOWUP_CASE=%d",f_case)) $fatal(1,"FOLLOWUP_CASE required");
  if(!$value$plusargs("FOLLOWUP_CSV=%s",path)) path="followup.csv";
  f_csv=$fopen(path,"w");f_require(f_csv!=0,"trace open");
  $fdisplay(f_csv,"cycle,time_ns,state,pair,suspect,critical,irq,claim,recover,restore,done,safe,reset,gpio,injections,boot,phase,settle,state_raw,timer_raw,safe_latched");
  if(!$value$plusargs("FOLLOWUP_GPIO=%s",path)) path="followup-gpio.csv";
  f_gpio_log=$fopen(path,"w");f_require(f_gpio_log!=0,"GPIO log open");
  $fdisplay(f_gpio_log,"cycle,boot,index,command,pad");
  if($value$plusargs("FOLLOWUP_DEADLINE=%d",f_deadline)) ;
  if($value$plusargs("FOLLOWUP_DELAY=%d",f_delay)) ;
  wait(pw_fu_ready===32'h1234);
  f_trigger_job();
  signature_valid=0;outcome="";
  if(f_case==0) begin
    f_wait_job();signature_valid=1;outcome="CONTROL_CORRECT";
    f_require(f_reset_pulses==0 && f_recoveries==0,"clean run recovered/reset");
  end else begin
    // f_delay (default 0) offsets the first SEU into the critical job; used by the defer-benefit sweep.
    repeat(f_delay) @(negedge `FMAIN.hfclk);
    if(f_case==2 || f_case==6 || f_case==7) f_inject(0,1,0);
    else f_inject(0,0,0);
    if(f_case==7) begin
      // This variant intentionally never reads mscratch inside the handler.
      f_inject(1,1,1);
      f_wait_job();signature_valid=1;outcome="LATENT_CSR";
      f_require(!pw_fu_safe && pw_fu_suspect==0,"latent CSR unexpectedly observed");
      f_require(`FCSR(0).mscratch_dfflr.qout_r==32'h55aa33cd &&
                `FCSR(1).mscratch_dfflr.qout_r==32'h55aa33ce,"latent CSR not retained");
    end else begin
      wait(pw_fu_suspect!=0);
      // Case 16 is the immediate-recovery control: hardware recovery is allowed to interrupt the handler.
      if(f_case!=16) f_require(pw_fu_critical && !pw_fu_recover,"first fault interrupted critical service");
      if(f_case==1 || f_case==2 || f_case==16) begin
        f_wait_job();signature_valid=1;
        wait(f_recoveries>=1);
        repeat(32) @(negedge `FMAIN.hfclk);
        f_require(f_reset_pulses==0,"single state SEU caused operational reset");
        outcome=(f_case==16)?"CONTROL_CORRECT_RECOVERED_IMMEDIATE":"CONTROL_CORRECT_RECOVERED";
      end else begin
        if(f_case>=8 && f_case<=15) begin
          f_phase=f_case-8;
          case(f_phase)
            0: wait(pw_fu_recover && !pw_fu_restore);
            1: wait(`FSH.freeze_q);
            2: wait(`FCPU.hmr_core_rst);
            3: wait(`FSH.o_rf_we && `FSH.o_rf_waddr==15);
            4: wait(`FSH.o_csr_we);
            5: wait(`FSH.o_pc_ena);
            6: wait(pw_fu_done);
            7: begin wait(pw_fu_done); repeat(2) @(negedge `FMAIN.hfclk); end
          endcase
          $display("[FOLLOWUP-PHASE] case=%0d phase=%0d reached=%0d",f_case,f_phase,f_cycle);
          f_inject(1,2,4);
          repeat(800) @(negedge `FMAIN.hfclk);
          if(pw_fu_safe) outcome="PHASE_SAFE_RESET";
          else begin
            f_require(`FRF(0,23)===`FRF(1,23) && `FRF(1,23)===`FRF(2,23),"phase SEU left divergent heartbeat");
            outcome=(f_recoveries>1)?"PHASE_RECOVERED":"PHASE_MASKED";
          end
          // First control job must retain its independent signature.
          if(!pw_fu_safe) begin f_dump_signature();signature_valid=1;end
        end else begin
          delay_cycles=(f_case==3)?1:(f_case==5)?32:8;
          repeat(delay_cycles) @(negedge `FMAIN.hfclk);
          f_abort_requested=1;
          if(f_case==6) f_inject(1,1,0); else f_inject(1,0,0);
          wait(pw_fu_safe);
          f_require(pw_fu_critical,"second state SEU did not interrupt active critical task");
          if(f_case==40) begin
            @(negedge `FMAIN.hfclk);#0.2;
            f_pre=`FSUP.u_state.q0;`FSUP.u_state.q0=`FSUP.u_state.q0 ^ 3'b001;
            f_require(!$isunknown(f_pre) && $countones(f_pre ^ `FSUP.u_state.q0)==1,"supervisor state SEU not confirmed");
            #0.2;f_trace();
            $display("[FOLLOWUP-SUPERVISOR] target=state pre=%0d post=%0d safe=%0d gpio=%0d",f_pre,`FSUP.u_state.q0,pw_fu_safe,pw_fu_gpio);
            f_require(pw_fu_safe && pw_fu_gpio==0,"supervisor SEU released actuator without boot ACK");
          end
          wait(pw_fu_reset);
          if(f_case==41) begin
            repeat(3) @(negedge `FMAIN.hfclk);#0.2;
            f_pre=`FSUP.u_timer.q0;`FSUP.u_timer.q0=`FSUP.u_timer.q0 ^ 32'h100;
            f_require(!$isunknown(f_pre) && $countones(f_pre ^ `FSUP.u_timer.q0)==1,"supervisor timer SEU not confirmed");
            #0.2;f_trace();
            $display("[FOLLOWUP-SUPERVISOR] target=reset_timer pre=%0d post=%0d",f_pre,`FSUP.u_timer.q0);
            repeat(40) @(negedge `FMAIN.hfclk);
            f_require(pw_fu_state!=2,"supervisor timer SEU leaves reset stuck beyond bound");
          end
`ifdef SPI_LOAD
          // Prove warm boot actually fetches flash, not retained program bytes.
          @(negedge `FMAIN.hfclk);
          for(k=0;k<`E203_ITCM_RAM_DP;k=k+1) tcm_write_itcm(k,64'b0);
          if(f_case==31) begin
            u_spi_flash.mem[SPI_PAYLOAD_OFF]=8'hff;
            u_spi_flash.mem[SPI_PAYLOAD_OFF+1]=8'hff;
            u_spi_flash.mem[SPI_PAYLOAD_OFF+2]=8'hff;
            u_spi_flash.mem[SPI_PAYLOAD_OFF+3]=8'hff;
          end
`endif
          wait(pw_fu_state==3);
          @(negedge `FMAIN.hfclk);
          f_require(f_last_reset_width==16,"reset request width");
          if(f_case==31) begin
            wait(pw_fu_state==4);
            outcome="BAD_FLASH_LOCKED";
            f_require(pw_fu_safe && pw_fu_reset,"bad flash released outputs");
          end else begin
            wait(pw_fu_state==0 && pw_fu_boot==2 && pw_fu_ready===32'h1234);
            f_trigger_job();f_wait_job();signature_valid=1;
            outcome=(f_case==30)?"FLASH_REBOOT_CONTROL_CORRECT":"STATE_SEU_RESET_CONTROL_CORRECT";
          end
        end
      end
    end
  end
  repeat(3) @(negedge `FMAIN.hfclk);
  $display("[FOLLOWUP-RESULT] case=%0d outcome=%s checks=%0d injections=%0d first=%0d second=%0d fatal=%0d recoveries=%0d resets=%0d release=%0d start=%0d finish=%0d response=%0d deadline=%0d signature=%0d inject_delay=%0d done_first=%0d max_cmd_gap=%0d",
    f_case,outcome,f_checks,f_injections,f_first,f_second,f_fatal,f_recoveries,f_reset_pulses,
    f_release,f_start,f_finish,f_finish-f_release,f_deadline,signature_valid,f_delay,f_done_first,f_gap_max);
  $display("TEST_PASS [FOLLOWUP]");
  $fclose(f_csv);$fclose(f_gpio_log); f_csv=0;f_gpio_log=0;$finish;
end
initial begin
  #10000000;
  $display("TEST_FAIL [FOLLOWUP] timeout case=%0d cycle=%0d state=%0d pair=%0d suspect=%0d recoveries=%0d start=%0d finish=%0d injections=%0d",
      f_case,f_cycle,pw_fu_state,pw_fu_pair,pw_fu_suspect,f_recoveries,f_start,f_finish,f_injections);
  $fatal(1,"follow-up timeout");
end
`undef FMAIN
`undef FCPU
`undef FCORE
`undef FRF
`undef FCSR
`undef FSH
`undef FSUP
