// HMR/TMR F-2: full e203_soc_top scenario driver and independent monitors.
// Injection targets are core inspect_pc outputs; no supervisor/reset forcing.
`define SAFE_MAIN u_e203_soc_top.u_e203_subsys_top.u_e203_subsys_main
`define SAFE_MON `SAFE_MAIN.u_safety_supervisor
`define SAFE_CPU `SAFE_MAIN.u_e203_cpu_top.u_e203_cpu
`define SAFE_RF0 `SAFE_CPU.gen_cores[0].u_e203_core.u_e203_exu.u_e203_exu_regfile

integer safety_case, safety_csv, safety_cycles, safety_resets, safety_reset_len;
integer safety_reset_seen_len, safety_recoveries, safety_checks;
integer safety_first_cycle, safety_fatal_cycle, safety_reset_cycle, safety_boot_cycle;
reg safety_prev_reset, safety_prev_done;
reg safety_inject0, safety_inject1, safety_inject2;
wire pw_safety_active = `SAFE_MAIN.safety_safe_active;
wire pw_safety_isolate = `SAFE_MAIN.safety_isolate;
wire pw_safety_reset = `SAFE_MAIN.safety_reset_req;
wire [2:0] pw_safety_state = `SAFE_MAIN.safety_state;
wire [2:0] pw_safety_pair = `SAFE_MAIN.safety_pair_diff;
wire [2:0] pw_safety_suspect = `SAFE_MAIN.safety_suspect;
wire [2:0] pw_safety_cause = `SAFE_MAIN.safety_cause;
wire pw_safety_critical = (`SAFE_RF0.rf_r[26] == 1);
wire pw_safety_domain_reset_n = `SAFE_MAIN.main_rst_n;
wire [31:0] pw_safety_gpio = u_e203_soc_top.io_pads_gpioB_o_oval;
wire pw_safety_irq = `SAFE_MAIN.hmr_irq;
wire pw_safety_claim = `SAFE_MAIN.hmr_claim;
wire pw_safety_ack = `SAFE_MAIN.safety_boot_ack;
wire pw_safety_recover = `SAFE_CPU.hmr_drain;
wire pw_safety_cmd = `SAFE_CPU.ppi_icb_cmd_valid | `SAFE_CPU.plic_icb_cmd_valid |
    `SAFE_CPU.clint_icb_cmd_valid | `SAFE_CPU.fio_icb_cmd_valid |
    `SAFE_CPU.mem_icb_cmd_valid | `SAFE_CPU.ifu2itcm_icb_cmd_valid |
    `SAFE_CPU.lsu2itcm_icb_cmd_valid | `SAFE_CPU.lsu2dtcm_icb_cmd_valid;

task safety_require(input bit condition, input string message);
  if (!condition) begin
    $display("TEST_FAIL [SAFETY] case=%0d cycle=%0d %s", safety_case, safety_cycles, message);
    $fatal(1, "%s", message);
  end else safety_checks = safety_checks + 1;
endtask

// Apply/release forces on output nets only, preserving the underlying driver.
reg [31:0] safety_fault0 = 32'hfffffff0;
always @(negedge `SAFE_MAIN.hfclk) begin
  if (safety_inject0) force `SAFE_CPU.gen_cores[0].u_e203_core.inspect_pc = safety_fault0;
  else release `SAFE_CPU.gen_cores[0].u_e203_core.inspect_pc;
  if (safety_inject1) begin
    if (safety_case == 8) force `SAFE_CPU.gen_cores[1].u_e203_core.inspect_pc = 32'hfffffff0;
    else force `SAFE_CPU.gen_cores[1].u_e203_core.inspect_pc = 32'hffffff00;
  end else release `SAFE_CPU.gen_cores[1].u_e203_core.inspect_pc;
  if (safety_inject2) force `SAFE_CPU.gen_cores[2].u_e203_core.inspect_pc = 32'hfffff000;
  else release `SAFE_CPU.gen_cores[2].u_e203_core.inspect_pc;
end

always @(posedge `SAFE_MAIN.hfclk) begin
  #0.1;
  if (safety_csv != 0) begin
    safety_cycles = safety_cycles + 1;
    if (pw_safety_reset && !safety_prev_reset) begin
      safety_resets = safety_resets + 1;
      safety_reset_cycle = safety_cycles;
    end
    if (pw_safety_reset) safety_reset_len = safety_reset_len + 1;
    else if (safety_prev_reset) begin
      safety_reset_seen_len = safety_reset_len;
      safety_reset_len = 0;
      safety_boot_cycle = safety_cycles;
    end
    if (`SAFE_MAIN.safety_recover_done && !safety_prev_done)
      safety_recoveries = safety_recoveries + 1;
    safety_prev_done = `SAFE_MAIN.safety_recover_done;
    safety_prev_reset = pw_safety_reset;
    if (pw_safety_active && safety_fatal_cycle < 0) safety_fatal_cycle = safety_cycles;
    if (rst_n && !`SAFE_MAIN.raw_main_rst) begin
      safety_require(!$isunknown({pw_safety_state, pw_safety_active, pw_safety_reset}), "unknown safety outputs");
      if (pw_safety_active) begin
        safety_require(pw_safety_gpio === 0, "GPIO B not clamped low");
        safety_require(u_e203_soc_top.io_pads_gpioB_o_oe === 32'hffffffff, "GPIO B enable not held");
        safety_require(u_e203_soc_top.io_pads_gpioA_o_oval === 0, "GPIO A not clamped");
      end
      if (pw_safety_reset && safety_reset_len > 2) begin
        safety_require(`SAFE_MAIN.core_rst_n === 0 && `SAFE_MAIN.bus_rst_n === 0 &&
                       `SAFE_MAIN.per_rst_n === 0, "operational reset domains not asserted");
        safety_require(`SAFE_MAIN.u_e203_subsys_plic.rst_n === 0, "PLIC not reset");
        safety_require(`SAFE_MAIN.u_e203_subsys_perips.rst_n === 0, "peripherals not reset");
      end
      if (pw_safety_isolate) begin
        safety_require(pw_safety_cmd === 0, "CPU command escaped isolation");
        safety_require(u_e203_soc_top.io_pads_qspi0_cs_0_o_oval === 1, "QSPI CS active during isolation");
        safety_require(u_e203_soc_top.io_pads_qspi0_sck_o_oval === 0, "QSPI clock active during isolation");
        safety_require({u_e203_soc_top.io_pads_qspi0_dq_0_o_oe,
                        u_e203_soc_top.io_pads_qspi0_dq_1_o_oe,
                        u_e203_soc_top.io_pads_qspi0_dq_2_o_oe,
                        u_e203_soc_top.io_pads_qspi0_dq_3_o_oe} === 4'b0, "QSPI DQ not isolated");
      end
    end
    $fdisplay(safety_csv, "%0d,%0.2f,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d",
      safety_cycles, $realtime, pw_safety_state, pw_safety_pair, pw_safety_suspect,
      pw_safety_critical, pw_safety_irq, pw_safety_claim, pw_safety_recover,
      pw_safety_active, pw_safety_isolate, pw_safety_reset, pw_safety_domain_reset_n,
      pw_safety_gpio[0], pw_safety_cmd, pw_safety_ack, pw_safety_cause,
      safety_inject0, safety_inject1, safety_inject2);
  end
end

initial begin : safety_scenarios
  string path;
  safety_case=0; safety_csv=0; safety_cycles=0; safety_resets=0;
  safety_reset_len=0; safety_reset_seen_len=0; safety_recoveries=0; safety_checks=0;
  safety_first_cycle=-1; safety_fatal_cycle=-1; safety_reset_cycle=-1; safety_boot_cycle=-1;
  safety_prev_reset=0; safety_prev_done=0;
  safety_inject0=0; safety_inject1=0; safety_inject2=0;
  if (!$value$plusargs("SAFETY_CASE=%d", safety_case)) $fatal(1, "SAFETY_CASE required");
  if (!$value$plusargs("SAFETY_CSV=%s", path)) path="safety.csv";
  safety_csv=$fopen(path,"w");
  if (safety_csv==0) $fatal(1,"cannot open CSV");
  $fdisplay(safety_csv,"cycle,time_ns,state,pair,suspect,critical,irq,claim,recover,safe,isolate,reset,domain_reset_n,gpio,cmd,ack,cause,fi0,fi1,fi2");
  wait (`SAFE_RF0.rf_r[25] == 32'h1234);
  repeat(8) @(negedge `SAFE_MAIN.hfclk);
  safety_require(pw_safety_state == 0 && pw_safety_gpio[0] == 1, "cold boot did not reach active GPIO");
  if (safety_case != 0) begin
    // Drive the real PLIC source, then wait for real firmware to claim ID 16.
    force `SAFE_MAIN.gpioB_irq = 1'b1;
    wait (pw_safety_critical);
    @(negedge `SAFE_MAIN.hfclk);
    release `SAFE_MAIN.gpioB_irq;
    safety_first_cycle=safety_cycles;
    if (safety_case == 2 || safety_case == 7) safety_inject1=1;
    else if (safety_case == 3) safety_inject2=1;
    else safety_inject0=1;
    wait (pw_safety_suspect != 0);
    repeat(8) @(negedge `SAFE_MAIN.hfclk);
    safety_require(pw_safety_critical && !pw_safety_active && pw_safety_irq, "first fault did not defer under critical handler");
    safety_require(!pw_safety_claim && !pw_safety_recover, "recovery interrupted critical task");
    if (safety_case <= 4) begin
      if (safety_case == 4) begin
        // Further corruption in the already suspect replica must not escalate.
        safety_fault0=32'hffffffc0;
        repeat(16) @(negedge `SAFE_MAIN.hfclk);
        safety_require(!pw_safety_active, "same-core fault falsely escalated");
      end
      @(negedge `SAFE_MAIN.hfclk);
      safety_inject0=0; safety_inject1=0; safety_inject2=0;
      wait(safety_recoveries==1);
      repeat(40) @(negedge `SAFE_MAIN.hfclk);
      safety_require(safety_resets==0 && !pw_safety_active, "single fault triggered system reset");
      safety_require(pw_safety_suspect==0, "recovery did not clear suspect epoch");
    end else begin
      if (safety_case == 12) begin
        wait (`SAFE_MAIN.aon_icb_cmd_valid && `SAFE_MAIN.aon_icb_cmd_ready);
        @(negedge `SAFE_MAIN.hfclk);
      end
      if (safety_case == 6) safety_inject2=1;
      else if (safety_case == 7) safety_inject2=1;
      else safety_inject1=1;
      wait(pw_safety_active);
      safety_require(pw_safety_critical, "fatal was not inside critical handler");
      wait(pw_safety_reset);
      @(negedge `SAFE_MAIN.hfclk);
      safety_inject0=0; safety_inject1=0; safety_inject2=0;
      wait(pw_safety_state==3);
      @(negedge `SAFE_MAIN.hfclk);
      safety_require(safety_reset_seen_len==16, "reset pulse not 16 cycles");
      safety_require(`SAFE_MAIN.safety_fatal_count==1, "fatal cause/count lost across reset");
      if (safety_case != 11) wait (`SAFE_RF0.rf_r[25] == 32'h1234);
      if (safety_case==9 || safety_case==10) begin
        // Firmware omits or writes the wrong acknowledgement key.
        wait(pw_safety_state==4);
        safety_require(pw_safety_reset && pw_safety_active && pw_safety_cause==4, "boot timeout did not lock safe");
      end else if (safety_case==11) begin
        // Handled in a parallel boot-phase driver below.
        wait(pw_safety_state==4);
        safety_require(pw_safety_cause==3 && pw_safety_reset, "boot disagreement did not lock safe");
      end else begin
        wait(pw_safety_state==0);
        repeat(20) @(negedge `SAFE_MAIN.hfclk);
        safety_require(pw_safety_gpio[0]==1 && `SAFE_RF0.rf_r[24]==2, "boot/ack did not resume real firmware");
        safety_require(safety_resets==1, "unexpected repeated reset");
      end
    end
  end else begin
    repeat(300) @(negedge `SAFE_MAIN.hfclk);
    safety_require(safety_resets==0 && pw_safety_suspect==0, "clean run escalated");
  end
  // Let the post-edge monitor capture the final LOCKED/RUN state.
  repeat(3) @(negedge `SAFE_MAIN.hfclk);
  $display("[SAFETY-RESULT] case=%0d checks=%0d resets=%0d recoveries=%0d first=%0d fatal=%0d reset=%0d boot=%0d reset_len=%0d",
    safety_case,safety_checks,safety_resets,safety_recoveries,safety_first_cycle,safety_fatal_cycle,safety_reset_cycle,safety_boot_cycle,safety_reset_seen_len);
  $display("TEST_PASS [SAFETY]");
  $fclose(safety_csv); safety_csv=0;
  $finish;
end
initial begin
  wait(safety_case==11);
  wait(pw_safety_state==3 && pw_safety_domain_reset_n);
  repeat(20) @(negedge `SAFE_MAIN.hfclk);
  safety_inject2=1;
end
initial begin
  #2000000;
  $display("TEST_FAIL [SAFETY] global timeout");
  $fatal(1,"safety test timeout");
end
`undef SAFE_MAIN
`undef SAFE_MON
`undef SAFE_CPU
`undef SAFE_RF0
