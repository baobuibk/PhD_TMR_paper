// Testbench top: E203 TMR SoC, clocks, memory image load, pass/fail check.
// Defines: SPI_LOAD (boot from SPI flash). Plusargs: see README.md.

`include "e203_defines.v"

`ifdef SPI_LOAD
  `include "tb_spi_flash.svh"
`endif

`ifdef XILINX_SIMULATOR
  `ifndef TB_NO_FAULT_INJECT
    `define TB_FAULT_INJECT
  `endif
`endif

module tb_top();

  reg  clk;
  reg  lfextclk;
  reg  rst_n;

  wire hfclk = clk;

  `define CPU_TOP u_e203_soc_top.u_e203_subsys_top.u_e203_subsys_main.u_e203_cpu_top
`ifndef TRIPLE_CASE
  `define EXU `CPU_TOP.u_e203_cpu.gen_cores[0].u_e203_core.u_e203_exu
`else
  `define EXU `CPU_TOP.u_e203_cpu.u_e203_core.u_e203_exu
`endif

  `define ITCM_N(n) `CPU_TOP.gen_srams[n].u_e203_srams.u_e203_itcm_ram.u_e203_itcm_gnrl_ram.u_sirv_sim_ram
  `define DTCM_N(n) `CPU_TOP.gen_srams[n].u_e203_srams.u_e203_dtcm_ram.u_e203_dtcm_gnrl_ram.u_sirv_sim_ram
  `define ITCM `ITCM_N(0)
  `include "tb_signature.svh"

  `define PC_WRITE_TOHOST       `E203_PC_SIZE'h80000086
  `define PC_EXT_IRQ_BEFOR_MRET `E203_PC_SIZE'h800000a6
  `define PC_SFT_IRQ_BEFOR_MRET `E203_PC_SIZE'h800000be
  `define PC_TMR_IRQ_BEFOR_MRET `E203_PC_SIZE'h800000d6
  `define PC_AFTER_SETMTVEC     `E203_PC_SIZE'h8000015C

  wire [`E203_XLEN-1:0] x3 = `EXU.u_e203_exu_regfile.rf_r[3];
  wire [`E203_PC_SIZE-1:0] pc = `EXU.u_e203_exu_commit.alu_cmt_i_pc;
  wire [`E203_PC_SIZE-1:0] pc_vld = `EXU.u_e203_exu_commit.alu_cmt_i_valid;

  reg [31:0] pc_write_to_host_cnt;
  reg [31:0] pc_write_to_host_cycle;
  reg [31:0] valid_ir_cycle;
  reg [31:0] cycle_count;
  reg pc_write_to_host_flag;

  reg [`E203_PC_SIZE-1:0] tohost_pc;
  initial begin
    tohost_pc = `PC_WRITE_TOHOST;
    if ($value$plusargs("TOHOST_PC=%h", tohost_pc))
      $display("TOHOST_PC overridden: 0x%h", tohost_pc);
  end

  always @(posedge hfclk or negedge rst_n)
  begin
    if(rst_n == 1'b0) begin
        pc_write_to_host_cnt <= 32'b0;
        pc_write_to_host_flag <= 1'b0;
        pc_write_to_host_cycle <= 32'b0;
    end
    else if (pc_vld & (pc == tohost_pc)) begin
        pc_write_to_host_cnt <= pc_write_to_host_cnt + 1'b1;
        pc_write_to_host_flag <= 1'b1;
        if (pc_write_to_host_flag == 1'b0) begin
            pc_write_to_host_cycle <= cycle_count;
        end
    end
  end

  always @(posedge hfclk or negedge rst_n)
  begin
    if(rst_n == 1'b0) begin
        cycle_count <= 32'b0;
    end
    else begin
        cycle_count <= cycle_count + 1'b1;
    end
  end

  wire i_valid = `EXU.i_valid;
  wire i_ready = `EXU.i_ready;

  always @(posedge hfclk or negedge rst_n)
  begin
    if(rst_n == 1'b0) begin
        valid_ir_cycle <= 32'b0;
    end
    else if(i_valid & i_ready & (pc_write_to_host_flag == 1'b0)) begin
        valid_ir_cycle <= valid_ir_cycle + 1'b1;
    end
  end

  `define EXT_IRQ u_e203_soc_top.u_e203_subsys_top.u_e203_subsys_main.plic_ext_irq
  `define SFT_IRQ u_e203_soc_top.u_e203_subsys_top.u_e203_subsys_main.clint_sft_irq
  `define TMR_IRQ u_e203_soc_top.u_e203_subsys_top.u_e203_subsys_main.clint_tmr_irq

  `define U_CPU u_e203_soc_top.u_e203_subsys_top.u_e203_subsys_main.u_e203_cpu_top.u_e203_cpu
  `define ITCM_BUS_ERR `U_CPU.gen_tcm[0].u_e203_itcm_ctrl.sram_icb_rsp_err
  `define ITCM_BUS_READ `U_CPU.gen_tcm[0].u_e203_itcm_ctrl.sram_icb_rsp_read
`ifndef TRIPLE_CASE
  `define STATUS_MIE   `U_CPU.gen_cores[0].u_e203_core.u_e203_exu.u_e203_exu_commit.u_e203_exu_excp.status_mie_r
`else
  `define STATUS_MIE   `U_CPU.u_e203_core.u_e203_exu.u_e203_exu_commit.u_e203_exu_excp.status_mie_r
`endif
  wire stop_assert_irq = (pc_write_to_host_cnt > 32);

  reg tb_itcm_bus_err;

  reg tb_ext_irq;
  reg tb_tmr_irq;
  reg tb_sft_irq;
  initial begin
    tb_ext_irq = 1'b0;
    tb_tmr_irq = 1'b0;
    tb_sft_irq = 1'b0;
  end

`ifndef TRIPLE_CASE
  initial begin : legacy_pc_force
    bit en;
`ifdef TB_LEGACY_PC_FORCE
    en = 1'b1;
`else
    en = $test$plusargs("LEGACY_PC_FORCE");
`endif
    if (en) begin
      $display("LEGACY_PC_FORCE enabled: core0 inspect_pc forced to 0xFFFFFFFF at 18.6us");
      #18.6us;
      force tb_top.u_e203_soc_top.u_e203_subsys_top.u_e203_subsys_main.u_e203_cpu_top.u_e203_cpu.gen_cores[0].u_e203_core.inspect_pc[31:0] = 32'hFFFF_FFFF;

      forever begin
        @(negedge tb_top.u_e203_soc_top.u_e203_subsys_top.u_e203_subsys_main.u_e203_cpu_top.u_e203_cpu.clk);
        force tb_top.u_e203_soc_top.u_e203_subsys_top.u_e203_subsys_main.u_e203_cpu_top.u_e203_cpu.gen_cores[0].u_e203_core.inspect_pc[31:0] = 32'hFFFF_FFFF;
      end
    end
  end
`endif
`ifdef ENABLE_TB_FORCE
  initial begin
    tb_itcm_bus_err = 1'b0;
    #100
    @(pc == `PC_AFTER_SETMTVEC )
    forever begin
      repeat ($urandom_range(1, 20)) @(posedge clk) tb_itcm_bus_err = 1'b0;
      repeat ($urandom_range(1, 200)) @(posedge clk) tb_itcm_bus_err = 1'b1;
      if(stop_assert_irq) begin
          break;
      end
    end
  end

  initial begin
    force `EXT_IRQ = tb_ext_irq;
    force `SFT_IRQ = tb_sft_irq;
    force `TMR_IRQ = tb_tmr_irq;

    force `ITCM_BUS_ERR = tb_itcm_bus_err
                        & `STATUS_MIE
                        & `ITCM_BUS_READ
                        ;
  end

  initial begin
    #100
    @(pc == `PC_AFTER_SETMTVEC )
    forever begin
      repeat ($urandom_range(1, 1000)) @(posedge clk) tb_ext_irq = 1'b0;
      tb_ext_irq = 1'b1;
      @((pc == `PC_EXT_IRQ_BEFOR_MRET))
      tb_ext_irq = 1'b0;
      if(stop_assert_irq) begin
          break;
      end
    end
  end

  initial begin
    #100
    @(pc == `PC_AFTER_SETMTVEC )
    forever begin
      repeat ($urandom_range(1, 1000)) @(posedge clk) tb_sft_irq = 1'b0;
      tb_sft_irq = 1'b1;
      @((pc == `PC_SFT_IRQ_BEFOR_MRET))
      tb_sft_irq = 1'b0;
      if(stop_assert_irq) begin
          break;
      end
    end
  end

  initial begin
    #100
    @(pc == `PC_AFTER_SETMTVEC )
    forever begin
      repeat ($urandom_range(1, 1000)) @(posedge clk) tb_tmr_irq = 1'b0;
      tb_tmr_irq = 1'b1;
      @((pc == `PC_TMR_IRQ_BEFOR_MRET))
      tb_tmr_irq = 1'b0;
      if(stop_assert_irq) begin
          break;
      end
    end
  end
`endif

  reg[8*300:1] testcase;
  integer dumpwave;
  bit fi_ok = 1'b1;
  bit spi_ok = 1'b1;
  bit signature_ok = 1'b1;
  int unsigned tb_seed_top = 0;
  initial if ($value$plusargs("SEED=%d", tb_seed_top)) ;

  initial begin
    $display("!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!");
    if($value$plusargs("TESTCASE=%s",testcase))begin
      $display("TESTCASE=%s",testcase);
    end

    pc_write_to_host_flag <=0;
    clk   <=0;
    lfextclk   <=0;
    rst_n <=0;
    $display("~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~");
    #120 rst_n <=1;

    @(pc_write_to_host_cnt == 32'd8) #10 rst_n <=1;
`ifdef ENABLE_TB_FORCE
    $display("TEST");
    @((~tb_tmr_irq) & (~tb_sft_irq) & (~tb_ext_irq)) #10 rst_n <=1;
`endif

        $display("~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~");
        $display("~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~");
        $display("~~~~~~~~~~~~~ Test Result Summary ~~~~~~~~~~~~~~~~~~~~~~");
        $display("~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~");
        $display("~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~");
        $display("~TESTCASE: %s ~~~~~~~~~~~~~", testcase);
        $display("~~~~~~~~~~~~~~Total cycle_count value: %d ~~~~~~~~~~~~~", cycle_count);
        $display("~~~~~~~~~~The valid Instruction Count: %d ~~~~~~~~~~~~~", valid_ir_cycle);
        $display("~~~~~The test ending reached at cycle: %d ~~~~~~~~~~~~~", pc_write_to_host_cycle);
        $display("~~~~~~~~~~~~~~~The final x3 Reg value: %d ~~~~~~~~~~~~~", x3);
        $display("~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~");
        $display("~SEED: %0d ~~~~~~~~~~~~~", tb_seed_top);
`ifdef TB_FAULT_INJECT
    fi_final_check(x3 == 1, fi_ok);
`endif
    tb_dump_signature(signature_ok);
    if ((x3 == 1) && fi_ok && spi_ok && signature_ok) begin
        $display("~~~~~~~~~~~~~~~~ TEST_PASS ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~");
        $display("~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~");
        $display("~~~~~~~~~ #####     ##     ####    #### ~~~~~~~~~~~~~~~~");
        $display("~~~~~~~~~ #    #   #  #   #       #     ~~~~~~~~~~~~~~~~");
        $display("~~~~~~~~~ #    #  #    #   ####    #### ~~~~~~~~~~~~~~~~");
        $display("~~~~~~~~~ #####   ######       #       #~~~~~~~~~~~~~~~~");
        $display("~~~~~~~~~ #       #    #  #    #  #    #~~~~~~~~~~~~~~~~");
        $display("~~~~~~~~~ #       #    #   ####    #### ~~~~~~~~~~~~~~~~");
        $display("~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~");
    end
    else begin
        $display("~~~~~~~~~~~~~~~~ TEST_FAIL ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~");
        $display("~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~");
        $display("~~~~~~~~~~######    ##       #    #     ~~~~~~~~~~~~~~~~");
        $display("~~~~~~~~~~#        #  #      #    #     ~~~~~~~~~~~~~~~~");
        $display("~~~~~~~~~~#####   #    #     #    #     ~~~~~~~~~~~~~~~~");
        $display("~~~~~~~~~~#       ######     #    #     ~~~~~~~~~~~~~~~~");
        $display("~~~~~~~~~~#       #    #     #    #     ~~~~~~~~~~~~~~~~");
        $display("~~~~~~~~~~#       #    #     #    ######~~~~~~~~~~~~~~~~");
        $display("~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~");
    end
    #10
     $finish;
  end

  initial begin
    #40000000
        $display("Time Out !!!");
     $finish;
  end

  always
  begin
     #2 clk <= ~clk;
  end

  always
  begin
     #33 lfextclk <= ~lfextclk;
  end

  initial begin
    if($value$plusargs("DUMPWAVE=%d",dumpwave)) begin
      if(dumpwave != 0) begin

	 `ifdef vcs
            $display("VCS used");
            $fsdbDumpfile("tb_top.fsdb");
            $fsdbDumpvars(0, tb_top, "+mda","+struct");
         `endif

	 `ifdef iverilog
            $display("iverlog used");
	    $dumpfile("tb_top.vcd");
            $dumpvars(0, tb_top);
         `endif
      end
    end
  end

  integer i;

    reg [7:0] itcm_mem [0:(`E203_ITCM_RAM_DP*8)-1];

  function automatic [7:0] tb_x2zero(input [7:0] b);
    tb_x2zero = (^b === 1'bx) ? 8'h00 : b;
  endfunction
  task automatic tcm_write_itcm(input integer idx, input [`E203_ITCM_RAM_DW-1:0] w);
    begin
      `ITCM_N(0).mem_r[idx] = w;
`ifndef TRIPLE_CASE
      `ITCM_N(1).mem_r[idx] = w;
      `ITCM_N(2).mem_r[idx] = w;
`endif
    end
  endtask
  task automatic tcm_zero_all;
    integer k;
    begin
      for (k = 0; k < `E203_ITCM_RAM_DP; k = k + 1) tcm_write_itcm(k, {`E203_ITCM_RAM_DW{1'b0}});
      for (k = 0; k < `E203_DTCM_RAM_DP; k = k + 1) begin
        `DTCM_N(0).mem_r[k] = {`E203_DTCM_RAM_DW{1'b0}};
        `DTCM_N(0).gen_ecc.check_r[k] = 0;
`ifndef TRIPLE_CASE
        `DTCM_N(1).mem_r[k] = {`E203_DTCM_RAM_DW{1'b0}};
        `DTCM_N(1).gen_ecc.check_r[k] = 0;
        `DTCM_N(2).mem_r[k] = {`E203_DTCM_RAM_DW{1'b0}};
        `DTCM_N(2).gen_ecc.check_r[k] = 0;
`endif
      end
    end
  endtask

`ifdef SPI_LOAD

  localparam SPI_PAYLOAD_OFF = 32'h0000_1000;
  wire spi_flash_sck;
  wire spi_flash_cs_n;
  wire spi_flash_mosi;
  wire spi_flash_miso;
  tb_spi_flash #(.AW(17)) u_spi_flash (
    .sck  (spi_flash_sck ),
    .cs_n (spi_flash_cs_n),
    .mosi (spi_flash_mosi),
    .miso (spi_flash_miso)
  );
  reg [8*300:1] spi_loader_file;
  reg [7:0]     spi_loader_mem [0:SPI_PAYLOAD_OFF-1];
  integer       spi_len;
  integer       spi_x2zero;
  initial begin
    if (!$value$plusargs("SPI_LOADER=%s", spi_loader_file)) begin
      $display("[SPI] ERROR: SPI_LOAD is defined but +SPI_LOADER=<file> is missing");
      $display("~~~~~~~~~~~~~~~~ TEST_FAIL ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~ (no loader)");
      $finish;
    end
    $readmemh(spi_loader_file, spi_loader_mem);
    $readmemh({testcase, ".riscv.verilog"}, itcm_mem);
    tcm_zero_all();
    #1;

    for (i = 0; i < SPI_PAYLOAD_OFF - 4; i = i + 1)
      if (^spi_loader_mem[i] !== 1'bx) u_spi_flash.mem[i] = spi_loader_mem[i];

    spi_len = 0;
    for (i = 0; i < (`E203_ITCM_RAM_DP*8); i = i + 1)
      if (^itcm_mem[i] !== 1'bx) spi_len = i + 1;
    spi_len = ((spi_len + 7) / 8) * 8;

    spi_x2zero = 0;
    for (i = 0; i < spi_len; i = i + 1) begin
      if (^itcm_mem[i] !== 1'bx) u_spi_flash.mem[SPI_PAYLOAD_OFF + i] = itcm_mem[i];
      else begin u_spi_flash.mem[SPI_PAYLOAD_OFF + i] = 8'h00; spi_x2zero = spi_x2zero + 1; end
    end

    u_spi_flash.mem[SPI_PAYLOAD_OFF - 4] = spi_len[7:0];
    u_spi_flash.mem[SPI_PAYLOAD_OFF - 3] = spi_len[15:8];
    u_spi_flash.mem[SPI_PAYLOAD_OFF - 2] = spi_len[23:16];
    u_spi_flash.mem[SPI_PAYLOAD_OFF - 1] = spi_len[31:24];
    $display("[SPI] SPI_LOAD: ITCM not written by the testbench; boot from SPI flash at 0x20000000");
    $display("[SPI] loader file %0s", spi_loader_file);
    $display("[SPI] program image: %0d bytes at flash offset 0x%0h (%0d unset bytes written as 0)",
             spi_len, SPI_PAYLOAD_OFF, spi_x2zero);
    $display("[SPI] flash 0x0000: %h%h%h%h  flash 0x1000: %h%h%h%h",
             u_spi_flash.mem[3], u_spi_flash.mem[2], u_spi_flash.mem[1], u_spi_flash.mem[0],
             u_spi_flash.mem[SPI_PAYLOAD_OFF+3], u_spi_flash.mem[SPI_PAYLOAD_OFF+2],
             u_spi_flash.mem[SPI_PAYLOAD_OFF+1], u_spi_flash.mem[SPI_PAYLOAD_OFF+0]);
  end

  reg     spi_boot_seen = 1'b0;
  integer spi_miscmp;
  integer spi_j;
  reg [7:0] spi_b;
  always @(posedge hfclk) begin
    if (rst_n && !spi_boot_seen && pc_vld[0] && (pc == `E203_PC_SIZE'h8000_0000)) begin
      spi_boot_seen <= 1'b1;
      spi_miscmp = 0;
      for (spi_j = 0; spi_j < spi_len; spi_j = spi_j + 1) begin
        spi_b = `ITCM_N(0).mem_r[spi_j/8][(spi_j%8)*8 +: 8];
        if (spi_b !== u_spi_flash.mem[SPI_PAYLOAD_OFF + spi_j]) spi_miscmp = spi_miscmp + 1;
`ifndef TRIPLE_CASE
        spi_b = `ITCM_N(1).mem_r[spi_j/8][(spi_j%8)*8 +: 8];
        if (spi_b !== u_spi_flash.mem[SPI_PAYLOAD_OFF + spi_j]) spi_miscmp = spi_miscmp + 1;
        spi_b = `ITCM_N(2).mem_r[spi_j/8][(spi_j%8)*8 +: 8];
        if (spi_b !== u_spi_flash.mem[SPI_PAYLOAD_OFF + spi_j]) spi_miscmp = spi_miscmp + 1;
`endif
      end
      $display("[SPI] first instruction at 0x80000000 executed at cycle %0d (time %0t)", cycle_count, $realtime);
      $display("[SPI] flash READ transactions %0d, data bytes %0d, first address 0x%h, last address 0x%h",
               u_spi_flash.n_xfer, u_spi_flash.n_bytes, u_spi_flash.first_addr, u_spi_flash.last_addr);
      $display("[SPI] ITCM (all copies) compared with the image: %0d bytes, %0d mismatches", spi_len, spi_miscmp);
      if (spi_miscmp != 0) spi_ok = 1'b0;
    end
  end

  integer spi_trace_n = 0;
  integer spi_trace_cnt = 0;
  integer spi_trap_cnt = 0;
  initial if ($value$plusargs("SPI_TRACE=%d", spi_trace_n)) ;
  always @(posedge hfclk) if (rst_n && !spi_boot_seen) begin
    if (`EXU.u_e203_exu_commit.alu_cmt_i_valid && `EXU.u_e203_exu_commit.alu_cmt_i_ready
        && (spi_trace_cnt < spi_trace_n)) begin
      spi_trace_cnt <= spi_trace_cnt + 1;
      $display("[SPI] trace %0d: cycle %0d pc 0x%h instr 0x%h", spi_trace_cnt, cycle_count,
               `EXU.u_e203_exu_commit.alu_cmt_i_pc, `EXU.u_e203_exu_commit.alu_cmt_i_instr);
    end
    if ((`EXU.u_e203_exu_commit.cmt_cause_ena === 1'b1) && (spi_trap_cnt < 4)) begin
      spi_trap_cnt <= spi_trap_cnt + 1;
      spi_ok = 1'b0;
      $display("[SPI] TRAP before the program start: cycle %0d cause 0x%h epc 0x%h badaddr 0x%h",
               cycle_count, `EXU.u_e203_exu_commit.cmt_cause, `EXU.u_e203_exu_commit.cmt_epc,
               `EXU.u_e203_exu_commit.cmt_badaddr);
    end
  end

  final begin
    if (!spi_boot_seen) begin
      $display("[SPI] the program in the ITCM was never started");
      $display("[SPI] flash READ transactions %0d, data bytes %0d, first address 0x%h, last address 0x%h",
               u_spi_flash.n_xfer, u_spi_flash.n_bytes, u_spi_flash.first_addr, u_spi_flash.last_addr);
      $display("[SPI] last commit pc 0x%h, reset vector 0x%h, cycle %0d", pc,
               u_e203_soc_top.u_e203_subsys_top.u_e203_subsys_main.pc_rtvec, cycle_count);
    end
  end
`else
    initial begin
      $readmemh({testcase, ".riscv.verilog"}, itcm_mem);

      tcm_zero_all();

      for (i=0;i<(`E203_ITCM_RAM_DP);i=i+1) begin
          tcm_write_itcm(i, {tb_x2zero(itcm_mem[i*8+7]), tb_x2zero(itcm_mem[i*8+6]),
                             tb_x2zero(itcm_mem[i*8+5]), tb_x2zero(itcm_mem[i*8+4]),
                             tb_x2zero(itcm_mem[i*8+3]), tb_x2zero(itcm_mem[i*8+2]),
                             tb_x2zero(itcm_mem[i*8+1]), tb_x2zero(itcm_mem[i*8+0])});
      end

        $display("ITCM 0x00: %h", `ITCM.mem_r[8'h00]);
        $display("ITCM 0x01: %h", `ITCM.mem_r[8'h01]);
        $display("ITCM 0x02: %h", `ITCM.mem_r[8'h02]);
        $display("ITCM 0x03: %h", `ITCM.mem_r[8'h03]);
        $display("ITCM 0x04: %h", `ITCM.mem_r[8'h04]);
        $display("ITCM 0x05: %h", `ITCM.mem_r[8'h05]);
        $display("ITCM 0x06: %h", `ITCM.mem_r[8'h06]);
        $display("ITCM 0x07: %h", `ITCM.mem_r[8'h07]);
        $display("ITCM 0x16: %h", `ITCM.mem_r[8'h16]);
        $display("ITCM 0x20: %h", `ITCM.mem_r[8'h20]);
    // HMR/TMR: the legacy stock-E203 gpioA interrupt pulse was removed here. gpioA
    // was not connected to the PLIC when the FI firmware was written; F-5 ORs it
    // into PLIC ID 16, where the pulse (a force on a reg) corrupted claim logs
    // and, left asserted after release, caused an interrupt storm.
  end
`endif

  wire jtag_TDI = 1'b0;
  wire jtag_TDO;
  wire jtag_TCK = 1'b0;
  wire jtag_TMS = 1'b0;
  wire jtag_TRST = 1'b0;

  wire jtag_DRV_TDO = 1'b0;

e203_soc_top u_e203_soc_top(

   .hfextclk(hfclk),
   .hfxoscen(),

   .lfextclk(lfextclk),
   .lfxoscen(),

   .io_pads_jtag_TCK_i_ival (jtag_TCK),
   .io_pads_jtag_TMS_i_ival (jtag_TMS),
   .io_pads_jtag_TDI_i_ival (jtag_TDI),
   .io_pads_jtag_TDO_o_oval (jtag_TDO),
   .io_pads_jtag_TDO_o_oe (),

   .io_pads_gpioA_i_ival(32'b0),
   .io_pads_gpioA_o_oval(),
   .io_pads_gpioA_o_oe  (),

   .io_pads_gpioB_i_ival(32'b0),
   .io_pads_gpioB_o_oval(),
   .io_pads_gpioB_o_oe  (),

`ifdef SPI_LOAD

   .io_pads_qspi0_sck_o_oval (spi_flash_sck ),
   .io_pads_qspi0_cs_0_o_oval(spi_flash_cs_n),
   .io_pads_qspi0_dq_0_i_ival(1'b1),
   .io_pads_qspi0_dq_0_o_oval(spi_flash_mosi),
   .io_pads_qspi0_dq_0_o_oe  (),
   .io_pads_qspi0_dq_1_i_ival(spi_flash_miso),
   .io_pads_qspi0_dq_1_o_oval(),
   .io_pads_qspi0_dq_1_o_oe  (),
`else
   .io_pads_qspi0_sck_o_oval (),
   .io_pads_qspi0_cs_0_o_oval(),
   .io_pads_qspi0_dq_0_i_ival(1'b1),
   .io_pads_qspi0_dq_0_o_oval(),
   .io_pads_qspi0_dq_0_o_oe  (),
   .io_pads_qspi0_dq_1_i_ival(1'b1),
   .io_pads_qspi0_dq_1_o_oval(),
   .io_pads_qspi0_dq_1_o_oe  (),
`endif
   .io_pads_qspi0_dq_2_i_ival(1'b1),
   .io_pads_qspi0_dq_2_o_oval(),
   .io_pads_qspi0_dq_2_o_oe  (),
   .io_pads_qspi0_dq_3_i_ival(1'b1),
   .io_pads_qspi0_dq_3_o_oval(),
   .io_pads_qspi0_dq_3_o_oe  (),

   .io_pads_aon_erst_n_i_ival (rst_n),
   .io_pads_aon_pmu_dwakeup_n_i_ival (1'b1),

   .io_pads_aon_pmu_vddpaden_o_oval (),
    .io_pads_aon_pmu_padrst_o_oval    (),

`ifdef SPI_LOAD
    .io_pads_bootrom_n_i_ival       (1'b1),
`else
    .io_pads_bootrom_n_i_ival       (1'b0),
`endif
    .io_pads_dbgmode0_n_i_ival       (1'b1),
    .io_pads_dbgmode1_n_i_ival       (1'b1),
    .io_pads_dbgmode2_n_i_ival       (1'b1)
);

`ifdef TB_FOLLOWUP
  `include "tb_followup.svh"
`endif
`ifdef TB_SAFETY
  `include "tb_safety.svh"
`endif
`include "tb_benchmark.svh"

`ifdef TB_FAULT_INJECT
  `include "tb_fault_inject.svh"
  `include "tb_monte_carlo.svh"
  `include "tb_control_fault.svh"
`endif

`include "tb_tmro_contract.svh"
endmodule
