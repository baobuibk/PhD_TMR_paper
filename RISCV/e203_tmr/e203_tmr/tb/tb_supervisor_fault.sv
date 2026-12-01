`timescale 1ns/1ps
// F-2 follow-up, hardened supervisor stored-SEU regression. A deposited upset is not
// repaired/forced by the bench. Violations remain DUT failures in the report.
module tb_supervisor_fault;
  reg clk=0, rst_n=0, ready=1, valid=1, done=0, ack=0;
  reg [2:0] pair=0;
  wire safe, isolate, reset_req;
  wire [2:0] state, suspect, cause;
  wire [31:0] count;
  integer test_id=0, cycles=0, violations=0, injected=0, reset_edges=0;
  integer healthy_seen=0, csv_fd=0;
  bit latched=0, permit_release=0, fatal_expected=0;
  string filename;
  safety_supervisor #(.BOOT_TIMEOUT(40)) dut(
    .clk(clk),.rst_n(rst_n),.domain_ready(ready),.pair_diff(pair),
    .compare_valid(valid),.recover_done(done),.boot_ack(ack),
    .safe_active(safe),.isolate(isolate),.reset_req(reset_req),
    .state_q(state),.suspect_q(suspect),.cause_q(cause),.fatal_count_q(count));
  always #5 clk=~clk;
  task violation(input string message);
    violations=violations+1;
    $display("[SUPERVISOR-VIOLATION] case=%0d cycle=%0d %s",test_id,cycles,message);
  endtask
  task observe(input bit edge_sample);
    if(latched && !permit_release && !safe) violation("SAFE_RELEASE_WITHOUT_QUALIFIED_ACK");
    if((state>4) && !isolate) violation("ILLEGAL_STATE_NOT_ISOLATED");
    if(test_id==13 && fatal_expected && count!=1) violation("FATAL_COUNT_CORRUPTED");
    if(test_id==14 && fatal_expected && cause!=1) violation("FATAL_CAUSE_CORRUPTED");
    if(state==3 && reset_edges<16) violation("BOOT_BEFORE_RESET_COMPLETED");
    if(state==2 && edge_sample) reset_edges=reset_edges+1;
    if(safe) latched=1;
    if(state==3 && pair==0) healthy_seen=healthy_seen+1;
    if(csv_fd) $fdisplay(csv_fd,"%0d,%0t,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d",
      cycles,$time,state,pair,suspect,safe,isolate,reset_req,dut.timer_q,dut.healthy_q,count,cause,ack,dut.u_state.q0,dut.u_timer.q0,dut.u_healthy.q0);
  endtask
  task tick;
    @(posedge clk); #1;cycles=cycles+1;observe(1);
  endtask
  task record_injection(input string target,input reg [31:0] before_value,input reg [31:0] after_value);
    if($isunknown(before_value) || $countones(before_value ^ after_value)!=1)
      $fatal(1,"invalid stored-state injection");
    injected=injected+1;
    $display("[SUPERVISOR-INJECT] case=%0d target=%s pre=%08h post=%08h",test_id,target,before_value,after_value);
    #1;
    // Observe combinational safety outputs in the half-cycle before correction.
    observe(0);
  endtask
  initial begin: run_case
    reg [31:0] previous;
    integer i;
    if(!$value$plusargs("CASE=%d",test_id)) test_id=0;
    if(!$value$plusargs("CSV=%s",filename)) filename="supervisor.csv";
    csv_fd=$fopen(filename,"w");
    $fdisplay(csv_fd,"cycle,time_ps,state,pair,suspect,safe,isolate,reset,timer,healthy,count,cause,ack,state_raw,timer_raw,healthy_raw");
    #2;rst_n=0;#10;rst_n=1;
    repeat(12) tick();
    pair=3'b011;tick();
    if(suspect!=1) $fatal(1,"baseline suspect not established");
    if(test_id>=1 && test_id<=3) begin
      @(negedge clk);previous=dut.u_suspect.q0;
      dut.u_suspect.q0=dut.u_suspect.q0 ^ (3'b1 << (test_id-1));
      record_injection("suspect",previous,dut.u_suspect.q0);
    end
    if(test_id==15) begin
      @(negedge clk);previous=dut.u_settle.q0;dut.u_settle.q0=dut.u_settle.q0 ^ 8;
      record_injection("settle",previous,dut.u_settle.q0);
    end
    pair=3'b110; // First two replicas now agree on a wrong value.
    repeat(3) tick();
    if(!safe) violation("SECOND_DISAGREEMENT_NOT_CONTAINED_WITHIN_3_EDGES");
    // Recreate the normal fatal sequence for independent downstream targets.
    if(test_id>=4 || test_id==0) begin
      rst_n=0;#2;rst_n=1;pair=0;
      latched=0;fatal_expected=0;reset_edges=0;
      repeat(10) tick();pair=3'b011;tick();pair=3'b110;tick();
      if(state!=1) $fatal(1,"baseline fatal transition missing");
      fatal_expected=1;
      if(test_id>=4 && test_id<=6) begin
        @(negedge clk);previous=dut.u_state.q0;dut.u_state.q0=dut.u_state.q0 ^ (3'b1 << (test_id-4));
        record_injection("state-isolate",previous,dut.u_state.q0);
      end
      i=0;
      while(state!=2 && i<8) begin tick();i=i+1;end
      if(state!=2 && state!=4) violation("RESET_NOT_STARTED_OR_LOCKED");
      if(state==2) begin
        pair=0;
        if(test_id==7) begin
          @(negedge clk);previous=dut.u_state.q0;dut.u_state.q0=dut.u_state.q0 ^ 2;
          record_injection("state-reset",previous,dut.u_state.q0);
        end
        if(test_id==8 || test_id==9) begin
          repeat(3) tick();@(negedge clk);previous=dut.u_timer.q0;
          dut.u_timer.q0=dut.u_timer.q0 ^ ((test_id==8)?1:256);
          record_injection("reset-timer",previous,dut.u_timer.q0);
        end
        if(test_id==13) begin
          @(negedge clk);previous=dut.u_fatal_count.q0;dut.u_fatal_count.q0=dut.u_fatal_count.q0 ^ 1;
          record_injection("fatal-count",previous,dut.u_fatal_count.q0);
        end
        if(test_id==14) begin
          @(negedge clk);previous=dut.u_cause.q0;dut.u_cause.q0=dut.u_cause.q0 ^ 1;
          record_injection("cause",previous,dut.u_cause.q0);
        end
      end
      i=0;
      while(state!=3 && i<40) begin tick();i=i+1;end
      if(state!=3 && state!=4) violation("BOOT_NOT_REACHED_WITHIN_BOUND");
      if(state==3) begin
        if(reset_edges!=16) violation("RESET_WIDTH_NOT_16_EDGES");
        if(test_id==10 || test_id==11) begin
          @(negedge clk);previous=dut.u_state.q0;dut.u_state.q0=dut.u_state.q0 ^ ((test_id==10)?1:2);
          record_injection("state-boot",previous,dut.u_state.q0);
        end
        if(test_id==12) begin
          @(negedge clk);previous=dut.u_healthy.q0;dut.u_healthy.q0=dut.u_healthy.q0 ^ 8;
          record_injection("healthy",previous,dut.u_healthy.q0);
          ack=1;tick();ack=0;
          if(!safe) violation("BOOT_RELEASE_BEFORE_8_HEALTHY_EDGES");
        end
        if(test_id==17) begin
          @(negedge clk);previous=dut.u_timer.q0;dut.u_timer.q0=dut.u_timer.q0 ^ 32768;
          record_injection("boot-timer",previous,dut.u_timer.q0);
        end
        if(test_id==16 || test_id==17) begin
          repeat(45) tick();
          if(state!=4) violation("BOOT_TIMEOUT_NOT_LOCKED");
          if(test_id==16 && state==4) begin
            @(negedge clk);previous=dut.u_state.q0;dut.u_state.q0=dut.u_state.q0 ^ 4;
            record_injection("state-locked",previous,dut.u_state.q0);
            repeat(3) tick();
          end
        end else begin
          // A state upset may conservatively restart reset. Only present
          // a qualified ACK once BOOT and eight actual healthy ticks exist.
          i=0;
          while(!(state==3 && dut.healthy_q>=8) && state!=4 && i<80) begin tick();i=i+1;end
          if(state==3 && dut.healthy_q>=8) begin
            permit_release=1;ack=1;tick();ack=0;
            if(state!=0) violation("QUALIFIED_BOOT_ACK_DID_NOT_RESUME");
          end else if(state!=4) violation("BOOT_PROGRESS_STALLED");
        end
      end
    end
    $display("[SUPERVISOR-RESULT] case=%0d injections=%0d violations=%0d reset_samples=%0d",test_id,injected,violations,reset_edges);
    if(violations==0) $display("TEST_PASS [SUPERVISOR]");
    else $display("TEST_FAIL [SUPERVISOR] hardware contract violated");
    $fclose(csv_fd);$finish;
  end
  initial begin #20000;$fatal(1,"unit test timeout");end
endmodule
