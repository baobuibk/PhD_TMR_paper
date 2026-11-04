// Triplicated shadow register file with restore FSM for TMR recovery.

`include "e203_defines.v"

module e203_rf_shadow(
  input  [`E203_RFIDX_WIDTH-1:0] read_src1_idx,
  input  [`E203_RFIDX_WIDTH-1:0] read_src2_idx,
  output [`E203_XLEN-1:0] read_src1_dat,
  output [`E203_XLEN-1:0] read_src2_dat,

  input  wbck_dest_wen,
  input  [`E203_RFIDX_WIDTH-1:0] wbck_dest_idx,
  input  [`E203_XLEN-1:0] wbck_dest_dat,

  output [`E203_XLEN-1:0] x1_r,

  input  test_mode,
  input  clk,
  input  rst_n,

  input   start,
  output reg  done,
  output reg  busy,

  output reg  rf_we,
  output reg [`E203_RFIDX_WIDTH-1:0] rf_waddr,
  output reg [`E203_XLEN-1:0] rf_wdata,

  output rf_vote_error,
  output [2:0] rf_vote_error_cba
  );

  wire [`E203_XLEN-1:0] rf_r_a [`E203_RFREG_NUM-1:0];
  wire [`E203_XLEN-1:0] rf_r_b [`E203_RFREG_NUM-1:0];
  wire [`E203_XLEN-1:0] rf_r_c [`E203_RFREG_NUM-1:0];
  wire [`E203_RFREG_NUM-1:0] rf_wen;

  `ifdef E203_REGFILE_LATCH_BASED

  wire [`E203_XLEN-1:0] wbck_dest_dat_r;
  sirv_gnrl_dffl #(`E203_XLEN) wbck_dat_dffl (wbck_dest_wen, wbck_dest_dat, wbck_dest_dat_r, clk);
  wire [`E203_RFREG_NUM-1:0] clk_rf_ltch;
  `endif

  genvar i;
  generate

      for (i=0; i<`E203_RFREG_NUM; i=i+1) begin:regfile

        if(i==0) begin: rf0

            assign rf_wen[i] = 1'b0;
            assign rf_r_a[i] = `E203_XLEN'b0;
            assign rf_r_b[i] = `E203_XLEN'b0;
            assign rf_r_c[i] = `E203_XLEN'b0;
          `ifdef E203_REGFILE_LATCH_BASED
            assign clk_rf_ltch[i] = 1'b0;
          `endif
        end
        else begin: rfno0
            assign rf_wen[i] = wbck_dest_wen & (wbck_dest_idx == i) ;
          `ifdef E203_REGFILE_LATCH_BASED
            e203_clkgate u_e203_clkgate(
              .clk_in  (clk  ),
              .test_mode(test_mode),
              .clock_en(rf_wen[i]),
              .clk_out (clk_rf_ltch[i])
            );

            (* DONT_TOUCH = "true" *) sirv_gnrl_ltch #(`E203_XLEN) rf_ltch_a (clk_rf_ltch[i], wbck_dest_dat_r, rf_r_a[i]);
            (* DONT_TOUCH = "true" *) sirv_gnrl_ltch #(`E203_XLEN) rf_ltch_b (clk_rf_ltch[i], wbck_dest_dat_r, rf_r_b[i]);
            (* DONT_TOUCH = "true" *) sirv_gnrl_ltch #(`E203_XLEN) rf_ltch_c (clk_rf_ltch[i], wbck_dest_dat_r, rf_r_c[i]);
          `else
            (* DONT_TOUCH = "true" *) sirv_gnrl_dffl #(`E203_XLEN) rf_dffl_a (rf_wen[i], wbck_dest_dat, rf_r_a[i], clk);
            (* DONT_TOUCH = "true" *) sirv_gnrl_dffl #(`E203_XLEN) rf_dffl_b (rf_wen[i], wbck_dest_dat, rf_r_b[i], clk);
            (* DONT_TOUCH = "true" *) sirv_gnrl_dffl #(`E203_XLEN) rf_dffl_c (rf_wen[i], wbck_dest_dat, rf_r_c[i], clk);
          `endif
        end

      end
  endgenerate

  assign read_src1_dat = rf_r_a[read_src1_idx];
  assign read_src2_dat = rf_r_a[read_src2_idx];

  assign x1_r = rf_r_a[1];

  wire [`E203_XLEN-1:0] rf_vote_majority;

  bitwise_TMR_voter #(
    .DataWidth(`E203_XLEN),
    .VoterType(2)
  ) u_rf_shadow_vote (
    .a_i        (rf_r_a[rf_waddr]),
    .b_i        (rf_r_b[rf_waddr]),
    .c_i        (rf_r_c[rf_waddr]),
    .majority_o (rf_vote_majority),
    .error_o    (rf_vote_error),
    .error_cba_o(rf_vote_error_cba)
  );

    typedef enum logic [1:0] {
        IDLE,
        WRITE,
        DONE
    } state_t;

    state_t state, next_state;

    localparam int unsigned WR_LAST_INT = `E203_RFREG_NUM - 1;
    localparam logic [`E203_RFIDX_WIDTH-1:0] WR_LAST = WR_LAST_INT[`E203_RFIDX_WIDTH-1:0];
    logic [`E203_RFIDX_WIDTH-1:0] wr_cnt;

    logic start_q;
    logic start_rise;
    assign start_rise = start & ~start_q;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            start_q <= 1'b0;
        else
            start_q <= start;
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            state <= IDLE;
        else
            state <= next_state;
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_cnt <= '0;
        end
        else begin
            case (state)
                IDLE:    wr_cnt <= '0;
                WRITE:   if (wr_cnt != WR_LAST) wr_cnt <= wr_cnt + 1'b1;
                default: wr_cnt <= wr_cnt;
            endcase
        end
    end

    always_comb begin
        next_state = state;

        case (state)
            IDLE: begin
                if (start_rise)
                    next_state = WRITE;
            end

            WRITE: begin
                if (!start)
                    next_state = IDLE;
                else if (wr_cnt == WR_LAST)
                    next_state = DONE;
            end

            DONE: begin
                next_state = IDLE;
            end

            default: begin
                next_state = IDLE;
            end
        endcase
    end

    always_comb begin
        rf_we    = 1'b0;
        rf_waddr = '0;
        rf_wdata = '0;
        busy     = 1'b0;
        done     = 1'b0;

        case (state)
            WRITE: begin
                busy     = 1'b1;
                rf_we    = 1'b1;
                rf_waddr = wr_cnt;
                rf_wdata = rf_vote_majority;
            end

            DONE: begin
                done = 1'b1;
            end

            default: begin
                rf_we    = 1'b0;
                rf_waddr = '0;
                rf_wdata = '0;
                busy     = 1'b0;
                done     = 1'b0;
            end
        endcase
    end
endmodule
