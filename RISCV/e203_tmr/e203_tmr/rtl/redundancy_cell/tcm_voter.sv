// Majority voter and comparator of the three ITCM/DTCM copies, with controller-copy resync.

`default_nettype none

module tcm_voter #(
  parameter int IAW = 16,
  parameter int IDW = 64,
  parameter int DAW = 16,
  parameter bit ITCM_RESYNC_EN = 1'b1
)(
  // HMR/TMR: report corrected DTCM reads even when voting sees equal data.
  input  wire logic [2:0]         dtcm_ecc_single,
  input  wire logic [2:0]         dtcm_ecc_double,
  input  wire logic               clk,
  input  wire logic               rst_n,

  input  wire logic               ifu2itcm_cmd_valid,
  input  wire logic [IAW-1:0]     ifu2itcm_cmd_addr,
  input  wire logic               ifu2itcm_rsp_ready,
  input  wire logic               lsu2itcm_cmd_valid,
  input  wire logic [IAW-1:0]     lsu2itcm_cmd_addr,
  input  wire logic               lsu2itcm_cmd_read,
  input  wire logic               lsu2itcm_rsp_ready,
  input  wire logic               ext2itcm_cmd_valid,
  input  wire logic [IAW-1:0]     ext2itcm_cmd_addr,
  input  wire logic               ext2itcm_cmd_read,
  input  wire logic               ext2itcm_rsp_ready,
  input  wire logic               lsu2dtcm_cmd_valid,
  input  wire logic [DAW-1:0]     lsu2dtcm_cmd_addr,
  input  wire logic               lsu2dtcm_cmd_read,
  input  wire logic               lsu2dtcm_rsp_ready,
  input  wire logic               ext2dtcm_cmd_valid,
  input  wire logic [DAW-1:0]     ext2dtcm_cmd_addr,
  input  wire logic               ext2dtcm_cmd_read,
  input  wire logic               ext2dtcm_rsp_ready,

  input  wire logic [2:0]         c_ifu2itcm_cmd_ready,
  input  wire logic [2:0]         c_ifu2itcm_rsp_valid,
  input  wire logic [2:0]         c_ifu2itcm_rsp_err,
  input  wire logic [3*IDW-1:0]   c_ifu2itcm_rsp_rdata,
  input  wire logic [2:0]         c_ifu2itcm_holdup,
  input  wire logic [2:0]         c_lsu2itcm_cmd_ready,
  input  wire logic [2:0]         c_lsu2itcm_rsp_valid,
  input  wire logic [2:0]         c_lsu2itcm_rsp_err,
  input  wire logic [3*32-1:0]    c_lsu2itcm_rsp_rdata,
  input  wire logic [2:0]         c_ext2itcm_cmd_ready,
  input  wire logic [2:0]         c_ext2itcm_rsp_valid,
  input  wire logic [2:0]         c_ext2itcm_rsp_err,
  input  wire logic [3*32-1:0]    c_ext2itcm_rsp_rdata,
  input  wire logic [2:0]         c_itcm_active,

  input  wire logic [2:0]         c_lsu2dtcm_cmd_ready,
  input  wire logic [2:0]         c_lsu2dtcm_rsp_valid,
  input  wire logic [2:0]         c_lsu2dtcm_rsp_err,
  input  wire logic [3*32-1:0]    c_lsu2dtcm_rsp_rdata,
  input  wire logic [2:0]         c_ext2dtcm_cmd_ready,
  input  wire logic [2:0]         c_ext2dtcm_rsp_valid,
  input  wire logic [2:0]         c_ext2dtcm_rsp_err,
  input  wire logic [3*32-1:0]    c_ext2dtcm_rsp_rdata,
  input  wire logic [2:0]         c_dtcm_active,

  output logic                    ifu2itcm_cmd_ready,
  output logic                    ifu2itcm_rsp_valid,
  output logic                    ifu2itcm_rsp_err,
  output logic [IDW-1:0]          ifu2itcm_rsp_rdata,
  output logic                    ifu2itcm_holdup,
  output logic                    lsu2itcm_cmd_ready,
  output logic                    lsu2itcm_rsp_valid,
  output logic                    lsu2itcm_rsp_err,
  output logic [31:0]             lsu2itcm_rsp_rdata,
  output logic                    ext2itcm_cmd_ready,
  output logic                    ext2itcm_rsp_valid,
  output logic                    ext2itcm_rsp_err,
  output logic [31:0]             ext2itcm_rsp_rdata,
  output logic                    itcm_active,
  output logic                    lsu2dtcm_cmd_ready,
  output logic                    lsu2dtcm_rsp_valid,
  output logic                    lsu2dtcm_rsp_err,
  output logic [31:0]             lsu2dtcm_rsp_rdata,
  output logic                    ext2dtcm_cmd_ready,
  output logic                    ext2dtcm_rsp_valid,
  output logic                    ext2dtcm_rsp_err,
  output logic [31:0]             ext2dtcm_rsp_rdata,
  output logic                    dtcm_active,

  input  wire logic               scrub_rsp,
  output logic [2:0]              itcm_err_ev,
  output logic [2:0]              dtcm_err_ev,
  output logic                    tcm_ctrl_err_ev,
  output logic                    itcm_scrub_hit,
  output logic [IAW-1:0]          itcm_err_addr,
  output logic [DAW-1:0]          dtcm_err_addr,

  output logic [2:0]              dtcm_resync,
  output logic                    dtcm_hold,
  output logic                    dtcm_resync_ev,

  output logic                    itcm_resync,
  output logic                    itcm_hold,
  output logic                    itcm_resync_ev
);

  `define TCM_MAJ(v, W) ((v[0*(W) +: (W)] & v[1*(W) +: (W)]) | (v[0*(W) +: (W)] & v[2*(W) +: (W)]) | (v[1*(W) +: (W)] & v[2*(W) +: (W)]))

  logic ifu2itcm_cmd_ready_raw, lsu2itcm_cmd_ready_raw, ext2itcm_cmd_ready_raw, itcm_active_raw;
  assign ifu2itcm_cmd_ready_raw = `TCM_MAJ(c_ifu2itcm_cmd_ready, 1);
  assign ifu2itcm_cmd_ready = ifu2itcm_cmd_ready_raw & ~itcm_hold;
  assign ifu2itcm_rsp_valid = `TCM_MAJ(c_ifu2itcm_rsp_valid, 1);
  assign ifu2itcm_rsp_err   = `TCM_MAJ(c_ifu2itcm_rsp_err,   1);
  assign ifu2itcm_rsp_rdata = `TCM_MAJ(c_ifu2itcm_rsp_rdata, IDW);
  assign ifu2itcm_holdup    = `TCM_MAJ(c_ifu2itcm_holdup,    1);
  assign lsu2itcm_cmd_ready_raw = `TCM_MAJ(c_lsu2itcm_cmd_ready, 1);
  assign lsu2itcm_cmd_ready = lsu2itcm_cmd_ready_raw & ~itcm_hold;
  assign lsu2itcm_rsp_valid = `TCM_MAJ(c_lsu2itcm_rsp_valid, 1);
  assign lsu2itcm_rsp_err   = `TCM_MAJ(c_lsu2itcm_rsp_err,   1);
  assign lsu2itcm_rsp_rdata = `TCM_MAJ(c_lsu2itcm_rsp_rdata, 32);
  assign ext2itcm_cmd_ready_raw = `TCM_MAJ(c_ext2itcm_cmd_ready, 1);
  assign ext2itcm_cmd_ready = ext2itcm_cmd_ready_raw & ~itcm_hold;
  assign ext2itcm_rsp_valid = `TCM_MAJ(c_ext2itcm_rsp_valid, 1);
  assign ext2itcm_rsp_err   = `TCM_MAJ(c_ext2itcm_rsp_err,   1);
  assign ext2itcm_rsp_rdata = `TCM_MAJ(c_ext2itcm_rsp_rdata, 32);
  assign itcm_active_raw    = `TCM_MAJ(c_itcm_active,        1);
  assign itcm_active        = itcm_active_raw | itcm_hold;
  logic lsu2dtcm_cmd_ready_raw, ext2dtcm_cmd_ready_raw, dtcm_active_raw;
  assign lsu2dtcm_cmd_ready_raw = `TCM_MAJ(c_lsu2dtcm_cmd_ready, 1);
  assign lsu2dtcm_cmd_ready = lsu2dtcm_cmd_ready_raw & ~dtcm_hold;
  assign lsu2dtcm_rsp_valid = `TCM_MAJ(c_lsu2dtcm_rsp_valid, 1);
  assign lsu2dtcm_rsp_err   = `TCM_MAJ(c_lsu2dtcm_rsp_err,   1);
  assign lsu2dtcm_rsp_rdata = `TCM_MAJ(c_lsu2dtcm_rsp_rdata, 32);
  assign ext2dtcm_cmd_ready_raw = `TCM_MAJ(c_ext2dtcm_cmd_ready, 1);
  assign ext2dtcm_cmd_ready = ext2dtcm_cmd_ready_raw & ~dtcm_hold;
  assign ext2dtcm_rsp_valid = `TCM_MAJ(c_ext2dtcm_rsp_valid, 1);
  assign ext2dtcm_rsp_err   = `TCM_MAJ(c_ext2dtcm_rsp_err,   1);
  assign ext2dtcm_rsp_rdata = `TCM_MAJ(c_ext2dtcm_rsp_rdata, 32);
  assign dtcm_active_raw    = `TCM_MAJ(c_dtcm_active,        1);
  assign dtcm_active        = dtcm_active_raw | dtcm_hold;

  logic [IAW-1:0] ifu_addr_q, lsu_i_addr_q, ext_i_addr_q;
  logic [DAW-1:0] lsu_d_addr_q, ext_d_addr_q;
  logic           lsu_i_rd_q, ext_i_rd_q, lsu_d_rd_q, ext_d_rd_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      ifu_addr_q   <= '0;
      lsu_i_addr_q <= '0;
      ext_i_addr_q <= '0;
      lsu_d_addr_q <= '0;
      ext_d_addr_q <= '0;
      lsu_i_rd_q   <= 1'b0;
      ext_i_rd_q   <= 1'b0;
      lsu_d_rd_q   <= 1'b0;
      ext_d_rd_q   <= 1'b0;
    end else begin
      if (ifu2itcm_cmd_valid & ifu2itcm_cmd_ready) ifu_addr_q <= ifu2itcm_cmd_addr;
      if (lsu2itcm_cmd_valid & lsu2itcm_cmd_ready) begin
        lsu_i_addr_q <= lsu2itcm_cmd_addr;
        lsu_i_rd_q   <= lsu2itcm_cmd_read;
      end
      if (ext2itcm_cmd_valid & ext2itcm_cmd_ready) begin
        ext_i_addr_q <= ext2itcm_cmd_addr;
        ext_i_rd_q   <= ext2itcm_cmd_read;
      end
      if (lsu2dtcm_cmd_valid & lsu2dtcm_cmd_ready) begin
        lsu_d_addr_q <= lsu2dtcm_cmd_addr;
        lsu_d_rd_q   <= lsu2dtcm_cmd_read;
      end
      if (ext2dtcm_cmd_valid & ext2dtcm_cmd_ready) begin
        ext_d_addr_q <= ext2dtcm_cmd_addr;
        ext_d_rd_q   <= ext2dtcm_cmd_read;
      end
    end
  end

  logic ifu_chk, lsu_i_chk, ext_i_chk, lsu_d_chk, ext_d_chk;
  assign ifu_chk   = ifu2itcm_rsp_valid & ifu2itcm_rsp_ready;
  assign lsu_i_chk = lsu2itcm_rsp_valid & lsu2itcm_rsp_ready & lsu_i_rd_q;
  assign ext_i_chk = ext2itcm_rsp_valid & ext2itcm_rsp_ready & ext_i_rd_q;
  assign lsu_d_chk = lsu2dtcm_rsp_valid & lsu2dtcm_rsp_ready & lsu_d_rd_q;
  assign ext_d_chk = ext2dtcm_rsp_valid & ext2dtcm_rsp_ready & ext_d_rd_q;

  logic [2:0] ifu_dat_err, lsu_i_dat_err, ext_i_dat_err, lsu_d_dat_err, ext_d_dat_err;
  logic [2:0] itcm_ctl_err, dtcm_ctl_err;

  for (genvar i = 0; i < 3; i++) begin : gen_cmp
    assign ifu_dat_err[i]   = ifu_chk   & (|(c_ifu2itcm_rsp_rdata[i*IDW +: IDW] ^ ifu2itcm_rsp_rdata));
    assign lsu_i_dat_err[i] = lsu_i_chk & (|(c_lsu2itcm_rsp_rdata[i*32 +: 32]   ^ lsu2itcm_rsp_rdata));
    assign ext_i_dat_err[i] = ext_i_chk & (|(c_ext2itcm_rsp_rdata[i*32 +: 32]   ^ ext2itcm_rsp_rdata));
    assign lsu_d_dat_err[i] = lsu_d_chk & (|(c_lsu2dtcm_rsp_rdata[i*32 +: 32]   ^ lsu2dtcm_rsp_rdata));
    assign ext_d_dat_err[i] = ext_d_chk & (|(c_ext2dtcm_rsp_rdata[i*32 +: 32]   ^ ext2dtcm_rsp_rdata));

    assign itcm_ctl_err[i] = (c_ifu2itcm_cmd_ready[i] ^ ifu2itcm_cmd_ready_raw)
                           | (c_ifu2itcm_rsp_valid[i] ^ ifu2itcm_rsp_valid)
                           | (c_ifu2itcm_rsp_err[i]   ^ ifu2itcm_rsp_err)
                           | (c_ifu2itcm_holdup[i]    ^ ifu2itcm_holdup)
                           | (c_lsu2itcm_cmd_ready[i] ^ lsu2itcm_cmd_ready_raw)
                           | (c_lsu2itcm_rsp_valid[i] ^ lsu2itcm_rsp_valid)
                           | (c_lsu2itcm_rsp_err[i]   ^ lsu2itcm_rsp_err)
                           | (c_ext2itcm_cmd_ready[i] ^ ext2itcm_cmd_ready_raw)
                           | (c_ext2itcm_rsp_valid[i] ^ ext2itcm_rsp_valid)
                           | (c_ext2itcm_rsp_err[i]   ^ ext2itcm_rsp_err)
                           | (c_itcm_active[i]        ^ itcm_active_raw);

    assign dtcm_ctl_err[i] = (c_lsu2dtcm_cmd_ready[i] ^ lsu2dtcm_cmd_ready_raw)
                           | (c_lsu2dtcm_rsp_valid[i] ^ lsu2dtcm_rsp_valid)
                           | (c_lsu2dtcm_rsp_err[i]   ^ lsu2dtcm_rsp_err)
                           | (c_ext2dtcm_cmd_ready[i] ^ ext2dtcm_cmd_ready_raw)
                           | (c_ext2dtcm_rsp_valid[i] ^ ext2dtcm_rsp_valid)
                           | (c_ext2dtcm_rsp_err[i]   ^ ext2dtcm_rsp_err)
                           | (c_dtcm_active[i]        ^ dtcm_active_raw);
  end

  logic [2:0]     itcm_err_d, dtcm_err_d;
  logic           ctrl_err_d, scrub_hit_d;
  logic [IAW-1:0] itcm_addr_d;
  logic [DAW-1:0] dtcm_addr_d;

  assign itcm_err_d  = ifu_dat_err | lsu_i_dat_err | ext_i_dat_err | itcm_ctl_err;
  assign dtcm_err_d  = lsu_d_dat_err | ext_d_dat_err | dtcm_ctl_err
                     | ((dtcm_ecc_single | dtcm_ecc_double) & {3{lsu_d_chk | ext_d_chk}});
  assign ctrl_err_d  = (|itcm_ctl_err) | (|dtcm_ctl_err);
  assign scrub_hit_d = (|ext_i_dat_err) & scrub_rsp;
  assign itcm_addr_d = (|ifu_dat_err)   ? ifu_addr_q   :
                       (|lsu_i_dat_err) ? lsu_i_addr_q : ext_i_addr_q;
  assign dtcm_addr_d = ((|lsu_d_dat_err) | (lsu_d_chk & (|(dtcm_ecc_single | dtcm_ecc_double))))
                     ? lsu_d_addr_q : ext_d_addr_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      itcm_err_ev     <= 3'b000;
      dtcm_err_ev     <= 3'b000;
      tcm_ctrl_err_ev <= 1'b0;
      itcm_scrub_hit  <= 1'b0;
      itcm_err_addr   <= '0;
      dtcm_err_addr   <= '0;
    end else begin
      itcm_err_ev     <= itcm_err_d;
      dtcm_err_ev     <= dtcm_err_d;
      tcm_ctrl_err_ev <= ctrl_err_d;
      itcm_scrub_hit  <= scrub_hit_d;
      itcm_err_addr   <= itcm_addr_d;
      dtcm_err_addr   <= dtcm_addr_d;
    end
  end

  typedef enum logic [1:0] { RS_IDLE, RS_RST1, RS_RST2 } rs_e;
  rs_e        rs_q;
  logic [2:0] d_pend_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rs_q        <= RS_IDLE;
      d_pend_q    <= 3'b000;
      dtcm_resync <= 3'b000;
    end else begin
      case (rs_q)
        RS_IDLE: begin
          if ((|d_pend_q) && !dtcm_active_raw) begin
            dtcm_resync <= d_pend_q;
            d_pend_q    <= 3'b000;
            rs_q        <= RS_RST1;
          end else begin
            d_pend_q    <= d_pend_q | dtcm_ctl_err;
          end
        end
        RS_RST1: rs_q <= RS_RST2;
        default: begin
          dtcm_resync <= 3'b000;
          rs_q        <= RS_IDLE;
        end
      endcase
    end
  end

  assign dtcm_hold      = (rs_q != RS_IDLE);
  assign dtcm_resync_ev = (rs_q == RS_RST1);

  rs_e   irs_q;
  logic  i_pend_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      irs_q       <= RS_IDLE;
      i_pend_q    <= 1'b0;
      itcm_resync <= 1'b0;
    end else if (!ITCM_RESYNC_EN) begin
      irs_q       <= RS_IDLE;
      i_pend_q    <= 1'b0;
      itcm_resync <= 1'b0;
    end else begin
      case (irs_q)
        RS_IDLE: begin
          if (i_pend_q && !itcm_active_raw) begin
            itcm_resync <= 1'b1;
            i_pend_q    <= 1'b0;
            irs_q       <= RS_RST1;
          end else begin
            i_pend_q    <= i_pend_q | (|itcm_ctl_err);
          end
        end
        RS_RST1: irs_q <= RS_RST2;
        default: begin
          itcm_resync <= 1'b0;
          irs_q       <= RS_IDLE;
        end
      endcase
    end
  end

  assign itcm_hold      = (irs_q != RS_IDLE);
  assign itcm_resync_ev = (irs_q == RS_RST1);

  `undef TCM_MAJ

endmodule

`default_nettype wire
