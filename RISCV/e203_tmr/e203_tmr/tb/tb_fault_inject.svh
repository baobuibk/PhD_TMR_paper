// Directed fault injection, recovery monitors, [FI-RESULT] report and pw_* wave probes.
// Plusargs +FI_*: see README.md.

`ifndef TB_FAULT_INJECT_SVH
`define TB_FAULT_INJECT_SVH

`define FI_CORE_P(c)  `U_CPU.gen_cores[c].u_e203_core
`define FI_RFQ(c,r)   `FI_CORE_P(c).u_e203_exu.u_e203_exu_regfile.regfile[r].rfno0.rf_dffl.qout_r
`define FI_CSRP(c)    `FI_CORE_P(c).u_e203_exu.u_e203_exu_csr
`define FI_IFETCH(c)  `FI_CORE_P(c).u_e203_ifu.u_e203_ifu_ifetch
`define FI_PCQ(c)     `FI_CORE_P(c).u_e203_ifu.u_e203_ifu_ifetch.pc_dfflr.qout_r

`ifndef FI_ERR_SIG
  `define FI_ERR_SIG  `U_CPU.u_triple_unit.error_o
`endif
`ifndef FI_RCV_SIG
  `define FI_RCV_SIG  `U_CPU.u_triple_unit.recover_en
`endif
`ifndef FI_NO_RECOVER_DONE
  `ifndef FI_DONE_SIG
    `define FI_DONE_SIG `U_CPU.u_triple_unit.u_shadow_register.o_recover_done
  `endif
`endif
`ifndef FI_CLK
  `define FI_CLK      `U_CPU.clk
`endif

  localparam int FI_T_NONE = -1, FI_T_RF = 0, FI_T_CSR = 1, FI_T_PC = 2,
                 FI_T_BUS  = 3,  FI_T_PCOUT = 4, FI_T_ITCM = 5, FI_T_DTCM = 6, FI_T_TCMCTL = 7, FI_T_IR = 8;
  localparam int FI_E_RECOVER = 0, FI_E_MASKED = 1, FI_E_PERM = 2, FI_E_ANY = 3,
                 FI_E_MEM = 4, FI_E_MEMDET = 5,
                 FI_E_MEMCTL = 6;

  string        fi_target_s = "none";
  string        fi_mode_s   = "transient";
  string        fi_time_s   = "1000";
  string        fi_reg_s    = "";
  string        fi_expect_s = "";
  string        fi_arm_s    = "hmr";
  string        fi_test_name = "";
  int           fi_target   = FI_T_NONE;
  int           fi_core     = 0;
  int           fi_bit      = 0;
  int           fi_reg      = 8;
  int           fi_expect   = FI_E_RECOVER;
  int unsigned  fi_addr     = 0;
  bit           fi_en       = 1'b0;
  bit           fi_perm     = 1'b0;
  bit           fi_time_ns  = 1'b0;
  bit           fi_random   = 1'b0;
  bit           fi_check_cnt = 1'b0;
  longint       fi_time_val = 1000;
  longint       fi_tmin     = 200;
  longint       fi_tmax     = 3000;
  bit           fi_value_set = 1'b0;
  logic [31:0]  fi_value    = 32'h0;
  int unsigned  tb_seed     = 0;
  integer       fi_rseed    = 0;
  longint       tb_timeout_ns = 0;

  logic [31:0]  fi_mask;
  logic [31:0]  fi_pre_val, fi_post_val;
  bit           fi_injected = 1'b0;
  realtime      fi_inj_time;
  longint       fi_cyc      = 0;
  longint       fi_inj_cyc  = -1;
  longint       fi_arm_cyc  = -1;
  longint       fi_det_cyc  = -1;
  realtime      fi_det_time;
  longint       fi_rcv_start_cyc = -1, fi_rcv_end_cyc = -1, fi_rcv_done_cyc = -1;
  realtime      fi_rcv_start_time, fi_rcv_end_time;
  int           fi_rcv_starts = 0;
  int           fi_rcv_falls  = 0;
  int           fi_rcv_dones  = 0;
  int           fi_rcv_cycles = 0;
  int           fi_err_events = 0;
  int           fi_err_pre    = 0;
  int           fi_err_cycles = 0;
  longint       fi_last_err_cyc = -1;
  int           fi_evt_prints = 0;
  bit           fi_report_done = 1'b0;
  realtime      fi_clk_last, fi_clk_period = 0;

  event fi_ev_flop;
  event fi_ev_net_force;
  event fi_ev_net_release;

  wire [2:0] fi_err_w = `FI_ERR_SIG;
  wire       fi_rcv_w = `FI_RCV_SIG;
`ifdef FI_DONE_SIG
  wire       fi_done_w = `FI_DONE_SIG;
  localparam bit FI_HAVE_DONE = 1'b1;
`else
  wire       fi_done_w = 1'b0;
  localparam bit FI_HAVE_DONE = 1'b0;
`endif
  wire       fi_clk_w = `FI_CLK;

`ifndef FI_NO_GROUP_PROBES
  `define FI_VL `U_CPU.u_triple_unit.u_voter_logic
  wire [2:0] fi_grp_err [0:10];
  assign fi_grp_err[0]  = `FI_VL.misc_error;
  assign fi_grp_err[1]  = `FI_VL.ifu2_error;
  assign fi_grp_err[2]  = `FI_VL.lsuitcm_error;
  assign fi_grp_err[3]  = `FI_VL.lsudtcm_error;
  assign fi_grp_err[4]  = `FI_VL.ppi_error;
  assign fi_grp_err[5]  = `FI_VL.plic_error;
  assign fi_grp_err[6]  = `FI_VL.clint_error;
  assign fi_grp_err[7]  = `FI_VL.fio_error;
  assign fi_grp_err[8]  = `FI_VL.mem_error;
  assign fi_grp_err[9]  = `FI_VL.wbck_error;
  assign fi_grp_err[10] = `FI_VL.csr_error;
  function automatic string fi_grp_str();
    string s, n[11];
    n = '{"misc","ifu2itcm","lsu2itcm","lsu2dtcm","ppi","plic","clint","fio","mem","wbck","csr"};
    s = "";
    for (int g = 0; g < 11; g++) if (fi_grp_err[g] !== 3'b000) s = {s, $sformatf("%s=%03b ", n[g], fi_grp_err[g])};
    return (s == "") ? "none" : s;
  endfunction
`else
  function automatic string fi_grp_str(); return "n/a"; endfunction
