// Unit test of the triplicated PLIC (sirv_plic_top PLIC_TMR=1).
//   gold : single-copy PLIC, never faulted (reference)
//   dut  : triplicated PLIC, one stored bit flipped in one copy per trial
//   vic  : single-copy PLIC, the same bit flipped (shows what the flip does unprotected)
// All three receive identical random bus and interrupt stimulus.
`timescale 1ns/10ps
module tb_plic_tmr;
  localparam STATE_BITS = 16 + 16 + 16*3 + 32 + 3;  // gateway, pending, priority, enable, threshold
  localparam FLOP_BITS  = 1 + 6 + 3 + 1;            // output irq/id/prio flops, one input flop

  reg clk = 0, rst_n = 0;
  always #5 clk = ~clk;

  reg        cmd_valid = 0, cmd_read = 0, rsp_ready = 1, retract = 0;
  reg [31:0] cmd_addr = 0, cmd_wdata = 0;
  reg [15:0] irq = 0;

  wire        rdy [0:2], rv [0:2], ext [0:2], claim [0:2];
  wire [31:0] rd  [0:2];

`define PLIC_PORTS(n) \
    .clk(clk), .rst_n(rst_n), \
    .i_icb_cmd_valid(cmd_valid), .i_icb_cmd_ready(rdy[n]), .i_icb_cmd_addr(cmd_addr), \
    .i_icb_cmd_read(cmd_read), .i_icb_cmd_wdata(cmd_wdata), \
    .i_icb_rsp_valid(rv[n]), .i_icb_rsp_ready(rsp_ready), .i_icb_rsp_rdata(rd[n]), \
    .io_devices_0_0(irq[0]), .io_devices_0_1(irq[1]), .io_devices_0_2(irq[2]), .io_devices_0_3(irq[3]), \
    .io_devices_0_4(irq[4]), .io_devices_0_5(irq[5]), .io_devices_0_6(irq[6]), .io_devices_0_7(irq[7]), \
    .io_devices_0_8(irq[8]), .io_devices_0_9(irq[9]), .io_devices_0_10(irq[10]), .io_devices_0_11(irq[11]), \
    .io_devices_0_12(irq[12]), .io_devices_0_13(irq[13]), .io_devices_0_14(irq[14]), .io_devices_0_15(irq[15]), \
    .io_harts_0_0(ext[n]), .io_claim_15(claim[n]), .io_retract_15(retract)

  sirv_plic_top #(.PLIC_TMR(0)) gold (`PLIC_PORTS(0));
  sirv_plic_top #(.PLIC_TMR(1)) dut  (`PLIC_PORTS(1));
  sirv_plic_top #(.PLIC_TMR(0)) vic  (`PLIC_PORTS(2));

  // ---- injection ------------------------------------------------------------
  integer f_copy, f_bit;
  event   flip_dut, flip_vic;

