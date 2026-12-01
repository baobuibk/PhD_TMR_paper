// HMR/TMR G5: independent wall-cycle measurement on the ungated CPU clock.
bit bench_enabled=0, bench_active=0, bench_seen=0;
// HMR/TMR: optional independent oracle for every periodic job and TCM copy.
bit bench_frame_check=0;
reg [31:0] bench_frame_crc;
function automatic [31:0] bench_frame_word(input integer copy, input integer wordno);
  reg [63:0] pair;
  case (copy)
    0: pair=`ITCM_N(0).mem_r['hf000/8+wordno/2];
`ifndef TRIPLE_CASE
    1: pair=`ITCM_N(1).mem_r['hf000/8+wordno/2];
    2: pair=`ITCM_N(2).mem_r['hf000/8+wordno/2];
`endif
    default: pair=64'bx;
  endcase
  return wordno%2 ? pair[63:32] : pair[31:0];
endfunction
reg [31:0] bench_start_pc, bench_stop_pc, bench_frame_start_pc, bench_frame_stop_pc;
integer bench_mode=0, bench_scrub=0, bench_period=10000, bench_deadline=8350, bench_expect=0;
longint bench_ticks=0, bench_start_tick, bench_retired=0, bench_frame_tick, bench_release_tick, bench_start_jitter;
integer bench_frames=0;
realtime bench_start_time, bench_last_edge=0, bench_clock_ns=0;
initial begin
  bench_frame_check=$value$plusargs("BENCH_FRAME_CRC=%h",bench_frame_crc);
  bench_enabled=$test$plusargs("BENCH");
  if(bench_enabled) begin
    if(!$value$plusargs("BENCH_START=%h",bench_start_pc) || !$value$plusargs("BENCH_END=%h",bench_stop_pc)) $fatal(1,"missing benchmark markers");
    if($value$plusargs("FRAME_START=%h",bench_frame_start_pc));
    if($value$plusargs("FRAME_END=%h",bench_frame_stop_pc));
    if($value$plusargs("BENCH_MODE=%d",bench_mode));
    if($value$plusargs("BENCH_SCRUB=%d",bench_scrub));
    if($value$plusargs("BENCH_PERIOD=%d",bench_period));
    if($value$plusargs("BENCH_DEADLINE=%d",bench_deadline));
    if($value$plusargs("BENCH_EXPECT=%d",bench_expect));
    #1;
    tcm_write_itcm('he000/8,{32'(bench_scrub),32'(bench_mode)});
    tcm_write_itcm('he008/8,{32'(bench_expect),32'(bench_period)});
  end
end
function automatic [19:0] bench_timer_ecc(input [31:0] data);
  for(integer lane=0;lane<4;lane++)
    bench_timer_ecc[5*lane+:5]=`DTCM_N(0).ecc_encode(data[8*lane+:8]);
endfunction
// This mailbox models a platform timer; it is not a restored architectural CSR.
always @(negedge `U_CPU.clk) if(bench_enabled) begin
  // HMR/TMR: this trusted platform-timer update models a normal RAM write,
  // not a physical fault. Keep DTCM data and byte SECDED check bits consistent.
  `DTCM_N(0).mem_r[8] = 32'(bench_ticks);
  `DTCM_N(0).gen_ecc.check_r[8] = bench_timer_ecc(32'(bench_ticks));
`ifndef TRIPLE_CASE
  `DTCM_N(1).mem_r[8] = 32'(bench_ticks);
  `DTCM_N(2).mem_r[8] = 32'(bench_ticks);
  `DTCM_N(1).gen_ecc.check_r[8] = bench_timer_ecc(32'(bench_ticks));
  `DTCM_N(2).gen_ecc.check_r[8] = bench_timer_ecc(32'(bench_ticks));
`endif
end
always @(posedge `U_CPU.clk) if(bench_enabled && rst_n) begin
  bench_ticks=bench_ticks+1;
  if(bench_last_edge!=0) bench_clock_ns=$realtime-bench_last_edge;
  bench_last_edge=$realtime;
  if(bench_active && `EXU.u_e203_exu_commit.cmt_instret_ena) bench_retired=bench_retired+1;
  if(`EXU.u_e203_exu_commit.alu_cmt_i_valid && `EXU.u_e203_exu_commit.alu_cmt_i_ready) begin
    if(pc==bench_start_pc && !bench_seen) begin
      bench_seen=1;bench_active=1;bench_start_tick=bench_ticks;bench_start_time=$realtime;bench_retired=0;
      $display("[BENCH-START] tick=%0d period_ns=%0.3f",bench_ticks,bench_clock_ns);
    end
    if(pc==bench_frame_start_pc) begin
      bench_frame_tick=bench_ticks;
      bench_release_tick=`ITCM_N(0).mem_r['he010/8][31:0]+bench_frames*bench_period;
      bench_start_jitter=bench_ticks-bench_release_tick;
    end
    if(pc==bench_frame_stop_pc) begin
      if(bench_frame_check) begin
`ifdef TRIPLE_CASE
        for(integer c=0;c<1;c=c+1) begin
`else
        for(integer c=0;c<3;c=c+1) begin
`endif
          for(integer w=0;w<4;w=w+1)
            $display("[BENCH-FRAME-SIG] index=%0d copy=%0d word=%0d expected=%08h actual=%08h match=%0d",bench_frames,c,w,bench_frame_crc,bench_frame_word(c,w),(bench_frame_word(c,w)===bench_frame_crc));
        end
      end
      $display("[BENCH-FRAME] index=%0d cycles=%0d response=%0d jitter=%0d deadline=%0d miss=%0d",bench_frames,bench_ticks-bench_frame_tick,bench_ticks-bench_release_tick,bench_start_jitter,bench_deadline,(bench_ticks-bench_release_tick)>bench_deadline);
      bench_frames=bench_frames+1;
    end
    if(pc==bench_stop_pc && bench_active) begin
      $display("[BENCH-RESULT] cycles=%0d retire_events=%0d elapsed_ns=%0.3f period_ns=%0.3f frames=%0d",bench_ticks-bench_start_tick,bench_retired,$realtime-bench_start_time,bench_clock_ns,bench_frames);
      bench_active=0;
    end
  end
end