`endif
  longint fi_first_x_cyc = -1;
  localparam int FI_X_GRACE_CYC = 16;
  longint fi_x_late_cycles = 0;
  longint fi_x_ctrl_first  = -1;
  longint fi_x_same_cycles = 0;
  wire    fi_cores_identical = (`FI_VL.q_core0 === `FI_VL.q_core1) && (`FI_VL.q_core1 === `FI_VL.q_core2);

  localparam int FI_RETRY_LIMIT = 3;
  `define FI_CTRL `U_CPU.u_triple_unit.u_csr_triple_controller
  bit     fi_perm_pcout_on = 1'b0;

  wire fi_hmr_en_wr = `U_CPU.HMR_apb_pselx & `U_CPU.HMR_apb_penable &
                      `U_CPU.HMR_apb_pwrite & (`U_CPU.HMR_apb_paddr[11:0] == 12'h000) &
                      `U_CPU.HMR_apb_pwdata[0];

  wire [31:0] fi_rf_w   [0:2][0:31];
  wire [31:0] fi_pc_w   [0:2];
  wire [31:0] fi_mscr_w [0:2];
  wire [31:0] fi_mepc_w [0:2];
  wire [31:0] fi_mtvec_w[0:2];

  function automatic string fi_basename(input string p);
    int k;
    for (k = p.len() - 1; k >= 0; k--) if (p[k] == "/" || p[k] == "\\") break;
    return p.substr(k + 1, p.len() - 1);
  endfunction

  function automatic string fi_target_name(input int t);
    case (t)
      FI_T_RF:    return "rf";
      FI_T_CSR:   return "csr";
      FI_T_PC:    return "pc";
      FI_T_IR:    return "ir";
      FI_T_BUS:   return "bus";
      FI_T_PCOUT: return "pcout";
      FI_T_ITCM:  return "itcm";
      FI_T_DTCM:  return "dtcm";
      FI_T_TCMCTL: return "tcmctl";
      default:    return "none";
    endcase
  endfunction

  function automatic string fi_reg_name();
    case (fi_target)
      FI_T_RF:    return $sformatf("x%0d", fi_reg);
      FI_T_CSR:   return (fi_reg == 0) ? "mscratch" : (fi_reg == 1) ? "mepc" : "mtvec";
      FI_T_BUS:   return (fi_reg == 1) ? "wbck_wdat" : "dtcm_wdata";
      FI_T_PC:    return "pc_r";
      FI_T_IR:    return "ifu_ir_r";
      FI_T_PCOUT: return "inspect_pc";
      FI_T_ITCM, FI_T_DTCM: return $sformatf("offset_0x%0h", fi_addr);
      FI_T_TCMCTL: return (fi_reg == 0) ? "itcm_holdup" : (fi_reg == 1) ? "itcm_rsp_valid" : (fi_reg == 2) ? "dtcm_rsp_valid" :
                          (fi_reg == 3) ? "dtcm_arbiter_outstanding" : "itcm_arbiter_outstanding";
      default:    return "-";
    endcase
  endfunction

  function automatic string fi_expect_name(input int e);
    case (e)
      FI_E_RECOVER: return "recover";
      FI_E_MASKED:  return "masked";
      FI_E_PERM:    return "permanent";
      FI_E_MEM:     return "mem";
      FI_E_MEMDET:  return "memdetect";
      FI_E_MEMCTL:  return "memctl";
      default:      return "any";
    endcase
  endfunction

  initial begin : fi_cfg
    string s, unit;
    longint n;
    int k;
    if ($value$plusargs("SEED=%d", tb_seed)) ;
    fi_rseed = tb_seed;
    $timeformat(-9, 1, " ns", 0);
    if ($value$plusargs("TB_TIMEOUT_NS=%d", tb_timeout_ns)) ;
    if ($value$plusargs("TESTCASE=%s", s)) fi_test_name = fi_basename(s);

    if ($value$plusargs("FI_TARGET=%s", fi_target_s)) begin
      fi_en = 1'b1;
      case (fi_target_s)
        "rf":    fi_target = FI_T_RF;
        "csr":   begin fi_target = FI_T_CSR; fi_reg = 1; end
        "pc":    fi_target = FI_T_PC;
        "ir":    fi_target = FI_T_IR;
        "bus":   begin fi_target = FI_T_BUS; fi_reg = 0; end
        "pcout": fi_target = FI_T_PCOUT;
        "itcm":  fi_target = FI_T_ITCM;
        "dtcm":  fi_target = FI_T_DTCM;
        "tcmctl": begin fi_target = FI_T_TCMCTL; fi_reg = 0; end
        default: begin
          $display("[FI] ERROR: unknown +FI_TARGET=%s (rf|csr|pc|ir|bus|pcout|itcm|dtcm|tcmctl)", fi_target_s);
          $fatal(1, "bad FI_TARGET");
        end
      endcase
    end
    if ($value$plusargs("FI_CORE=%d", fi_core)) ;
    if ($value$plusargs("FI_BIT=%d", fi_bit)) ;
    if ($value$plusargs("FI_ADDR=%h", fi_addr)) ;
    if ($value$plusargs("FI_REG=%s", fi_reg_s)) begin
      case (fi_target)
        FI_T_CSR: begin
          if      (fi_reg_s == "mscratch" || fi_reg_s == "0x340" || fi_reg_s == "340") fi_reg = 0;
          else if (fi_reg_s == "mepc"     || fi_reg_s == "0x341" || fi_reg_s == "341") fi_reg = 1;
          else if (fi_reg_s == "mtvec"    || fi_reg_s == "0x305" || fi_reg_s == "305") fi_reg = 2;
          else $fatal(1, "[FI] bad FI_REG=%s for csr (mscratch|mepc|mtvec)", fi_reg_s);
        end
        FI_T_BUS: begin
          if      (fi_reg_s == "dtcm_wdata" || fi_reg_s == "0") fi_reg = 0;
          else if (fi_reg_s == "wbck_wdat"  || fi_reg_s == "1") fi_reg = 1;
          else $fatal(1, "[FI] bad FI_REG=%s for bus (dtcm_wdata|wbck_wdat)", fi_reg_s);
        end
        FI_T_TCMCTL: begin
          if      (fi_reg_s == "holdup" || fi_reg_s == "0") fi_reg = 0;
          else if (fi_reg_s == "irsp"   || fi_reg_s == "1") fi_reg = 1;
          else if (fi_reg_s == "drsp"   || fi_reg_s == "2") fi_reg = 2;
          else if (fi_reg_s == "dfifo"  || fi_reg_s == "3") fi_reg = 3;
          else if (fi_reg_s == "ififo"  || fi_reg_s == "4") fi_reg = 4;
          else $fatal(1, "[FI] bad FI_REG=%s for tcmctl (holdup|irsp|drsp|dfifo|ififo)", fi_reg_s);
        end
        default: if ($sscanf(fi_reg_s, "%d", fi_reg) != 1) $fatal(1, "[FI] bad FI_REG=%s", fi_reg_s);
      endcase
    end
    if ($value$plusargs("FI_MODE=%s", fi_mode_s)) ;
    if (fi_mode_s == "permanent") fi_perm = 1'b1;
    else if (fi_mode_s != "transient") $fatal(1, "[FI] bad FI_MODE=%s", fi_mode_s);
    if ($value$plusargs("FI_VALUE=%h", fi_value)) fi_value_set = 1'b1;
    if ($value$plusargs("FI_ARM=%s", fi_arm_s)) ;
    if ($value$plusargs("FI_TIME=%s", fi_time_s)) ;
    unit = "";
    k = $sscanf(fi_time_s, "%d%s", n, unit);
    if (k < 1) $fatal(1, "[FI] bad FI_TIME=%s", fi_time_s);
    fi_time_val = n;
    fi_time_ns  = (unit == "ns");
    if ($test$plusargs("FI_RANDOM")) begin
      if ($value$plusargs("FI_RANDOM=%d", k) && k == 0) fi_random = 1'b0;
      else fi_random = 1'b1;
    end
    if ($value$plusargs("FI_TMIN=%d", fi_tmin)) ;
    if ($value$plusargs("FI_TMAX=%d", fi_tmax)) ;
    if (fi_random) begin
      fi_bit      = ($unsigned($random(fi_rseed)) % 32);
      fi_time_val = fi_tmin + ($unsigned($random(fi_rseed)) % (fi_tmax - fi_tmin + 1));
      fi_time_ns  = 1'b0;
    end
    if ($test$plusargs("FI_CHECK_CNT")) fi_check_cnt = 1'b1;
    fi_expect = fi_perm ? FI_E_PERM : FI_E_RECOVER;
    if (fi_target == FI_T_ITCM || fi_target == FI_T_DTCM) fi_expect = FI_E_MEM;
    if (fi_target == FI_T_TCMCTL) fi_expect = FI_E_MEMCTL;
    if ($value$plusargs("FI_EXPECT=%s", fi_expect_s)) begin
      case (fi_expect_s)
        "recover":   fi_expect = FI_E_RECOVER;
        "masked":    fi_expect = FI_E_MASKED;
        "permanent": fi_expect = FI_E_PERM;
        "any":       fi_expect = FI_E_ANY;
        "mem":       fi_expect = FI_E_MEM;
        "memdetect": fi_expect = FI_E_MEMDET;
        "memctl":    fi_expect = FI_E_MEMCTL;
        default:     $fatal(1, "[FI] bad FI_EXPECT=%s", fi_expect_s);
      endcase
    end
    if (fi_en) begin
      if (fi_core < 0 || fi_core > 2) $fatal(1, "[FI] FI_CORE must be 0..2");
      if (fi_bit < 0 || fi_bit > ((fi_target == FI_T_ITCM) ? 63 : 31))  $fatal(1, "[FI] FI_BIT must be 0..31 (0..63 for itcm)");
      if (fi_target == FI_T_RF && (fi_reg < 1 || fi_reg > 31)) $fatal(1, "[FI] FI_REG must be 1..31 for rf");
    end
    fi_mask = 32'h1 << fi_bit;

    $display("[FI] ==================== fault-injection configuration ====================");
    $display("[FI] TEST=%s SEED=%0d", fi_test_name, tb_seed);
    if (!fi_en) begin
      $display("[FI] fault injection DISABLED (no +FI_TARGET)");
    end else begin
      $display("[FI] TARGET=%s CORE=%0d REG=%s BIT=%0d MODE=%s EXPECT=%s",
               fi_target_name(fi_target), fi_core, fi_reg_name(), fi_bit,
               fi_perm ? "permanent" : "transient", fi_expect_name(fi_expect));
      if (fi_time_ns) $display("[FI] TIME=%0d ns (absolute)", fi_time_val);
      else            $display("[FI] TIME=%0d cycles after arm event '%s'%s", fi_time_val, fi_arm_s,
                               fi_random ? " (FI_RANDOM)" : "");
      if (fi_value_set) $display("[FI] VALUE=0x%08h (whole-value force)", fi_value);
      $display("[FI] probes: voter error (FI_ERR_SIG), recover_en (FI_RCV_SIG), done=%s",
               FI_HAVE_DONE ? "o_recover_done" : "(falling edge of recover_en)");
    end
    $display("[FI] =======================================================================");
  end

  `define FI_PLIC_MAN tb_top.u_e203_soc_top.u_e203_subsys_top.u_e203_subsys_main.u_e203_subsys_plic.u_sirv_plic_top.g_copy[0].u_sirv_plic_man
  `define FI_PLIC_SUBW tb_top.u_e203_soc_top.u_e203_subsys_top.u_e203_subsys_main.u_e203_subsys_plic
  `define FI_SHDW `U_CPU.u_triple_unit.u_shadow_register

  wire        pw_clk             = fi_clk_w;
  wire [2:0]  pw_voter_error     = `U_CPU.u_triple_unit.error_o;

  wire [1:0]  pw_hmr_state       = `FI_CTRL.state_q;
  wire        pw_hmr_irq_pend    = `FI_CTRL.irq_pend_q;
  wire        pw_hmr_irq         = `FI_PLIC_SUBW.hmr_irq;
  wire        pw_hmr_claim       = `FI_PLIC_SUBW.hmr_claim;
  wire        pw_hmr_irq_retract = `FI_PLIC_SUBW.hmr_irq_retract;
  wire [31:0] pw_hmr_wd_cnt      = `FI_CTRL.wd_cnt_q;
  wire        pw_hmr_timeout     = `FI_CTRL.tmo_flag_q;
  wire [2:0]  pw_hmr_mask        = `FI_CTRL.hmr_error_mask_q;

  wire        pw_io_irq_in       = `FI_PLIC_SUBW.plic_irq_i_15;
  wire        pw_plic_pend_hmr   = `FI_PLIC_MAN.irq_pend_r[15];
  wire        pw_plic_pend_io    = `FI_PLIC_MAN.irq_pend_r[16];
  wire        pw_plic_meip       = `FI_PLIC_SUBW.plic_ext_irq;
  wire [5:0]  pw_plic_top_id     = `FI_PLIC_MAN.plic_irq_id;
  wire        pw_plic_claim_hmr  = `FI_PLIC_MAN.icb_claim_irq[15];
  wire        pw_plic_claim_io   = `FI_PLIC_MAN.icb_claim_irq[16];
  wire        pw_plic_cmpl_hmr   = `FI_PLIC_MAN.icb_complete_irq[15];
  wire        pw_plic_cmpl_io    = `FI_PLIC_MAN.icb_complete_irq[16];

  wire        pw_uart_irq_in     = `FI_PLIC_SUBW.plic_irq_i_2;
  wire        pw_plic_pend_uart  = `FI_PLIC_MAN.irq_pend_r[3];
  wire        pw_plic_claim_uart = `FI_PLIC_MAN.icb_claim_irq[3];
  wire        pw_plic_cmpl_uart  = `FI_PLIC_MAN.icb_complete_irq[3];

  wire        pw_mstatus_mie     = `FI_CSRP(0).status_mie_r;
  wire [31:0] pw_pc_core0        = fi_pc_w[0];
  wire [31:0] pw_pc_core1        = fi_pc_w[1];
  wire [31:0] pw_pc_core2        = fi_pc_w[2];
  wire [31:0] pw_claim_log_s11   = fi_rf_w[0][27];

  wire        pw_recover_en      = fi_rcv_w;
  wire        pw_cores_quiet     = `FI_SHDW.i_hmr_quiet;
  wire        pw_restore_active  = `FI_SHDW.o_restore_active;
  wire        pw_core_rst        = `FI_SHDW.o_core_rst;
  wire        pw_rf_restore_we   = `FI_SHDW.o_rf_we;
  wire [4:0]  pw_rf_restore_idx  = `FI_SHDW.o_rf_waddr;
  wire        pw_csr_restore_we  = `FI_SHDW.o_csr_we;
  wire [31:0] pw_resume_pc       = `FI_SHDW.o_pc_shadow;
  wire        pw_pc_reload       = `FI_SHDW.o_pc_ena;
  wire        pw_recover_done    = `FI_SHDW.o_recover_done;

  wire [2:0]  pw_mem_itcm_err    = `U_CPU.itcm_err_ev;
  wire [2:0]  pw_mem_dtcm_err    = `U_CPU.dtcm_err_ev;
  wire        pw_mem_ctrl_err    = `U_CPU.tcm_ctrl_err_ev;
  wire [2:0]  pw_mem_itcm_flag   = `FI_CTRL.itcm_err_q;
  wire [2:0]  pw_mem_dtcm_flag   = `FI_CTRL.dtcm_err_q;
  wire        pw_mem_irq         = `FI_PLIC_SUBW.hmr_mem_irq;
  wire        pw_plic_pend_mem   = `FI_PLIC_MAN.irq_pend_r[14];
  wire        pw_plic_claim_mem  = `FI_PLIC_MAN.icb_claim_irq[14];
  wire        pw_plic_cmpl_mem   = `FI_PLIC_MAN.icb_complete_irq[14];
  wire [15:0] pw_mem_itcm_addr   = `FI_CTRL.itcm_err_addr_q;
  wire [15:0] pw_mem_dtcm_addr   = `FI_CTRL.dtcm_err_addr_q;
  wire        pw_scrub_read      = `U_CPU.scrub_rsp;

  string  fi_vcd_file = "fi_pw_probes.vcd";
  int     fi_vcd_from = 0, fi_vcd_len = 0;
  initial begin : fi_vcd
    #1;
    if (!$test$plusargs("FI_VCD")) disable fi_vcd;
    if ($value$plusargs("FI_VCD_FROM=%d", fi_vcd_from)) ;
    if ($value$plusargs("FI_VCD_LEN=%d", fi_vcd_len)) ;
    @(posedge fi_clk_w iff (fi_hmr_en_wr === 1'b1));
    repeat (fi_vcd_from) @(posedge fi_clk_w);
    $dumpfile("fi_pw_probes.vcd");
    $dumpvars(0, pw_clk, pw_voter_error, pw_hmr_state, pw_hmr_irq_pend, pw_hmr_irq, pw_hmr_claim,
                 pw_hmr_irq_retract, pw_hmr_wd_cnt, pw_hmr_timeout, pw_hmr_mask,
                 pw_io_irq_in, pw_plic_pend_hmr, pw_plic_pend_io, pw_plic_meip, pw_plic_top_id,
                 pw_plic_claim_hmr, pw_plic_claim_io, pw_plic_cmpl_hmr, pw_plic_cmpl_io,
                 pw_uart_irq_in, pw_plic_pend_uart, pw_plic_claim_uart, pw_plic_cmpl_uart,
                 pw_mstatus_mie, pw_pc_core0, pw_pc_core1, pw_pc_core2, pw_claim_log_s11,
                 pw_recover_en, pw_cores_quiet, pw_restore_active, pw_core_rst,
                 pw_rf_restore_we, pw_rf_restore_idx, pw_csr_restore_we, pw_resume_pc,
                 pw_pc_reload, pw_recover_done,
                 pw_mem_itcm_err, pw_mem_dtcm_err, pw_mem_ctrl_err, pw_mem_itcm_flag, pw_mem_dtcm_flag,
                 pw_mem_irq, pw_plic_pend_mem, pw_plic_claim_mem, pw_plic_cmpl_mem,
                 pw_mem_itcm_addr, pw_mem_dtcm_addr, pw_scrub_read);
    $display("[FI] VCD of the pw_* probes -> %s (from cycle %0d)", fi_vcd_file, fi_cyc);
    if (fi_vcd_len > 0) begin
      repeat (fi_vcd_len) @(posedge fi_clk_w);
      $dumpoff;
      $display("[FI] VCD window closed at cycle %0d", fi_cyc);
    end
  end

  `define FI_PLIC_SUB tb_top.u_e203_soc_top.u_e203_subsys_top.u_e203_subsys_main.u_e203_subsys_plic
  int     fi_io_irq_cyc = -1;
  longint fi_hmr_irq_cyc = -1, fi_hmr_claim_cyc = -1;
  initial begin : fi_io_irq
    #1;
    if (!$value$plusargs("FI_IO_IRQ=%d", fi_io_irq_cyc)) disable fi_io_irq;
    @(posedge fi_clk_w iff (fi_hmr_en_wr === 1'b1));
    repeat (fi_io_irq_cyc) @(posedge fi_clk_w);
    @(negedge fi_clk_w);
    force `FI_PLIC_SUB.plic_irq_i_15 = 1'b1;
    $display("[FI] IO-IRQ  PLIC source 16 (gpioB) pulsed at %0t, cycle %0d", $realtime, fi_cyc);
    repeat (4) @(negedge fi_clk_w);
    release `FI_PLIC_SUB.plic_irq_i_15;
  end

  int     fi_uart_irq_cyc = -1;
  initial begin : fi_uart_irq
    #1;
    if (!$value$plusargs("FI_UART_IRQ=%d", fi_uart_irq_cyc)) disable fi_uart_irq;
    @(posedge fi_clk_w iff (fi_hmr_en_wr === 1'b1));
    repeat (fi_uart_irq_cyc) @(posedge fi_clk_w);
    @(negedge fi_clk_w);
    force `FI_PLIC_SUB.plic_irq_i_2 = 1'b1;
    $display("[FI] UART-IRQ PLIC source 3 (uart0) pulsed at %0t, cycle %0d", $realtime, fi_cyc);
    repeat (4) @(negedge fi_clk_w);
    release `FI_PLIC_SUB.plic_irq_i_2;
  end
  always @(posedge fi_clk_w) begin
    if (fi_hmr_irq_cyc < 0 && `FI_PLIC_SUB.hmr_irq === 1'b1) begin
      fi_hmr_irq_cyc = fi_cyc;
      $display("[FI] HMR-IRQ asserted (PLIC ID 15) at %0t, cycle %0d", $realtime, fi_cyc);
    end
    if (fi_hmr_claim_cyc < 0 && `FI_PLIC_SUB.hmr_claim === 1'b1) begin
      fi_hmr_claim_cyc = fi_cyc;
      $display("[FI] HMR-CLAIM ID 15 claimed by the CPU at %0t, cycle %0d (IRQ->claim %0d cycles)",
               $realtime, fi_cyc, (fi_hmr_irq_cyc >= 0) ? (fi_cyc - fi_hmr_irq_cyc) : -1);
    end
  end

  function automatic bit fi_bus_live(int c);
    case (c)
      0: return (fi_reg == 1) ? (`FI_CORE_P(0).o_core_wbck_ena === 1'b1)
                              : ((`FI_CORE_P(0).lsu2dtcm_icb_cmd_valid & ~`FI_CORE_P(0).lsu2dtcm_icb_cmd_read) === 1'b1);
      1: return (fi_reg == 1) ? (`FI_CORE_P(1).o_core_wbck_ena === 1'b1)
                              : ((`FI_CORE_P(1).lsu2dtcm_icb_cmd_valid & ~`FI_CORE_P(1).lsu2dtcm_icb_cmd_read) === 1'b1);
      default: return (fi_reg == 1) ? (`FI_CORE_P(2).o_core_wbck_ena === 1'b1)
                              : ((`FI_CORE_P(2).lsu2dtcm_icb_cmd_valid & ~`FI_CORE_P(2).lsu2dtcm_icb_cmd_read) === 1'b1);
    endcase
  endfunction

  `define FI_MEM_ITCM_EV `U_CPU.itcm_err_ev
  `define FI_MEM_DTCM_EV `U_CPU.dtcm_err_ev
  `define FI_MEM_CTRL_EV `U_CPU.tcm_ctrl_err_ev
  `define FI_TCM_HOLDUP(c) `U_CPU.gen_tcm[c].u_e203_itcm_ctrl.ifu_holdup_dffl.qout_r
  `define FI_TCM_IRSP(c)   `U_CPU.gen_tcm[c].u_e203_itcm_ctrl.u_sram_icb_ctrl.u_sirv_1cyc_sram_ctrl.u_e1_stage.dp_gt_0.vld_dfflr.qout_r
  `define FI_TCM_DRSP(c)   `U_CPU.gen_tcm[c].u_e203_dtcm_ctrl.u_sram_icb_ctrl.u_sirv_1cyc_sram_ctrl.u_e1_stage.dp_gt_0.vld_dfflr.qout_r
  `define FI_TCM_DFIFO(c)  `U_CPU.gen_tcm[c].u_e203_dtcm_ctrl.u_dtcm_icb_arbt.arbt_num_gt_1_gen.dp_1.u_sirv_gnrl_rspid_fifo.dp_gt_0.vld_dfflr.qout_r
  `define FI_TCM_IFIFO(c)  `U_CPU.gen_tcm[c].u_e203_itcm_ctrl.u_itcm_icb_arbt.arbt_num_gt_1_gen.dp_1.u_sirv_gnrl_rspid_fifo.dp_gt_0.vld_dfflr.qout_r
  `define FI_SCRUB         `U_CPU.u_itcm_scrubber
  logic [63:0]  fi_mem_pre = '0, fi_mem_post = '0;
  longint       fi_mem_det_cyc   = -1;
  int           fi_mem_ev_target = 0;
  int           fi_mem_ev_other  = 0;
  int           fi_mem_ev_x      = 0;
  longint       fi_mem_first_other_cyc = -1;
  longint       fi_mem_last_ev_cyc = -1;
  int           fi_memdiff_i = 0;
  int           fi_memdiff_d = 0;
  int           fi_memctl_ev = 0;
  int           fi_resync_n  = 0;

  string        fi_mem2_s = "";
  bit           fi_mem2_en = 1'b0;
  bit           fi_mem2_is_itcm = 1'b0;
  bit           fi_mem2_injected = 1'b0;
  int           fi_mem2_copy = 0, fi_mem2_bit = 0, fi_mem2_time = 1000;
  int unsigned  fi_mem2_addr = 0;
  logic [63:0]  fi_mem2_pre = '0, fi_mem2_post = '0;
  longint       fi_mem2_inj_cyc = -1, fi_mem2_det_cyc = -1;

  longint       fi_scr_idle = 0, fi_scr_req = 0, fi_scr_rsp = 0, fi_scr_reads = 0;
  bit           fi_scr_trace = 1'b0;

  function automatic logic [63:0] fi_ram_word(input bit is_itcm, input int copy, input int unsigned addr);
    int idx;
    idx = is_itcm ? (addr >> 3) : (addr >> 2);
    if (is_itcm) begin
      case (copy)
        0: return `ITCM_N(0).mem_r[idx];
        1: return `ITCM_N(1).mem_r[idx];
        default: return `ITCM_N(2).mem_r[idx];
      endcase
    end else begin
      case (copy)
        0: return {32'h0, `DTCM_N(0).mem_r[idx]};
        1: return {32'h0, `DTCM_N(1).mem_r[idx]};
        default: return {32'h0, `DTCM_N(2).mem_r[idx]};
      endcase
    end
  endfunction

  task automatic fi_ram_flip(input bit is_itcm, input int copy, input int unsigned addr, input int b);
    int idx;
    idx = is_itcm ? (addr >> 3) : (addr >> 2);
    if (is_itcm) begin
      case (copy)
        0: `ITCM_N(0).mem_r[idx][b] = ~`ITCM_N(0).mem_r[idx][b];
        1: `ITCM_N(1).mem_r[idx][b] = ~`ITCM_N(1).mem_r[idx][b];
        default: `ITCM_N(2).mem_r[idx][b] = ~`ITCM_N(2).mem_r[idx][b];
      endcase
    end else begin
      case (copy)
        0: `DTCM_N(0).mem_r[idx][b] = ~`DTCM_N(0).mem_r[idx][b];
        1: `DTCM_N(1).mem_r[idx][b] = ~`DTCM_N(1).mem_r[idx][b];
        default: `DTCM_N(2).mem_r[idx][b] = ~`DTCM_N(2).mem_r[idx][b];
      endcase
    end
  endtask

  function automatic int fi_mem_idx();
    return (fi_target == FI_T_ITCM) ? (fi_addr >> 3) : (fi_addr >> 2);
  endfunction

  function automatic logic [63:0] fi_mem_word(input int copy);
    return fi_ram_word(fi_target == FI_T_ITCM, copy, fi_addr);
  endfunction

  task automatic fi_mem_flip();
    fi_mem_pre = fi_mem_word(fi_core);
    fi_ram_flip(fi_target == FI_T_ITCM, fi_core, fi_addr, fi_bit);
    fi_mem_post = fi_mem_word(fi_core);
  endtask

  task automatic fi_tcmctl_flip();
    case (fi_reg)
      0: case (fi_core)
           0: begin fi_mem_pre = `FI_TCM_HOLDUP(0); `FI_TCM_HOLDUP(0) = ~`FI_TCM_HOLDUP(0); fi_mem_post = `FI_TCM_HOLDUP(0); end
           1: begin fi_mem_pre = `FI_TCM_HOLDUP(1); `FI_TCM_HOLDUP(1) = ~`FI_TCM_HOLDUP(1); fi_mem_post = `FI_TCM_HOLDUP(1); end
           default: begin fi_mem_pre = `FI_TCM_HOLDUP(2); `FI_TCM_HOLDUP(2) = ~`FI_TCM_HOLDUP(2); fi_mem_post = `FI_TCM_HOLDUP(2); end
         endcase
      1: case (fi_core)
           0: begin fi_mem_pre = `FI_TCM_IRSP(0); `FI_TCM_IRSP(0) = ~`FI_TCM_IRSP(0); fi_mem_post = `FI_TCM_IRSP(0); end
           1: begin fi_mem_pre = `FI_TCM_IRSP(1); `FI_TCM_IRSP(1) = ~`FI_TCM_IRSP(1); fi_mem_post = `FI_TCM_IRSP(1); end
           default: begin fi_mem_pre = `FI_TCM_IRSP(2); `FI_TCM_IRSP(2) = ~`FI_TCM_IRSP(2); fi_mem_post = `FI_TCM_IRSP(2); end
         endcase
      2: case (fi_core)
           0: begin fi_mem_pre = `FI_TCM_DRSP(0); `FI_TCM_DRSP(0) = ~`FI_TCM_DRSP(0); fi_mem_post = `FI_TCM_DRSP(0); end
           1: begin fi_mem_pre = `FI_TCM_DRSP(1); `FI_TCM_DRSP(1) = ~`FI_TCM_DRSP(1); fi_mem_post = `FI_TCM_DRSP(1); end
           default: begin fi_mem_pre = `FI_TCM_DRSP(2); `FI_TCM_DRSP(2) = ~`FI_TCM_DRSP(2); fi_mem_post = `FI_TCM_DRSP(2); end
         endcase
      3: case (fi_core)
           0: begin fi_mem_pre = `FI_TCM_DFIFO(0); `FI_TCM_DFIFO(0) = ~`FI_TCM_DFIFO(0); fi_mem_post = `FI_TCM_DFIFO(0); end
           1: begin fi_mem_pre = `FI_TCM_DFIFO(1); `FI_TCM_DFIFO(1) = ~`FI_TCM_DFIFO(1); fi_mem_post = `FI_TCM_DFIFO(1); end
           default: begin fi_mem_pre = `FI_TCM_DFIFO(2); `FI_TCM_DFIFO(2) = ~`FI_TCM_DFIFO(2); fi_mem_post = `FI_TCM_DFIFO(2); end
         endcase
      default: case (fi_core)
           0: begin fi_mem_pre = `FI_TCM_IFIFO(0); `FI_TCM_IFIFO(0) = ~`FI_TCM_IFIFO(0); fi_mem_post = `FI_TCM_IFIFO(0); end
           1: begin fi_mem_pre = `FI_TCM_IFIFO(1); `FI_TCM_IFIFO(1) = ~`FI_TCM_IFIFO(1); fi_mem_post = `FI_TCM_IFIFO(1); end
           default: begin fi_mem_pre = `FI_TCM_IFIFO(2); `FI_TCM_IFIFO(2) = ~`FI_TCM_IFIFO(2); fi_mem_post = `FI_TCM_IFIFO(2); end
         endcase
    endcase
  endtask

  initial begin : fi_mem2_main
    if ($value$plusargs("FI_MEM2=%s", fi_mem2_s)) begin
      if (fi_mem2_s != "itcm" && fi_mem2_s != "dtcm") $fatal(1, "[FI] bad FI_MEM2=%s (itcm|dtcm)", fi_mem2_s);
      fi_mem2_en = 1'b1;
      fi_mem2_is_itcm = (fi_mem2_s == "itcm");
    end
    if ($value$plusargs("FI_MEM2_COPY=%d", fi_mem2_copy)) ;
    if ($value$plusargs("FI_MEM2_ADDR=%h", fi_mem2_addr)) ;
    if ($value$plusargs("FI_MEM2_BIT=%d",  fi_mem2_bit)) ;
    if ($value$plusargs("FI_MEM2_TIME=%d", fi_mem2_time)) ;
    if ($test$plusargs("FI_SCRUB_TRACE")) fi_scr_trace = 1'b1;
    #1;
    if (!fi_mem2_en) disable fi_mem2_main;
    if (fi_mem2_copy < 0 || fi_mem2_copy > 2) $fatal(1, "[FI] FI_MEM2_COPY must be 0..2");
    $display("[FI] second fault: %s copy%0d offset 0x%0h bit%0d, %0d cycles after the arm event",
             fi_mem2_s, fi_mem2_copy, fi_mem2_addr, fi_mem2_bit, fi_mem2_time);
    @(posedge fi_clk_w iff (fi_hmr_en_wr === 1'b1));
    repeat (fi_mem2_time) @(posedge fi_clk_w);
    @(negedge fi_clk_w);
    fi_mem2_pre = fi_ram_word(fi_mem2_is_itcm, fi_mem2_copy, fi_mem2_addr);
    fi_ram_flip(fi_mem2_is_itcm, fi_mem2_copy, fi_mem2_addr, fi_mem2_bit);
    fi_mem2_post = fi_ram_word(fi_mem2_is_itcm, fi_mem2_copy, fi_mem2_addr);
    fi_mem2_inj_cyc = fi_cyc;
    #0.01;
    fi_mem2_injected = 1'b1;
    $display("[FI] INJECT second fault %s copy%0d offset 0x%0h bit%0d (stored bit flip) at %0t, cycle %0d: 0x%016h -> 0x%016h",
             fi_mem2_s, fi_mem2_copy, fi_mem2_addr, fi_mem2_bit, $realtime, fi_mem2_inj_cyc, fi_mem2_pre, fi_mem2_post);
  end

  always @(posedge fi_clk_w) if (`FI_CTRL.PRESETn === 1'b1) begin : fi_mem_mon
    logic [2:0] iev, dev;
    logic       cev;
    bit         exp_i, exp_d, exp2;
    iev  = `FI_MEM_ITCM_EV;
    dev  = `FI_MEM_DTCM_EV;
    cev  = `FI_MEM_CTRL_EV;
    if ($isunknown({iev, dev, cev})) fi_mem_ev_x++;
    if (cev === 1'b1) fi_memctl_ev++;

    if ($isunknown({`U_CPU.dtcm_resync, `U_CPU.dtcm_hold, `U_CPU.itcm_resync, `U_CPU.itcm_hold})) fi_mem_ev_x++;
    if (`U_CPU.itcm_resync_ev === 1'b1) begin
      fi_resync_n++;
      if (fi_resync_n <= 4)
        $display("[FI] ITCM controller resync #%0d: the three copies reset at %0t, cycle %0d", fi_resync_n, $realtime, fi_cyc);
    end
    if (`U_CPU.dtcm_resync_ev === 1'b1) begin
      fi_resync_n++;
      if (fi_resync_n <= 4)
        $display("[FI] DTCM controller resync #%0d: copies 0b%03b reset at %0t, cycle %0d", fi_resync_n, `U_CPU.dtcm_resync, $realtime, fi_cyc);
    end
    if ((|iev) === 1'b1 || (|dev) === 1'b1 || cev === 1'b1) fi_mem_last_ev_cyc = fi_cyc;
    for (int c = 0; c < 3; c++) begin

      exp_i = fi_en && fi_injected && (c == fi_core) &&
              ((fi_target == FI_T_ITCM) || (fi_target == FI_T_TCMCTL && (fi_reg == 0 || fi_reg == 1 || fi_reg == 4)));
      exp_d = fi_en && fi_injected && (c == fi_core) &&
              ((fi_target == FI_T_DTCM) || (fi_target == FI_T_TCMCTL && (fi_reg == 2 || fi_reg == 3)));
      exp2  = fi_mem2_en && fi_mem2_injected && (c == fi_mem2_copy);
      if (iev[c] === 1'b1) begin
        if (exp_i) begin
          fi_mem_ev_target++;
          if (fi_mem_det_cyc < 0) begin
            fi_mem_det_cyc = fi_cyc;
            $display("[FI] MEMORY ERROR flagged: itcm copy %0d at %0t, cycle %0d", c, $realtime, fi_cyc);
          end
        end else if (exp2 && fi_mem2_is_itcm) begin
          if (fi_mem2_det_cyc < 0) begin
            fi_mem2_det_cyc = fi_cyc;
            $display("[FI] MEMORY ERROR flagged (second fault): itcm copy %0d at %0t, cycle %0d", c, $realtime, fi_cyc);
          end
        end else begin
          fi_mem_ev_other++;
          if (fi_mem_first_other_cyc < 0) begin
            fi_mem_first_other_cyc = fi_cyc;
            $display("[FI] UNEXPECTED memory error event: itcm copy %0d at %0t, cycle %0d", c, $realtime, fi_cyc);
          end
        end
      end
      if (dev[c] === 1'b1) begin
        if (exp_d) begin
          fi_mem_ev_target++;
          if (fi_mem_det_cyc < 0) begin
            fi_mem_det_cyc = fi_cyc;
            $display("[FI] MEMORY ERROR flagged: dtcm copy %0d at %0t, cycle %0d", c, $realtime, fi_cyc);
          end
        end else if (exp2 && !fi_mem2_is_itcm) begin
          if (fi_mem2_det_cyc < 0) begin
            fi_mem2_det_cyc = fi_cyc;
            $display("[FI] MEMORY ERROR flagged (second fault): dtcm copy %0d at %0t, cycle %0d", c, $realtime, fi_cyc);
          end
        end else begin
          fi_mem_ev_other++;
          if (fi_mem_first_other_cyc < 0) begin
            fi_mem_first_other_cyc = fi_cyc;
            $display("[FI] UNEXPECTED memory error event: dtcm copy %0d at %0t, cycle %0d", c, $realtime, fi_cyc);
          end
        end
      end
    end
  end

  `define FI_CMT0 `FI_CORE_P(0).u_e203_exu.u_e203_exu_commit
  int fi_trap_n = 0;
  bit fi_cmt_first_restore = 1'b1;
  always @(posedge fi_clk_w) if (`FI_CTRL.PRESETn === 1'b1 && fi_arm_cyc >= 0) begin : fi_trap_mon
    if (`FI_CMT0.cmt_cause_ena === 1'b1 && fi_trap_n < 12) begin
      fi_trap_n++;
      $display("[FI] TRAP #%0d at cycle %0d: mcause 0x%08h, epc 0x%08h, bad address 0x%08h, instruction 0x%08h",
               fi_trap_n, fi_cyc, `FI_CMT0.cmt_cause, `FI_CMT0.cmt_epc, `FI_CMT0.cmt_badaddr, `FI_CMT0.alu_cmt_i_instr);
    end

    if ($test$plusargs("FI_CMT_TRACE") && fi_injected && (fi_rcv_end_cyc < 0 || fi_cyc < fi_rcv_end_cyc + ($test$plusargs("FI_CMT_LONG") ? 130 : 30))) begin
      if (`FI_CMT0.alu_cmt_i_valid === 1'b1 && `FI_CMT0.alu_cmt_i_ready === 1'b1)
        $display("[FI] commit at cycle %0d: pc 0x%08h instr 0x%08h", fi_cyc, `FI_CMT0.alu_cmt_i_pc, `FI_CMT0.alu_cmt_i_instr);
      if (pw_pc_reload === 1'b1)
        $display("[FI] PC reload at cycle %0d: resume pc 0x%08h (quiet=%0b)", fi_cyc, pw_resume_pc, pw_cores_quiet);
      if (pw_restore_active === 1'b1 && fi_cmt_first_restore) begin
        fi_cmt_first_restore = 1'b0;
        $display("[FI] restore starts at cycle %0d: frozen resume pc 0x%08h; core0 ifu pc 0x%08h, IR valid %0b",
                 fi_cyc, pw_resume_pc, `FI_CORE_P(0).u_e203_ifu.u_e203_ifu_ifetch.ifu_pc_r,
                 `FI_CORE_P(0).u_e203_ifu.u_e203_ifu_ifetch.ir_valid_r);
      end
    end
  end

  `define FI_IFE0 `FI_CORE_P(0).u_e203_ifu.u_e203_ifu_ifetch
  `define FI_IFT0 `FI_CORE_P(0).u_e203_ifu.u_e203_ifu_ift2icb
  bit     fi_ifu_trace_on = 1'b0;
  longint fi_ifu_trace_end = -1;
  always @(posedge fi_clk_w) if ($test$plusargs("FI_IFU_TRACE") && fi_injected) begin : fi_ifu_mon
    if (pw_restore_active === 1'b1 && `FI_SHDW.o_rf_we === 1'b1 && `FI_SHDW.o_rf_waddr == 5'd27) fi_ifu_trace_on = 1'b1;
    if (fi_ifu_trace_on && fi_rcv_end_cyc >= 0 && fi_ifu_trace_end < 0) fi_ifu_trace_end = fi_rcv_end_cyc + 8;
    if (fi_ifu_trace_on && (fi_ifu_trace_end < 0 || fi_cyc <= fi_ifu_trace_end))
      $display("[FI] ifu cyc %0d: flush %0b dly %0b rstreq %0b | req v%0b r%0b pc %08h seq %0b | rsp v%0b r%0b instr %08h rv32 %0b | pc_r %08h out %0b | IR v%0b blk %0b pc %08h %08h | itcm cmd v%0b r%0b a %04h rsp v%0b holdup %0b | biu cmd v%0b rsp v%0b",
               fi_cyc, `FI_IFE0.pipe_flush_req_i, `FI_IFE0.dly_flush_r, `FI_IFE0.ifu_reset_req,
               `FI_IFE0.ifu_req_valid, `FI_IFE0.ifu_req_ready, `FI_IFE0.ifu_req_pc, `FI_IFE0.ifu_req_seq,
               `FI_IFE0.ifu_rsp_valid, `FI_IFE0.ifu_rsp_ready, `FI_IFE0.ifu_rsp_instr, `FI_IFE0.minidec_rv32,
               `FI_IFE0.pc_r, `FI_IFE0.out_flag_r,
               `FI_IFE0.ir_valid_r, `FI_IFE0.hmr_block_r, `FI_IFE0.ifu_pc_r, `FI_IFE0.ifu_ir_r,
               `FI_IFT0.ifu2itcm_icb_cmd_valid, `FI_IFT0.ifu2itcm_icb_cmd_ready, `FI_IFT0.ifu2itcm_icb_cmd_addr,
               `FI_IFT0.ifu2itcm_icb_rsp_valid, `FI_IFT0.ifu2itcm_holdup,
               `FI_IFT0.ifu2biu_icb_cmd_valid, `FI_IFT0.ifu2biu_icb_rsp_valid);
  end

  always @(posedge fi_clk_w) if (`FI_CTRL.PRESETn === 1'b1 && `FI_SCRUB.scrub_en === 1'b1) begin : fi_scr_mon
    case (`FI_SCRUB.state_q)
      2'd0:    fi_scr_idle++;
      2'd1:    fi_scr_req++;
      default: fi_scr_rsp++;
    endcase
    if (`FI_SCRUB.m_rsp_hsk === 1'b1 && `FI_SCRUB.scrub_rsp === 1'b1) fi_scr_reads++;
    if (fi_scr_trace && (fi_cyc % 20000) == 0)
      $display("[FI] scrubber at cycle %0d: next word %0d, reads %0d, cycles idle %0d / request %0d / response %0d, gap counter %0d, passes %0d",
               fi_cyc, `FI_SCRUB.word_q, fi_scr_reads, fi_scr_idle, fi_scr_req, fi_scr_rsp, `FI_SCRUB.gap_q, `FI_CTRL.scrub_cnt_q);
  end

  // HMR/TMR: state campaign evidence; IR upset targets stored instruction bits.
  wire [31:0] fi_ir_w [0:2];
  wire [2:0] fi_ir_live_w;
  for (genvar ic = 0; ic < 3; ic++) begin : g_fi_ir_observe
    assign fi_ir_w[ic] = {`FI_IFETCH(ic).ifu_hi_ir_dfflr.qout_r,
                         `FI_IFETCH(ic).ifu_lo_ir_dfflr.qout_r};
    assign fi_ir_live_w[ic] = `FI_IFETCH(ic).ifu_o_valid;
  end
  function automatic logic [31:0] fi_state_value();
    case (fi_target)
      FI_T_RF: return fi_rf_w[fi_core][fi_reg];
      FI_T_CSR: return fi_reg == 0 ? fi_mscr_w[fi_core] : fi_reg == 1 ? fi_mepc_w[fi_core] : fi_mtvec_w[fi_core];
      FI_T_PC: return fi_pc_w[fi_core];
      FI_T_IR: return fi_ir_w[fi_core];
      default: return 32'bx;
    endcase
  endfunction

  initial begin : fi_main
    #1;
    if (!fi_en) disable fi_main;
    if (fi_time_ns) begin
      #(fi_time_val * 1ns);
    end else begin
      if (fi_arm_s == "reset") @(posedge rst_n);
      else if (fi_arm_s == "bench") @(posedge bench_active);
      else @(posedge fi_clk_w iff (fi_hmr_en_wr === 1'b1));
      fi_arm_cyc = fi_cyc;
      $display("[FI] armed at %0t (cycle %0d, event '%s')", $realtime, fi_cyc, fi_arm_s);
      repeat (fi_time_val) @(posedge fi_clk_w);
    end
    @(negedge fi_clk_w);

    if (fi_target == FI_T_BUS) begin : fi_bus_sync
      int n;
      n = 0;
      while (!fi_bus_live(fi_core) && n < 2000) begin
        @(negedge fi_clk_w);
        n++;
      end
      if (fi_bus_live(fi_core))
        $display("[FI] bus fault synchronised to a valid transfer (+%0d cycles)", n);
      else
        $display("[FI] WARNING bus fault: no valid transfer within 2000 cycles, injecting anyway");
    end
    if (fi_target == FI_T_IR) begin : fi_ir_sync
      int waited;
      waited = 0;
      while (fi_ir_live_w[fi_core] !== 1'b1 && waited < 2000) begin
        @(negedge fi_clk_w);
        waited++;
      end
      if (fi_ir_live_w[fi_core] !== 1'b1) $fatal(1, "[FI] no live pipeline instruction");
    end
    if ($test$plusargs("FI_STATE_AUDIT") && !bench_active)
      $fatal(1, "[FI] state injection outside benchmark region");
    fi_inj_time = $realtime;
    fi_inj_cyc  = fi_cyc;
    case (fi_target)
      FI_T_RF, FI_T_CSR, FI_T_PC, FI_T_IR: -> fi_ev_flop;
      FI_T_ITCM, FI_T_DTCM:       fi_mem_flip();
      FI_T_TCMCTL:                fi_tcmctl_flip();
      default:                    -> fi_ev_net_force;
    endcase
    #0.01;
    fi_injected = 1'b1;
    if ($test$plusargs("FI_STATE_AUDIT")) begin
      $display("[FI-INJECT] target=%s core=%0d reg=%s bit=%0d pre=%08h post=%08h observed=%08h confirmed=%0d bench_active=%0d cycle=%0d ir_live=%0d",
               fi_target_name(fi_target), fi_core, fi_reg_name(), fi_bit,
               fi_pre_val, fi_post_val, fi_state_value(),
               (!$isunknown({fi_pre_val,fi_post_val,fi_state_value()}) && ((fi_pre_val ^ fi_post_val) == fi_mask) && (fi_state_value() === fi_post_val)),
               bench_active, fi_cyc, fi_ir_live_w[fi_core]);
    end
    if (fi_target == FI_T_ITCM || fi_target == FI_T_DTCM)
      $display("[FI] INJECT %s copy%0d %s (word %0d) bit%0d (stored bit flip) at %0t, cycle %0d: 0x%016h -> 0x%016h",
               fi_target_name(fi_target), fi_core, fi_reg_name(), fi_mem_idx(), fi_bit,
               fi_inj_time, fi_inj_cyc, fi_mem_pre, fi_mem_post);
    else if (fi_target == FI_T_TCMCTL)
      $display("[FI] INJECT tcmctl copy%0d %s (controller flip-flop) at %0t, cycle %0d: %0b -> %0b",
               fi_core, fi_reg_name(), fi_inj_time, fi_inj_cyc, fi_mem_pre[0], fi_mem_post[0]);
    else
    $display("[FI] INJECT %s core%0d %s bit%0d (%s) at %0t, cycle %0d: 0x%08h -> 0x%08h",
             fi_target_name(fi_target), fi_core, fi_reg_name(), fi_bit,
             fi_perm ? "permanent" : "transient", fi_inj_time, fi_inj_cyc, fi_pre_val, fi_post_val);
    if (!fi_perm && (fi_target == FI_T_BUS || fi_target == FI_T_PCOUT)) begin
      @(negedge fi_clk_w);
      -> fi_ev_net_release;
      $display("[FI] RELEASE net force at %0t", $realtime);
    end
  end

  for (genvar gc = 0; gc < 3; gc++) begin : g_fi_core

    for (genvar gr = 1; gr < 32; gr++) begin : g_rf
      assign fi_rf_w[gc][gr] = `FI_RFQ(gc, gr);
      always @(fi_ev_flop) if (fi_target == FI_T_RF && fi_core == gc && fi_reg == gr) begin
        fi_pre_val = `FI_RFQ(gc, gr);
        if (fi_perm) begin
          fi_post_val = fi_value_set ? fi_value : (fi_pre_val ^ fi_mask);
          force `FI_RFQ(gc, gr) = fi_post_val;
        end else begin
          `FI_RFQ(gc, gr) = fi_pre_val ^ fi_mask;
          fi_post_val = `FI_RFQ(gc, gr);
        end
      end
    end
    assign fi_rf_w[gc][0]  = 32'h0;
    assign fi_pc_w[gc]     = `FI_PCQ(gc);
    assign fi_mscr_w[gc]   = `FI_CSRP(gc).mscratch_dfflr.qout_r;
    assign fi_mepc_w[gc]   = `FI_CSRP(gc).epc_dfflr.qout_r;
    assign fi_mtvec_w[gc]  = `FI_CSRP(gc).mtvec_dfflr.qout_r;

    always @(fi_ev_flop) if (fi_core == gc && fi_target != FI_T_RF) begin
      if (fi_target == FI_T_PC) begin
        fi_pre_val = `FI_PCQ(gc);
        fi_post_val = (fi_perm && fi_value_set) ? fi_value : (fi_pre_val ^ fi_mask);
        if (fi_perm) force `FI_PCQ(gc) = fi_post_val;
        else         `FI_PCQ(gc) = fi_post_val;
      end else if (fi_target == FI_T_IR) begin
        fi_pre_val = fi_ir_w[gc];
        fi_post_val = fi_pre_val ^ fi_mask;
        if (fi_perm) $fatal(1, "[FI] permanent IR injection is not supported");
        if (fi_bit < 16) `FI_IFETCH(gc).ifu_lo_ir_dfflr.qout_r = fi_post_val[15:0];
        else `FI_IFETCH(gc).ifu_hi_ir_dfflr.qout_r = fi_post_val[31:16];
      end else if (fi_target == FI_T_CSR && fi_reg == 0) begin
        fi_pre_val = `FI_CSRP(gc).mscratch_dfflr.qout_r;
        fi_post_val = (fi_perm && fi_value_set) ? fi_value : (fi_pre_val ^ fi_mask);
        if (fi_perm) force `FI_CSRP(gc).mscratch_dfflr.qout_r = fi_post_val;
        else         `FI_CSRP(gc).mscratch_dfflr.qout_r = fi_post_val;
      end else if (fi_target == FI_T_CSR && fi_reg == 1) begin
        fi_pre_val = `FI_CSRP(gc).epc_dfflr.qout_r;
        fi_post_val = (fi_perm && fi_value_set) ? fi_value : (fi_pre_val ^ fi_mask);
        if (fi_perm) force `FI_CSRP(gc).epc_dfflr.qout_r = fi_post_val;
        else         `FI_CSRP(gc).epc_dfflr.qout_r = fi_post_val;
      end else if (fi_target == FI_T_CSR && fi_reg == 2) begin
        fi_pre_val = `FI_CSRP(gc).mtvec_dfflr.qout_r;
        fi_post_val = (fi_perm && fi_value_set) ? fi_value : (fi_pre_val ^ fi_mask);
        if (fi_perm) force `FI_CSRP(gc).mtvec_dfflr.qout_r = fi_post_val;
        else         `FI_CSRP(gc).mtvec_dfflr.qout_r = fi_post_val;
      end
    end

    always @(fi_ev_net_force) if (fi_core == gc && fi_target == FI_T_PCOUT && fi_perm && fi_value_set) begin
      fi_pre_val  = `FI_CORE_P(gc).inspect_pc;
      fi_post_val = fi_value;
      force `FI_CORE_P(gc).inspect_pc = fi_value;
      fi_perm_pcout_on = 1'b1;
    end

    always @(negedge fi_clk_w) if (fi_perm_pcout_on && fi_core == gc)
      force `FI_CORE_P(gc).inspect_pc = fi_value;

    for (genvar gb = 0; gb < 32; gb++) begin : g_bit
      always @(fi_ev_net_force) if (fi_core == gc && fi_bit == gb && !(fi_target == FI_T_PCOUT && fi_value_set)) begin
        case (fi_target)
          FI_T_BUS: if (fi_reg == 1) begin
              fi_pre_val = `FI_CORE_P(gc).o_core_wbck_wdat;
              fi_post_val = fi_pre_val ^ fi_mask;
              force `FI_CORE_P(gc).o_core_wbck_wdat[gb] = fi_post_val[gb];
            end else begin
              fi_pre_val = `FI_CORE_P(gc).lsu2dtcm_icb_cmd_wdata;
              fi_post_val = fi_pre_val ^ fi_mask;
              force `FI_CORE_P(gc).lsu2dtcm_icb_cmd_wdata[gb] = fi_post_val[gb];
            end
          FI_T_PCOUT: begin
              fi_pre_val = `FI_CORE_P(gc).inspect_pc;
              fi_post_val = fi_pre_val ^ fi_mask;
              force `FI_CORE_P(gc).inspect_pc[gb] = fi_post_val[gb];
            end
          default: ;
        endcase
      end
      always @(fi_ev_net_release) if (fi_core == gc && fi_bit == gb) begin
        case (fi_target)
          FI_T_BUS:   if (fi_reg == 1) release `FI_CORE_P(gc).o_core_wbck_wdat[gb];
                      else             release `FI_CORE_P(gc).lsu2dtcm_icb_cmd_wdata[gb];
          FI_T_PCOUT: release `FI_CORE_P(gc).inspect_pc[gb];
          default: ;
        endcase
      end
    end
  end

  function automatic bit fi_any1(input logic [2:0] v);
    return (v[0] === 1'b1) || (v[1] === 1'b1) || (v[2] === 1'b1);
  endfunction

  int     fi_trace_n = 0;
  longint fi_trace_until = -1;
  initial if ($value$plusargs("FI_TRACE=%d", fi_trace_n)) ;
  always @(posedge fi_clk_w) begin
    if (fi_trace_n > 0 && fi_injected) begin
      if (fi_rcv_w) fi_trace_until = fi_cyc + fi_trace_n;
      if (fi_rcv_w || fi_cyc <= fi_trace_until) begin
        $display("[FI-TRACE] cyc %0d rcv=%b err=%03b HMR_pc_ena=%b HMR_pc=%h | c0 wb %b x%0d=%h cmt %b %h | c1 wb %b x%0d=%h cmt %b %h | c2 wb %b x%0d=%h cmt %b %h | pc_r %h %h %h | rf[FI_REG] %h %h %h",
          fi_cyc, fi_rcv_w, fi_err_w, `U_CPU.HMR_pc_ena, `U_CPU.HMR_pc,
          `FI_CORE_P(0).u_e203_exu.u_e203_exu_regfile.wbck_dest_wen, `FI_CORE_P(0).u_e203_exu.u_e203_exu_regfile.wbck_dest_idx, `FI_CORE_P(0).u_e203_exu.u_e203_exu_regfile.wbck_dest_dat,
          `FI_CORE_P(0).u_e203_exu.u_e203_exu_commit.alu_cmt_i_valid, `FI_CORE_P(0).u_e203_exu.u_e203_exu_commit.alu_cmt_i_pc,
          `FI_CORE_P(1).u_e203_exu.u_e203_exu_regfile.wbck_dest_wen, `FI_CORE_P(1).u_e203_exu.u_e203_exu_regfile.wbck_dest_idx, `FI_CORE_P(1).u_e203_exu.u_e203_exu_regfile.wbck_dest_dat,
          `FI_CORE_P(1).u_e203_exu.u_e203_exu_commit.alu_cmt_i_valid, `FI_CORE_P(1).u_e203_exu.u_e203_exu_commit.alu_cmt_i_pc,
          `FI_CORE_P(2).u_e203_exu.u_e203_exu_regfile.wbck_dest_wen, `FI_CORE_P(2).u_e203_exu.u_e203_exu_regfile.wbck_dest_idx, `FI_CORE_P(2).u_e203_exu.u_e203_exu_regfile.wbck_dest_dat,
          `FI_CORE_P(2).u_e203_exu.u_e203_exu_commit.alu_cmt_i_valid, `FI_CORE_P(2).u_e203_exu.u_e203_exu_commit.alu_cmt_i_pc,
          fi_pc_w[0], fi_pc_w[1], fi_pc_w[2], fi_rf_w[0][fi_reg & 31], fi_rf_w[1][fi_reg & 31], fi_rf_w[2][fi_reg & 31]);
      end
    end
  end

  int fi_rf_clk_edges [0:2] = '{0, 0, 0};
  int fi_csr_clk_edges[0:2] = '{0, 0, 0};
  for (genvar gk = 0; gk < 3; gk++) begin : g_clkmon
    always @(posedge `FI_CORE_P(gk).u_e203_exu.u_e203_exu_regfile.clk) if (fi_rcv_w === 1'b1) fi_rf_clk_edges[gk]++;
    always @(posedge `FI_CSRP(gk).clk) if (fi_rcv_w === 1'b1) fi_csr_clk_edges[gk]++;
  end

  logic [2:0] fi_err_q = 3'b0;
  logic       fi_rcv_q = 1'b0;
  always @(posedge fi_clk_w or negedge rst_n) begin
    if (!rst_n) begin
      fi_cyc   = 0;
      fi_err_q <= 3'b0;
      fi_rcv_q <= 1'b0;
    end else begin
      fi_cyc = fi_cyc + 1;
      if (fi_clk_last > 0) fi_clk_period = $realtime - fi_clk_last;
      fi_clk_last = $realtime;
      fi_err_q <= fi_err_w;
      fi_rcv_q <= fi_rcv_w;
      if (fi_rcv_w === 1'b1) fi_rcv_cycles++;

      if ($isunknown(fi_err_w) && (`FI_CTRL.PRESETn === 1'b1)) begin
        if (fi_cores_identical) fi_x_same_cycles++;
        else begin
          fi_x_late_cycles++;
          if (fi_x_ctrl_first < 0) fi_x_ctrl_first = fi_cyc;
          if (fi_x_late_cycles <= 12)
            $display("[FI] X-ERR cycle %0d error_o=%03b (cores NOT identical) groups: %s", fi_cyc, fi_err_w, fi_grp_str());
        end
      end
      if ($isunknown(fi_err_w) && fi_first_x_cyc < 0) begin
        fi_first_x_cyc = fi_cyc;
        $display("[FI] WARNING voter error_o has X/Z (0b%03b) first at %0t, cycle %0d; groups: %s",
                 fi_err_w, $realtime, fi_cyc, fi_grp_str());
      end
      if (fi_any1(fi_err_w)) begin
        fi_err_cycles++;
        fi_last_err_cyc = fi_cyc;
      end
      if (fi_any1(fi_err_w) && !fi_any1(fi_err_q)) begin
        fi_err_events++;
        if (!fi_injected) fi_err_pre++;
        if (fi_evt_prints < 20) begin
          fi_evt_prints++;
          $display("[FI] voter error 0x%0h at %0t (cycle %0d)%s", fi_err_w, $realtime, fi_cyc,
                   fi_injected ? "" : " (BEFORE injection)");
        end
      end
      if (fi_injected && fi_det_cyc < 0 && fi_any1(fi_err_w)) begin
        fi_det_cyc  = fi_cyc;
        fi_det_time = $realtime;
        $display("[FI] DETECT voter error_o=0b%03b at %0t, cycle %0d (+%0d cycles after injection)",
                 fi_err_w, $realtime, fi_cyc, fi_cyc - fi_inj_cyc);
      end
      if (fi_rcv_w && !fi_rcv_q) begin
        fi_rcv_starts++;
        if (fi_injected && fi_rcv_start_cyc < 0) begin
          fi_rcv_start_cyc  = fi_cyc;
          fi_rcv_start_time = $realtime;
        end
        if (fi_evt_prints < 40) begin
          fi_evt_prints++;
          $display("[FI] RECOVERY START (recover_en 0->1) #%0d at %0t, cycle %0d", fi_rcv_starts, $realtime, fi_cyc);
        end
      end
      if (!fi_rcv_w && fi_rcv_q) begin
        fi_rcv_falls++;
        if (fi_injected && fi_rcv_start_cyc >= 0 && fi_rcv_end_cyc < 0) begin
          fi_rcv_end_cyc  = fi_cyc;
          fi_rcv_end_time = $realtime;
        end
        if (fi_evt_prints < 40) begin
          fi_evt_prints++;
          $display("[FI] RECOVERY END   (recover_en 1->0) #%0d at %0t, cycle %0d", fi_rcv_falls, $realtime, fi_cyc);
        end
      end
      if (fi_done_w) begin
        fi_rcv_dones++;
        if (fi_injected && fi_rcv_start_cyc >= 0 && fi_rcv_done_cyc < 0) fi_rcv_done_cyc = fi_cyc;
        if (fi_evt_prints < 40) begin
          fi_evt_prints++;
          $display("[FI] RECOVERY DONE  (o_recover_done)   #%0d at %0t, cycle %0d", fi_rcv_dones, $realtime, fi_cyc);
        end
      end
    end
  end

  bit fi_verdict_q = 1'b1;
  task automatic fi_final_check(input bit x3_ok, output bit ok, input bit timed_out = 1'b0);
    bit agree_all, agree_others, err_clear, err_x, detected, rcv_ok;
    int ndiff, ndiff_o, c, r, ref_c, ref_o, exp_rcv;
    string reason;
    logic [31:0] fw_status, fw_errcnt, fw_rcvcnt;
    longint rcv_lat, det_lat, end_cyc;
    if (fi_report_done) begin
      ok = fi_verdict_q;
      $display("[FI] fi_final_check called again: returning latched verdict %s", ok ? "PASS" : "FAIL");
      return;
    end
    ok = 1'b1;
    fi_report_done = 1'b1;
    if ($test$plusargs("MC_OBSERVE")) mc_final_report();
    fw_status = fi_rf_w[0][24];
    fw_errcnt = fi_rf_w[0][25];
    fw_rcvcnt = fi_rf_w[0][26];

    ndiff = 0; ndiff_o = 0;
    ref_o = (fi_core == 0) ? 1 : 0;
    for (c = 1; c < 3; c++) begin
      for (r = 1; r < 32; r++) if (fi_rf_w[c][r] !== fi_rf_w[0][r]) begin
        ndiff++;
        if (ndiff <= 8) $display("[FI] MISMATCH x%0d: core0=0x%08h core%0d=0x%08h", r, fi_rf_w[0][r], c, fi_rf_w[c][r]);
      end
      if (fi_pc_w[c]    !== fi_pc_w[0])    begin ndiff++; $display("[FI] MISMATCH pc_r: core0=0x%08h core%0d=0x%08h", fi_pc_w[0], c, fi_pc_w[c]); end
      if (fi_mscr_w[c]  !== fi_mscr_w[0])  begin ndiff++; $display("[FI] MISMATCH mscratch: core0=0x%08h core%0d=0x%08h", fi_mscr_w[0], c, fi_mscr_w[c]); end
      if (fi_mepc_w[c]  !== fi_mepc_w[0])  begin ndiff++; $display("[FI] MISMATCH mepc: core0=0x%08h core%0d=0x%08h", fi_mepc_w[0], c, fi_mepc_w[c]); end
      if (fi_mtvec_w[c] !== fi_mtvec_w[0]) begin ndiff++; $display("[FI] MISMATCH mtvec: core0=0x%08h core%0d=0x%08h", fi_mtvec_w[0], c, fi_mtvec_w[c]); end
    end

    for (c = 0; c < 3; c++) if (c != fi_core && c != ref_o) begin
      for (r = 1; r < 32; r++) if (fi_rf_w[c][r] !== fi_rf_w[ref_o][r]) ndiff_o++;
      if (fi_pc_w[c] !== fi_pc_w[ref_o]) ndiff_o++;
      if (fi_mscr_w[c] !== fi_mscr_w[ref_o]) ndiff_o++;
      if (fi_mepc_w[c] !== fi_mepc_w[ref_o]) ndiff_o++;
      if (fi_mtvec_w[c] !== fi_mtvec_w[ref_o]) ndiff_o++;
    end
    agree_all    = (ndiff == 0);
    agree_others = (ndiff_o == 0);

    err_x        = $isunknown(fi_err_w);
    err_clear    = 1'b1;
    for (c = 0; c < 3; c++)
      if (fi_err_w[c] === 1'b1 && !(fi_expect == FI_E_MASKED && c == fi_core)) err_clear = 1'b0;

    exp_rcv      = !fi_en ? 0 : (fi_expect == FI_E_RECOVER) ? 1 : (fi_expect == FI_E_MASKED) ? 0 : -1;
    detected     = (fi_det_cyc >= 0);
    end_cyc      = FI_HAVE_DONE ? fi_rcv_done_cyc : fi_rcv_end_cyc;
    rcv_ok       = (fi_rcv_start_cyc >= 0) && (end_cyc >= 0) && (fi_rcv_end_cyc >= 0);
    rcv_lat      = (fi_rcv_start_cyc >= 0 && end_cyc >= 0) ? end_cyc - fi_rcv_start_cyc : -1;
    det_lat      = detected ? fi_det_cyc - fi_inj_cyc : -1;

    if ($test$plusargs("FI_STATE_AUDIT") && fi_target == FI_T_CSR)
      $display("[FI-CSR] reg=%s c0=%08h c1=%08h c2=%08h", fi_reg_name(),
               fi_reg == 0 ? fi_mscr_w[0] : fi_reg == 1 ? fi_mepc_w[0] : fi_mtvec_w[0],
               fi_reg == 0 ? fi_mscr_w[1] : fi_reg == 1 ? fi_mepc_w[1] : fi_mtvec_w[1],
               fi_reg == 0 ? fi_mscr_w[2] : fi_reg == 1 ? fi_mepc_w[2] : fi_mtvec_w[2]);
    reason = "";
    if (!x3_ok) begin ok = 1'b0; reason = {reason, "x3!=1;"}; end
    if (timed_out) begin ok = 1'b0; reason = {reason, "timeout;"}; end

    if (fi_x_late_cycles > 0) begin ok = 1'b0; reason = {reason, $sformatf("voter_error_x_%0d_cycles_first_cyc_%0d;", fi_x_late_cycles, fi_x_ctrl_first)}; end
    if (fi_en) begin
      if (!fi_injected) begin ok = 1'b0; reason = {reason, "not_injected;"}; end
      case (fi_expect)
        FI_E_RECOVER: begin
          if (!detected)  begin ok = 1'b0; reason = {reason, "not_detected;"}; end
          if (fi_rcv_start_cyc < 0) begin ok = 1'b0; reason = {reason, "no_recovery_start;"}; end
          else if (!rcv_ok) begin ok = 1'b0; reason = {reason, "recovery_not_completed;"}; end
          if (fi_rcv_starts != exp_rcv) begin ok = 1'b0; reason = {reason, $sformatf("recoveries_%0d_expected_%0d;", fi_rcv_starts, exp_rcv)}; end
          if (!agree_all) begin ok = 1'b0; reason = {reason, "cores_disagree;"}; end
          if (!err_clear) begin ok = 1'b0; reason = {reason, "voter_error_at_end;"}; end
        end
        FI_E_MASKED: begin
          if (fi_rcv_starts != 0) begin ok = 1'b0; reason = {reason, "recovery_started_on_masked_core;"}; end
          if (!agree_others) begin ok = 1'b0; reason = {reason, "unmasked_cores_disagree;"}; end
          if (!err_clear) begin ok = 1'b0; reason = {reason, "unmasked_voter_error_at_end;"}; end
        end
        FI_E_PERM: begin

          if (!detected) begin ok = 1'b0; reason = {reason, "not_detected;"}; end
          if (fi_rcv_starts != FI_RETRY_LIMIT) begin ok = 1'b0; reason = {reason, $sformatf("recoveries_%0d_expected_%0d;", fi_rcv_starts, FI_RETRY_LIMIT)}; end
          if (`FI_CTRL.hmr_error_mask_q[fi_core] !== 1'b1) begin ok = 1'b0; reason = {reason, "faulty_core_not_masked;"}; end
          if (`FI_CTRL.perm_q[fi_core] !== 1'b1) begin ok = 1'b0; reason = {reason, "perm_flag_not_set;"}; end
          if (!agree_others) begin ok = 1'b0; reason = {reason, "healthy_cores_disagree;"}; end
        end
        FI_E_MEM, FI_E_MEMDET: begin

          if (fi_mem_det_cyc < 0) begin ok = 1'b0; reason = {reason, "memory_error_not_flagged;"}; end
          if (fi_rcv_starts != 0) begin ok = 1'b0; reason = {reason, $sformatf("recoveries_%0d_expected_0;", fi_rcv_starts)}; end
          if (!agree_all) begin ok = 1'b0; reason = {reason, "cores_disagree;"}; end
          if (!err_clear) begin ok = 1'b0; reason = {reason, "voter_error_at_end;"}; end
          if (fi_expect == FI_E_MEM) begin
            if (!((fi_mem_word(0) === fi_mem_word(1)) && (fi_mem_word(0) === fi_mem_word(2)))) begin
              ok = 1'b0; reason = {reason, "memory_word_not_repaired;"};
            end else if (fi_mem_word(fi_core) !== fi_mem_pre) begin

              $display("[FI] note: the word is equal in the three copies but differs from its value before the injection (0x%016h -> 0x%016h)",
                       fi_mem_pre, fi_mem_word(fi_core));
            end
          end
        end
        FI_E_MEMCTL: begin

          if (fi_memctl_ev == 0) begin ok = 1'b0; reason = {reason, "controller_mismatch_not_flagged;"}; end
          if (fi_mem_det_cyc < 0) begin ok = 1'b0; reason = {reason, "upset_copy_not_flagged;"}; end
          if (fi_rcv_starts != 0) begin ok = 1'b0; reason = {reason, $sformatf("recoveries_%0d_expected_0;", fi_rcv_starts)}; end
          if (!agree_all) begin ok = 1'b0; reason = {reason, "cores_disagree;"}; end
          if (!err_clear) begin ok = 1'b0; reason = {reason, "voter_error_at_end;"}; end

          if (fi_mem_last_ev_cyc >= 0 && (fi_cyc - fi_mem_last_ev_cyc) < 1000) begin
            ok = 1'b0; reason = {reason, $sformatf("memory_error_events_until_cycle_%0d;", fi_mem_last_ev_cyc)};
          end
        end
        default: ;
      endcase

      if (fi_mem2_en) begin
        if (!fi_mem2_injected) begin ok = 1'b0; reason = {reason, "second_fault_not_injected;"}; end
        else if (fi_mem2_det_cyc < 0) begin ok = 1'b0; reason = {reason, "second_fault_not_flagged;"}; end
      end

      if (fi_check_cnt) begin
        if (exp_rcv >= 0) begin
          if (fw_rcvcnt !== exp_rcv) begin ok = 1'b0; reason = {reason, $sformatf("fw_rcv_cnt_%0d_expected_%0d;", fw_rcvcnt, exp_rcv)}; end
        end else if (FI_HAVE_DONE) begin
          if (fw_rcvcnt !== fi_rcv_dones) begin ok = 1'b0; reason = {reason, $sformatf("fw_rcv_cnt_%0d_vs_done_pulses_%0d;", fw_rcvcnt, fi_rcv_dones)}; end
        end else begin
          ok = 1'b0; reason = {reason, "fw_rcv_cnt_uncheckable;"};
        end
      end
    end

    fi_memdiff_i = 0; fi_memdiff_d = 0;
    for (int k = 0; k < `E203_ITCM_RAM_DP; k++)
      if ((`ITCM_N(0).mem_r[k] !== `ITCM_N(1).mem_r[k]) || (`ITCM_N(0).mem_r[k] !== `ITCM_N(2).mem_r[k])) fi_memdiff_i++;
    for (int k = 0; k < `E203_DTCM_RAM_DP; k++)
      if ((`DTCM_N(0).mem_r[k] !== `DTCM_N(1).mem_r[k]) || (`DTCM_N(0).mem_r[k] !== `DTCM_N(2).mem_r[k])) fi_memdiff_d++;
    if ((fi_memdiff_i + fi_memdiff_d) > 0 && !(fi_en && fi_expect == FI_E_MEMDET)) begin
      ok = 1'b0; reason = {reason, $sformatf("memory_copies_differ_itcm_%0d_dtcm_%0d_words;", fi_memdiff_i, fi_memdiff_d)};
    end

    if (fi_mem_ev_other > 0) begin ok = 1'b0; reason = {reason, $sformatf("unexpected_memory_error_%0d_cycles_first_cyc_%0d;", fi_mem_ev_other, fi_mem_first_other_cyc)}; end
    if (fi_mem_ev_x > 0)     begin ok = 1'b0; reason = {reason, $sformatf("memory_error_x_%0d_cycles;", fi_mem_ev_x)}; end

    if (fi_resync_n > 0 && !(fi_en && fi_target == FI_T_TCMCTL)) begin
      ok = 1'b0; reason = {reason, $sformatf("unexpected_memory_controller_resync_%0d;", fi_resync_n)};
    end
    if (reason == "") reason = "-";
    fi_verdict_q = ok;

    $display("[FI] ========================= fault-injection report =========================");
    $display("[FI] TEST=%s SEED=%0d", fi_test_name, tb_seed);
    if (!fi_en) $display("[FI] fault injection disabled");
    else begin
      $display("[FI] fault     : %s core%0d %s bit%0d %s, expect=%s", fi_target_name(fi_target), fi_core,
               fi_reg_name(), fi_bit, fi_perm ? "permanent" : "transient", fi_expect_name(fi_expect));
      $display("[FI] clock     : FI_CLK period %0.3f ns (cycle counts below are FI_CLK cycles since reset)", fi_clk_period);
      $display("[FI] injected  : %0s at %0t, cycle %0d (arm cycle %0d)", fi_injected ? "yes" : "NO", fi_inj_time, fi_inj_cyc, fi_arm_cyc);
      $display("[FI] detection : %0s cycle %0d, latency %0d cycles", detected ? "yes" : "NO", fi_det_cyc, det_lat);
      $display("[FI] recovery  : first start cycle %0d, done pulse cycle %0d, recover_en fall cycle %0d",
               fi_rcv_start_cyc, fi_rcv_done_cyc, fi_rcv_end_cyc);
      $display("[FI] recovery  : latency %0d cycles (start -> %s)", rcv_lat, FI_HAVE_DONE ? "done pulse" : "recover_en fall");
      $display("[FI] counts    : error events %0d (before injection %0d), error cycles %0d, last error cycle %0d",
               fi_err_events, fi_err_pre, fi_err_cycles, fi_last_err_cyc);
      $display("[FI] counts    : recover_en rises %0d (expected from schedule: %0d, -1 = not predicted), falls %0d, done pulses %0d", fi_rcv_starts, exp_rcv, fi_rcv_falls, fi_rcv_dones);
      $display("[FI] clocks    : regfile clk edges while recover_en=1: core0 %0d core1 %0d core2 %0d; csr clk edges: %0d %0d %0d (recover_en high for %0d FI_CLK cycles in total)",
               fi_rf_clk_edges[0], fi_rf_clk_edges[1], fi_rf_clk_edges[2], fi_csr_clk_edges[0], fi_csr_clk_edges[1], fi_csr_clk_edges[2], fi_rcv_cycles);
    end
    $display("[FI] end state : cores agree=%0d (diffs %0d), non-target cores agree=%0d, error_o now=0b%03b",
             agree_all, ndiff, agree_others, fi_err_w);
    $display("[FI] end state : voter groups with error/X now: %s (first X on error_o at cycle %0d)",
             fi_grp_str(), fi_first_x_cyc);
    $display("[FI] X on error_o (controller out of reset): %0d cycles with the cores NOT identical (failure), %0d cycles with identical cores (simulation X-pessimism)",
             fi_x_late_cycles, fi_x_same_cycles);
`ifndef FI_NO_GROUP_PROBES
    $display("[FI] end state : csr voter inputs core0=%h core1=%h core2=%h",
             `FI_VL.csr_sig_0, `FI_VL.csr_sig_1, `FI_VL.csr_sig_2);
`endif
    $display("[FI] memories  : error cycles on the injected copy %0d (first at cycle %0d), elsewhere %0d, with X %0d",
             fi_mem_ev_target, fi_mem_det_cyc, fi_mem_ev_other, fi_mem_ev_x);
    $display("[FI] memories  : HMR_MEM_STATUS itcm_err=0b%03b dtcm_err=0b%03b ctrl_err=%0b scrub_hit=%0b, HMR_MEM_ERR_CNT=%0d, HMR_SCRUB_CNT=%0d, itcm_err_addr=0x%04h dtcm_err_addr=0x%04h",
             `FI_CTRL.itcm_err_q, `FI_CTRL.dtcm_err_q, `FI_CTRL.tcm_ctrl_err_q, `FI_CTRL.scrub_hit_q,
             `FI_CTRL.mem_err_cnt_q, `FI_CTRL.scrub_cnt_q, `FI_CTRL.itcm_err_addr_q, `FI_CTRL.dtcm_err_addr_q);
    $display("[FI] memories  : words that differ between the three copies at the end: itcm %0d, dtcm %0d",
             fi_memdiff_i, fi_memdiff_d);
    $display("[FI] memories  : controller-mismatch cycles %0d, controller resyncs %0d, last memory error event at cycle %0d (test end at cycle %0d)",
             fi_memctl_ev, fi_resync_n, fi_mem_last_ev_cyc, fi_cyc);
    if (fi_mem2_en)
      $display("[FI] memories  : second fault %s copy%0d offset 0x%0h bit%0d: injected cycle %0d, flagged cycle %0d, word now 0x%016h / 0x%016h / 0x%016h",
               fi_mem2_s, fi_mem2_copy, fi_mem2_addr, fi_mem2_bit, fi_mem2_inj_cyc, fi_mem2_det_cyc,
               fi_ram_word(fi_mem2_is_itcm, 0, fi_mem2_addr), fi_ram_word(fi_mem2_is_itcm, 1, fi_mem2_addr),
               fi_ram_word(fi_mem2_is_itcm, 2, fi_mem2_addr));
    if (fi_scr_reads > 0)
      $display("[FI] scrubber  : %0d reads; cycles while enabled: idle %0d, waiting for the command to be accepted %0d, waiting for the response %0d; %0d cycles per read",
               fi_scr_reads, fi_scr_idle, fi_scr_req, fi_scr_rsp, (fi_scr_idle + fi_scr_req + fi_scr_rsp) / fi_scr_reads);
    if (fi_en && (fi_target == FI_T_ITCM || fi_target == FI_T_DTCM))
      $display("[FI] memories  : injected word now copy0=0x%016h copy1=0x%016h copy2=0x%016h (before the injection 0x%016h)",
               fi_mem_word(0), fi_mem_word(1), fi_mem_word(2), fi_mem_pre);
    $display("[FI] x3       : core0=%0d core1=%0d core2=%0d", fi_rf_w[0][3], fi_rf_w[1][3], fi_rf_w[2][3]);
    $display("[FI] firmware  : HMR_STATUS=0x%08h HMR_ERR_CNT=%0d HMR_RCV_CNT=%0d (core0 s8/s9/s10; only valid for fi-p-* firmware)",
             fw_status, fw_errcnt, fw_rcvcnt);
    $display("[FI-RESULT] test=%s seed=%0d target=%s core=%0d reg=%s bit=%0d mode=%s expect=%s inj_cyc=%0d det_cyc=%0d det_lat=%0d rcv_start=%0d rcv_done=%0d rcv_fall=%0d rcv_lat=%0d rcv_count=%0d exp_rcv=%0d err_events=%0d err_pre=%0d agree=%0d err_x=%0d x3=%0d fw_status=0x%0h fw_errcnt=%0d fw_rcvcnt=%0d verdict=%s reason=%s",
             fi_test_name, tb_seed, fi_target_name(fi_target), fi_core, fi_reg_name(), fi_bit,
             fi_perm ? "permanent" : "transient", fi_expect_name(fi_expect), fi_inj_cyc, fi_det_cyc, det_lat,
             fi_rcv_start_cyc, fi_rcv_done_cyc, fi_rcv_end_cyc, rcv_lat, fi_rcv_starts, exp_rcv, fi_err_events, fi_err_pre,
             agree_all, err_x, fi_rf_w[0][3], fw_status, fw_errcnt, fw_rcvcnt, ok ? "PASS" : "FAIL", reason);
    $display("[FI] =========================================================================");
  endtask

  initial begin : fi_watchdog
    bit ok;
    #2;
    if (tb_timeout_ns <= 0) disable fi_watchdog;
    #(tb_timeout_ns * 1ns);
    $display("[FI] TIMEOUT at %0t (+TB_TIMEOUT_NS=%0d), pc_write_to_host_cnt=%0d", $realtime, tb_timeout_ns, pc_write_to_host_cnt);
    fi_final_check(x3 == 1, ok, 1'b1);
    $display("~~~~~~~~~~~~~~~~ TEST_FAIL ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~ (timeout)");
    #10 $finish;
  end

`endif
