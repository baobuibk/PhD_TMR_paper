// Background ITCM scrubber on the EXT port: reads one word every interval idle cycles.

`default_nettype none

module tcm_scrubber #(
  parameter int AW = 16
)(
  input  wire logic            clk,
  input  wire logic            rst_n,

  input  wire logic            scrub_en,
  input  wire logic [15:0]     interval,

  input  wire logic            x_cmd_valid,
  output logic                 x_cmd_ready,
  input  wire logic [AW-1:0]   x_cmd_addr,
  input  wire logic            x_cmd_read,
  input  wire logic [31:0]     x_cmd_wdata,
  input  wire logic [3:0]      x_cmd_wmask,
  output logic                 x_rsp_valid,
  input  wire logic            x_rsp_ready,
  output logic                 x_rsp_err,
  output logic [31:0]          x_rsp_rdata,

  output logic                 m_cmd_valid,
  input  wire logic            m_cmd_ready,
  output logic [AW-1:0]        m_cmd_addr,
  output logic                 m_cmd_read,
  output logic [31:0]          m_cmd_wdata,
  output logic [3:0]           m_cmd_wmask,
  input  wire logic            m_rsp_valid,
  output logic                 m_rsp_ready,
  input  wire logic            m_rsp_err,
  input  wire logic [31:0]     m_rsp_rdata,

  output logic                 scrub_rsp,
  output logic                 scrub_pass_ev
);

  typedef enum logic [1:0] { S_IDLE, S_REQ, S_RSP } state_e;
  state_e          state_q;
  logic [15:0]     gap_q;
  logic [AW-3:0]   word_q;
  logic            x_outs_q;

  logic scrubbing;
  assign scrubbing = (state_q != S_IDLE);

  logic x_cmd_hsk, x_rsp_hsk, m_cmd_hsk, m_rsp_hsk;
  assign x_cmd_hsk = x_cmd_valid & x_cmd_ready;
  assign x_rsp_hsk = x_rsp_valid & x_rsp_ready;
  assign m_cmd_hsk = m_cmd_valid & m_cmd_ready;
  assign m_rsp_hsk = m_rsp_valid & m_rsp_ready;

  logic start;
  assign start = (state_q == S_IDLE) & scrub_en & (gap_q >= interval)
               & ~x_cmd_valid & ~x_outs_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state_q  <= S_IDLE;
      gap_q    <= '0;
      word_q   <= '0;
      x_outs_q <= 1'b0;
    end else begin
      if (x_cmd_hsk)      x_outs_q <= 1'b1;
      else if (x_rsp_hsk) x_outs_q <= 1'b0;

      case (state_q)
        S_IDLE: begin
          if (!scrub_en)             gap_q <= '0;
          else if (gap_q != '1)      gap_q <= gap_q + 16'd1;
          if (start)                 state_q <= S_REQ;
        end
        S_REQ: begin
          if (m_cmd_hsk)             state_q <= S_RSP;
        end
        S_RSP: begin
          if (m_rsp_hsk) begin
            state_q <= S_IDLE;
            gap_q   <= '0;
            word_q  <= word_q + 1'b1;
          end
        end
        default:                     state_q <= S_IDLE;
      endcase
    end
  end

  assign m_cmd_valid = (state_q == S_REQ) | ((state_q == S_IDLE) & x_cmd_valid);
  assign m_cmd_addr  = scrubbing ? {word_q, 2'b00} : x_cmd_addr;
  assign m_cmd_read  = scrubbing ? 1'b1            : x_cmd_read;
  assign m_cmd_wdata = scrubbing ? 32'h0           : x_cmd_wdata;
  assign m_cmd_wmask = scrubbing ? 4'h0            : x_cmd_wmask;
  assign m_rsp_ready = (state_q == S_RSP) | (~scrubbing & x_rsp_ready);

  assign x_cmd_ready = (state_q == S_IDLE) & m_cmd_ready;
  assign x_rsp_valid = ~scrubbing & m_rsp_valid;
  assign x_rsp_err   = m_rsp_err;
  assign x_rsp_rdata = m_rsp_rdata;

  assign scrub_rsp     = (state_q == S_RSP);
  assign scrub_pass_ev = (state_q == S_RSP) & m_rsp_hsk & (&word_q);

endmodule

`default_nettype wire