`define FLIPPERS(INST, C, EV, SEL) \
  for (i = 1; i <= 16; i = i + 1) begin : INST``_s \
    always @(EV) if (SEL) begin \
      if (f_bit == i-1) INST.g_copy[C].u_sirv_plic_man.source_gen[i].u_LevelGateway_1_1.inFlight ^= 1'b1; \
      if (f_bit == 16+i-1) INST.g_copy[C].u_sirv_plic_man.source_gen[i].irq_pend_dfflr.qout_r ^= 1'b1; \
      if (f_bit >= 32+3*(i-1) && f_bit < 32+3*i) \
        INST.g_copy[C].u_sirv_plic_man.source_gen[i].irq_prio_dfflr.qout_r ^= (3'b1 << (f_bit-32-3*(i-1))); \
    end \
  end \
  always @(EV) if (SEL) begin \
    if (f_bit >= 80 && f_bit < 112) \
      INST.g_copy[C].u_sirv_plic_man.enab_r_i[0].irq_enab_dfflr.qout_r ^= (32'b1 << (f_bit-80)); \
    if (f_bit >= 112 && f_bit < 115) \
      INST.g_copy[C].u_sirv_plic_man.irq_thod_dfflr.qout_r ^= (3'b1 << (f_bit-112)); \
    if (f_bit == 115) INST.g_copy[C].u_sirv_plic_man.flop_o_irq.plic_irq_o_dffr.qout_r ^= 1'b1; \
    if (f_bit >= 116 && f_bit < 122) \
      INST.g_copy[C].u_sirv_plic_man.flop_o_irq.plic_irq_id_dffr.qout_r ^= (6'b1 << (f_bit-116)); \
    if (f_bit >= 122 && f_bit < 125) \
      INST.g_copy[C].u_sirv_plic_man.flop_o_irq.plic_irq_prio_dffr.qout_r ^= (3'b1 << (f_bit-122)); \
    if (f_bit == 125) INST.g_copy[C].u_sirv_plic_man.flop_i_irq.plic_irq_i_dffr.qout_r ^= (17'b1 << 15); \
  end

  genvar i;
  generate
    if (1) begin : inj0  `FLIPPERS(dut, 0, flip_dut, f_copy == 0) end
    if (1) begin : inj1  `FLIPPERS(dut, 1, flip_dut, f_copy == 1) end
    if (1) begin : inj2  `FLIPPERS(dut, 2, flip_dut, f_copy == 2) end
    if (1) begin : injv  `FLIPPERS(vic, 0, flip_vic, 1'b1) end
  endgenerate

  // ---- stimulus -------------------------------------------------------------
  task drive_random;
    integer k, src;
    begin
      k = $urandom_range(0, 15);
      src = $urandom_range(1, 16);
      cmd_valid = 1; cmd_read = 0; cmd_wdata = $urandom;
      case (k)
        0: begin cmd_addr = src*4;          cmd_wdata = $urandom_range(0, 7); end
        1: begin cmd_addr = 24'h2000;       cmd_wdata = $urandom | $urandom; end
        2: begin cmd_addr = 24'h20_0000;    cmd_wdata = $urandom_range(0, 3); end
        3, 4, 5: begin cmd_addr = 24'h20_0004; cmd_read = 1; end          // claim
        6, 7, 8: begin cmd_addr = 24'h20_0004; cmd_wdata = src; end       // complete
        9:  begin cmd_addr = 24'h1000;      cmd_read = 1; end
        10: begin cmd_addr = src*4;         cmd_read = 1; end
        default: cmd_valid = 0;
      endcase
      cmd_addr = cmd_addr | 32'h0C00_0000;
      rsp_ready = ($urandom_range(0, 9) != 0);
      retract = ($urandom_range(0, 40) == 0);
      for (src = 0; src < 16; src = src + 1) if ($urandom_range(0, 30) == 0) irq[src] = ~irq[src];
    end
  endtask

  integer dut_bad, vic_bad;
  function automatic bit differs(input integer n);
    differs = (ext[n] !== ext[0]) || (claim[n] !== claim[0]) || (rdy[n] !== rdy[0]) ||
              (rv[n] !== rv[0]) || (rv[0] === 1'b1 && rd[n] !== rd[0]);
  endfunction

  // drive after the falling edge, compare just before the next rising edge
  task run_cycles(input integer n);
    repeat (n) begin
      @(negedge clk); drive_random(); #4;
      if (differs(1)) dut_bad = dut_bad + 1;
      if (differs(2)) vic_bad = vic_bad + 1;
    end
  endtask

  task reset_all;
    begin
      @(negedge clk); rst_n = 0; cmd_valid = 0; irq = 0; retract = 0; rsp_ready = 1;
      repeat (3) @(negedge clk); rst_n = 1;
    end
  endtask

  integer trial_bits, c, b, trials = 0, dut_fail = 0, dut_unrepaired = 0, vic_visible = 0, free_bad, second_clock = 0, never = 0;
  initial begin
    // 1. fault-free equivalence of the triplicated and single-copy PLIC
    dut_bad = 0; vic_bad = 0; reset_all(); run_cycles(100000);
    free_bad = dut_bad;
    $display("[PLIC] fault-free cycles=100000 tmr_mismatch=%0d single_mismatch=%0d", dut_bad, vic_bad);

    // 2. every stored bit of every copy
    for (c = 0; c < 3; c = c + 1)
      for (b = 0; b < STATE_BITS + FLOP_BITS; b = b + 1) begin
        reset_all(); dut_bad = 0; vic_bad = 0;
        run_cycles(200);
        @(negedge clk); drive_random(); f_copy = c; f_bit = b;
        -> flip_dut; if (c == 0) -> flip_vic;
        #4; if (differs(1)) dut_bad = dut_bad + 1; if (differs(2)) vic_bad = vic_bad + 1;
        // A stored state bit is repaired at the next clock. A flipped pipeline flop
        // (output id, input sample) can enter that copy's state first, so it may
        // need one more clock.
        @(posedge clk); #2;  // sirv flops assign with #1
        if (dut.st[0] !== dut.st[1] || dut.st[0] !== dut.st[2]) begin
          if (b < STATE_BITS) dut_unrepaired = dut_unrepaired + 1; else second_clock = second_clock + 1;
          @(negedge clk); #4; if (differs(1)) dut_bad = dut_bad + 1;
          @(posedge clk); #2;
          if (dut.st[0] !== dut.st[1] || dut.st[0] !== dut.st[2]) never = never + 1;
        end
        run_cycles(300);
        trials = trials + 1;
        if (dut_bad != 0) begin dut_fail = dut_fail + 1; $display("[PLIC] TMR visible: copy=%0d bit=%0d", c, b); end
        if (c == 0 && vic_bad != 0) vic_visible = vic_visible + 1;
      end

    $display("[PLIC] injections=%0d tmr_output_visible=%0d tmr_state_not_repaired=%0d", trials, dut_fail, dut_unrepaired);
    $display("[PLIC] pipeline-flop upsets needing a second clock=%0d still_divergent_after_two=%0d", second_clock, never);
    $display("[PLIC] single-copy control: injections=%0d output_visible=%0d", STATE_BITS + FLOP_BITS, vic_visible);
    if (free_bad == 0 && dut_fail == 0 && dut_unrepaired == 0 && never == 0 && vic_visible > 0) $display("TEST_PASS");
    else $display("TEST_FAIL");
    $finish;
  end
endmodule
