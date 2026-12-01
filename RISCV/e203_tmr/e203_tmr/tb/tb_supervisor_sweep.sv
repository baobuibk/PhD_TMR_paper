`timescale 1ns/1ps
// F-2H: exhaustive single stored-bit sweep, each triplet replica independently.
// Fault-free reference checks noninterference, including between clock edges.
module tb_supervisor_sweep;
  reg clk=0, rst_n=0, ready=1, valid=1, done=0, ack=0;
  reg [2:0] pair=0;
  wire safe, isolate, reset_req, ref_safe, ref_isolate, ref_reset;
  wire [2:0] state,suspect,cause,ref_state,ref_suspect,ref_cause;
  wire [31:0] count,ref_count;
  integer trials=0, fd=0;
  string filename;
  safety_supervisor #(.BOOT_TIMEOUT(40)) dut(
    .clk(clk),.rst_n(rst_n),.domain_ready(ready),.pair_diff(pair),
    .compare_valid(valid),.recover_done(done),.boot_ack(ack),
    .safe_active(safe),.isolate(isolate),.reset_req(reset_req),
    .state_q(state),.suspect_q(suspect),.cause_q(cause),.fatal_count_q(count));
  safety_supervisor #(.BOOT_TIMEOUT(40)) golden(
    .clk(clk),.rst_n(rst_n),.domain_ready(ready),.pair_diff(pair),
    .compare_valid(valid),.recover_done(done),.boot_ack(ack),
    .safe_active(ref_safe),.isolate(ref_isolate),.reset_req(ref_reset),
    .state_q(ref_state),.suspect_q(ref_suspect),.cause_q(ref_cause),.fatal_count_q(ref_count));
  always #5 clk=~clk;
  task equivalent;
    if ({safe,isolate,reset_req,state,suspect,cause,count,dut.timer_q,dut.settle_q,dut.healthy_q,dut.safe_q}
        !== {ref_safe,ref_isolate,ref_reset,ref_state,ref_suspect,ref_cause,ref_count,golden.timer_q,golden.settle_q,golden.healthy_q,golden.safe_q})
      $fatal(1,"TEST_FAIL [SWEEP] trial=%0d voted behavior differs from fault-free reference",trials);
  endtask
  task repaired;
    if (dut.u_state.q0 !== dut.u_state.q1 || dut.u_state.q1 !== dut.u_state.q2)
      $fatal(1,"TEST_FAIL [SWEEP] state replicas not repaired");
    if (dut.u_suspect.q0 !== dut.u_suspect.q1 || dut.u_suspect.q1 !== dut.u_suspect.q2)
      $fatal(1,"TEST_FAIL [SWEEP] suspect replicas not repaired");
    if (dut.u_cause.q0 !== dut.u_cause.q1 || dut.u_cause.q1 !== dut.u_cause.q2)
      $fatal(1,"TEST_FAIL [SWEEP] cause replicas not repaired");
    if (dut.u_fatal_count.q0 !== dut.u_fatal_count.q1 || dut.u_fatal_count.q1 !== dut.u_fatal_count.q2)
      $fatal(1,"TEST_FAIL [SWEEP] fatal_count replicas not repaired");
    if (dut.u_timer.q0 !== dut.u_timer.q1 || dut.u_timer.q1 !== dut.u_timer.q2)
      $fatal(1,"TEST_FAIL [SWEEP] timer replicas not repaired");
    if (dut.u_settle.q0 !== dut.u_settle.q1 || dut.u_settle.q1 !== dut.u_settle.q2)
      $fatal(1,"TEST_FAIL [SWEEP] settle replicas not repaired");
    if (dut.u_healthy.q0 !== dut.u_healthy.q1 || dut.u_healthy.q1 !== dut.u_healthy.q2)
      $fatal(1,"TEST_FAIL [SWEEP] healthy replicas not repaired");
    if (dut.u_safe.q0 !== dut.u_safe.q1 || dut.u_safe.q1 !== dut.u_safe.q2)
      $fatal(1,"TEST_FAIL [SWEEP] safe replicas not repaired");
  endtask
  task tick;
    @(posedge clk);#1;equivalent();repaired();
  endtask
  task trial(input integer field_id,input integer replica,input integer bit_id,input integer phase_id);
    reg [31:0] previous,after_value;
    integer i;
    @(negedge clk);rst_n=0;pair=0;ack=0;done=0;
    #1;rst_n=1;
    repeat(10) tick();
    @(negedge clk);pair=3'b011;tick();
    if(suspect!=1) $fatal(1,"baseline suspect missing");
    if(phase_id!=0) begin
      @(negedge clk);pair=3'b110;tick();
      if(state!=1) $fatal(1,"baseline fatal missing");
      if(phase_id>=2) begin
        while(state!=2) tick();
        pair=0;
        if(phase_id==2) repeat(2) tick();
      end
      if(phase_id>=3) while(state!=3) tick();
      if(phase_id==4) while(state!=4) tick();
    end
    @(negedge clk);
    case(field_id*3+replica)
      0: begin previous=dut.u_state.q0;dut.u_state.q0=dut.u_state.q0 ^ (3'b1 << bit_id);after_value=dut.u_state.q0;end
      1: begin previous=dut.u_state.q1;dut.u_state.q1=dut.u_state.q1 ^ (3'b1 << bit_id);after_value=dut.u_state.q1;end
      2: begin previous=dut.u_state.q2;dut.u_state.q2=dut.u_state.q2 ^ (3'b1 << bit_id);after_value=dut.u_state.q2;end
      3: begin previous=dut.u_suspect.q0;dut.u_suspect.q0=dut.u_suspect.q0 ^ (3'b1 << bit_id);after_value=dut.u_suspect.q0;end
      4: begin previous=dut.u_suspect.q1;dut.u_suspect.q1=dut.u_suspect.q1 ^ (3'b1 << bit_id);after_value=dut.u_suspect.q1;end
      5: begin previous=dut.u_suspect.q2;dut.u_suspect.q2=dut.u_suspect.q2 ^ (3'b1 << bit_id);after_value=dut.u_suspect.q2;end
      6: begin previous=dut.u_cause.q0;dut.u_cause.q0=dut.u_cause.q0 ^ (3'b1 << bit_id);after_value=dut.u_cause.q0;end
      7: begin previous=dut.u_cause.q1;dut.u_cause.q1=dut.u_cause.q1 ^ (3'b1 << bit_id);after_value=dut.u_cause.q1;end
      8: begin previous=dut.u_cause.q2;dut.u_cause.q2=dut.u_cause.q2 ^ (3'b1 << bit_id);after_value=dut.u_cause.q2;end
      9: begin previous=dut.u_fatal_count.q0;dut.u_fatal_count.q0=dut.u_fatal_count.q0 ^ (32'b1 << bit_id);after_value=dut.u_fatal_count.q0;end
      10: begin previous=dut.u_fatal_count.q1;dut.u_fatal_count.q1=dut.u_fatal_count.q1 ^ (32'b1 << bit_id);after_value=dut.u_fatal_count.q1;end
      11: begin previous=dut.u_fatal_count.q2;dut.u_fatal_count.q2=dut.u_fatal_count.q2 ^ (32'b1 << bit_id);after_value=dut.u_fatal_count.q2;end
      12: begin previous=dut.u_timer.q0;dut.u_timer.q0=dut.u_timer.q0 ^ (32'b1 << bit_id);after_value=dut.u_timer.q0;end
      13: begin previous=dut.u_timer.q1;dut.u_timer.q1=dut.u_timer.q1 ^ (32'b1 << bit_id);after_value=dut.u_timer.q1;end
      14: begin previous=dut.u_timer.q2;dut.u_timer.q2=dut.u_timer.q2 ^ (32'b1 << bit_id);after_value=dut.u_timer.q2;end
      15: begin previous=dut.u_settle.q0;dut.u_settle.q0=dut.u_settle.q0 ^ (32'b1 << bit_id);after_value=dut.u_settle.q0;end
      16: begin previous=dut.u_settle.q1;dut.u_settle.q1=dut.u_settle.q1 ^ (32'b1 << bit_id);after_value=dut.u_settle.q1;end
      17: begin previous=dut.u_settle.q2;dut.u_settle.q2=dut.u_settle.q2 ^ (32'b1 << bit_id);after_value=dut.u_settle.q2;end
      18: begin previous=dut.u_healthy.q0;dut.u_healthy.q0=dut.u_healthy.q0 ^ (32'b1 << bit_id);after_value=dut.u_healthy.q0;end
      19: begin previous=dut.u_healthy.q1;dut.u_healthy.q1=dut.u_healthy.q1 ^ (32'b1 << bit_id);after_value=dut.u_healthy.q1;end
      20: begin previous=dut.u_healthy.q2;dut.u_healthy.q2=dut.u_healthy.q2 ^ (32'b1 << bit_id);after_value=dut.u_healthy.q2;end
      21: begin previous=dut.u_safe.q0;dut.u_safe.q0=dut.u_safe.q0 ^ (1'b1 << bit_id);after_value=dut.u_safe.q0;end
      22: begin previous=dut.u_safe.q1;dut.u_safe.q1=dut.u_safe.q1 ^ (1'b1 << bit_id);after_value=dut.u_safe.q1;end
      23: begin previous=dut.u_safe.q2;dut.u_safe.q2=dut.u_safe.q2 ^ (1'b1 << bit_id);after_value=dut.u_safe.q2;end
      default: $fatal(1,"invalid target");
    endcase
    if($isunknown(previous) || $countones(previous ^ after_value)!=1)
      $fatal(1,"invalid mutation");
    #1;equivalent(); // Check pad control before a repair clock is available.
    $fdisplay(fd,"%0d,%0d,%0d,%0d,%0d,%08h,%08h",trials,field_id,replica,bit_id,phase_id,previous,after_value);
    // ACK before eight real healthy samples must not release outputs.
    if(phase_id==3) ack=1;
    tick();ack=0;
    if(phase_id==3 && !safe) $fatal(1,"early ACK released safe");
    if(phase_id==0) begin @(negedge clk);pair=3'b110;tick();pair=0;end
    for(i=0;i<75;i=i+1) begin
      @(negedge clk);
      if(state==2) pair=0;
      ack=(state==3 && golden.healthy_q>=8);
      tick();
    end
    if(phase_id==4) begin
      if(state!=4 || !safe) $fatal(1,"LOCKED escaped");
    end else if(state!=0 || safe) $fatal(1,"qualified boot did not resume");
    trials=trials+1;
  endtask
  initial begin: sweep
    integer field_id,replica,bit_id,phase_id,width;
    if(!$value$plusargs("CSV=%s",filename)) filename="supervisor-sweep.csv";
    fd=$fopen(filename,"w");
    $fdisplay(fd,"trial,field,replica,bit,phase,pre,post");
    for(field_id=0;field_id<8;field_id=field_id+1) begin
      case(field_id)
        0: begin width=3;phase_id=1;end
        1: begin width=3;phase_id=0;end
        2: begin width=3;phase_id=1;end
        3: begin width=32;phase_id=1;end
        4: begin width=32;phase_id=2;end
        5: begin width=32;phase_id=0;end
        6: begin width=32;phase_id=3;end
        7: begin width=1;phase_id=1;end
      endcase
      for(replica=0;replica<3;replica=replica+1)
        for(bit_id=0;bit_id<width;bit_id=bit_id+1) trial(field_id,replica,bit_id,phase_id);
    end
    // FSM in every other valid state; safe latch also tested while inactive.
    for(phase_id=0;phase_id<5;phase_id=phase_id+1)
      if(phase_id!=1)
        for(replica=0;replica<3;replica=replica+1)
          for(bit_id=0;bit_id<3;bit_id=bit_id+1) trial(0,replica,bit_id,phase_id);
    for(replica=0;replica<3;replica=replica+1) trial(7,replica,0,0);
    if(trials!=453) $fatal(1,"sweep population changed");
    // Independent ACK guards: historical healthy count is insufficient when
    // either comparison validity or operational readiness is absent now.
    @(negedge clk);rst_n=0;pair=0;ack=0;#1;rst_n=1;
    repeat(10) tick();pair=3'b011;tick();pair=3'b110;tick();
    while(state!=2) tick();pair=0;
    while(!(state==3 && dut.healthy_q>=8)) tick();
    @(negedge clk);valid=0;ack=1;tick();
    if(!safe || state!=3) $fatal(1,"invalid comparison ACK released safe");
    @(negedge clk);valid=1;ack=0;
    while(dut.healthy_q<8) tick();
    @(negedge clk);ready=0;ack=1;tick();
    if(!safe || state!=3) $fatal(1,"not-ready ACK released safe");
    @(negedge clk);ready=1;ack=0;
    while(dut.healthy_q<8) tick();
    @(negedge clk);ack=1;tick();
    if(safe || state!=0) $fatal(1,"qualified ACK did not release safe");
    $display("[SUPERVISOR-ACK-GUARDS] checks=2 failures=0");
    $display("[SUPERVISOR-SWEEP] trials=%0d failures=0 repair_edges=1",trials);
    $display("TEST_PASS [SWEEP]");$fclose(fd);$finish;
  end
  initial begin #1000000;$fatal(1,"TEST_FAIL [SWEEP] timeout");end
endmodule
