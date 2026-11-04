// Shadow PC/RF/CSR state and recovery sequencer: drain, pipeline reset, restore, PC reload.

`include "e203_defines.v"

module shadow_register #(
    parameter int XLEN        = 32,
    parameter int RF_DEPTH    = 32,
    parameter int CSR_DEPTH   = 64,
    parameter int RF_AW       = `E203_RFIDX_WIDTH,
    parameter int CSR_AW      = $clog2(CSR_DEPTH)
) (
    input  logic                       clk,
    input  logic                       rst_n,

    input  logic                       pc_we,
    input  logic [`E203_PC_SIZE-1:0]   pc_wdata,

    input  logic                       i_rf_we,
    input  logic [RF_AW-1:0]           i_rf_waddr,
    input  logic [XLEN-1:0]            i_rf_wdata,

    input  logic                       csr_ena,
    input  logic [11:0]                csr_idx,
    input  logic                       csr_rd_en,
    input  logic                       csr_wr_en,
    output logic [XLEN-1:0]            read_csr_dat,
    input  logic [XLEN-1:0]            wbck_csr_dat,

    input  logic [1:0]                 rd_sel,
    input  logic [RF_AW-1:0]           rd_rf_addr,
    input  logic [CSR_AW-1:0]          rd_csr_addr,

    output logic [XLEN-1:0]            r_data,
    output logic                       r_data_valid,

    output logic                       single_err,
    output logic                       double_err,

    output logic                       o_rf_we,
    output logic [`E203_RFIDX_WIDTH-1:0] o_rf_waddr,
    output logic [XLEN-1:0]            o_rf_wdata,
    output logic                       o_csr_we,
    output logic [12-1:0]              o_csr_waddr,
    output logic [XLEN-1:0]            o_csr_wdata,
    input  logic                       recover_en,

    input  logic                       i_hmr_quiet,
    input  logic [`E203_PC_SIZE-1:0]   i_resume_pc,
    output logic                       o_restore_active,
    output logic                       o_core_rst,
    output logic                       o_drain_tmo,

    input  logic [`E203_ADDR_SIZE-1:0] i_cmt_badaddr,
    input  logic                       i_cmt_badaddr_ena,
    input  logic [`E203_PC_SIZE-1:0]   i_cmt_epc,
    input  logic                       i_cmt_epc_ena,
    input  logic [XLEN-1:0]            i_cmt_cause,
    input  logic                       i_cmt_cause_ena,
    input  logic                       i_cmt_instret_ena,
    input  logic                       i_cmt_status_ena,
    input  logic                       i_cmt_mret_ena,

    output logic [`E203_PC_SIZE-1:0]   o_pc_shadow,
    output logic                       o_pc_ena,
    output logic                       o_recover_done
);

logic done_rf;
logic done_csr;

logic       rf_vote_error;
logic [2:0] rf_vote_error_cba;
logic       csr_vote_error;
logic [2:0] csr_vote_error_cba;

logic [XLEN-1:0] rf_rd_dat;

logic rf_done_seen_q;
logic csr_done_seen_q;
logic pc_reload_issued_q;
logic pc_reload_d;

localparam int DRAIN_TMO_CYC = 255;
logic       freeze_q;
logic [7:0] drain_cnt_q;
wire  drain_tmo  = recover_en & ~freeze_q & ~i_hmr_quiet & (drain_cnt_q == 8'(DRAIN_TMO_CYC));
wire  freeze_set = recover_en & ~freeze_q & (i_hmr_quiet | drain_tmo);

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)            freeze_q <= 1'b0;
    else if (!recover_en)  freeze_q <= 1'b0;
    else if (freeze_set)   freeze_q <= 1'b1;
end

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)                          drain_cnt_q <= '0;
    else if (!recover_en || freeze_q)    drain_cnt_q <= '0;
    else if (drain_cnt_q != '1)          drain_cnt_q <= drain_cnt_q + 8'd1;
end

assign o_drain_tmo = drain_tmo;

assign o_restore_active = freeze_q;

localparam int CORE_RST_CYC = 3;
logic [1:0] crst_cnt_q;
logic       restore_go_q;

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        crst_cnt_q   <= '0;
        restore_go_q <= 1'b0;
    end else if (!recover_en) begin
        crst_cnt_q   <= '0;
        restore_go_q <= 1'b0;
    end else if (freeze_set) begin
        crst_cnt_q   <= 2'(CORE_RST_CYC);
    end else if (crst_cnt_q != '0) begin
        crst_cnt_q   <= crst_cnt_q - 2'd1;
        if (crst_cnt_q == 2'd1) restore_go_q <= 1'b1;
    end
end

assign o_core_rst = (crst_cnt_q != '0);

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        o_pc_shadow <= '0;
    end else if (freeze_set) begin
        o_pc_shadow <= i_resume_pc;
    end
end

assign pc_reload_d = freeze_q
                   & (rf_done_seen_q  | done_rf)
                   & (csr_done_seen_q | done_csr)
                   & ~pc_reload_issued_q;

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        rf_done_seen_q     <= 1'b0;
        csr_done_seen_q    <= 1'b0;
        pc_reload_issued_q <= 1'b0;
        o_pc_ena           <= 1'b0;
        o_recover_done     <= 1'b0;
    end else if (!recover_en) begin
        rf_done_seen_q     <= 1'b0;
        csr_done_seen_q    <= 1'b0;
        pc_reload_issued_q <= 1'b0;
        o_pc_ena           <= 1'b0;
        o_recover_done     <= 1'b0;
    end else begin
        if (done_rf)     rf_done_seen_q     <= 1'b1;
        if (done_csr)    csr_done_seen_q    <= 1'b1;
        if (pc_reload_d) pc_reload_issued_q <= 1'b1;
        o_pc_ena       <= pc_reload_d;
        o_recover_done <= o_pc_ena;
    end
end

e203_rf_shadow u_regfile_shadow (
    .clk             (clk),
    .rst_n           (rst_n),
    .test_mode       (1'b0),

    .read_src1_idx   (rd_rf_addr),
    .read_src2_idx   (rd_rf_addr),
    .read_src1_dat   (rf_rd_dat),
    .read_src2_dat   (),
    .x1_r            (),

    .wbck_dest_wen   (i_rf_we & !freeze_q),
    .wbck_dest_idx   (i_rf_waddr & {RF_AW{!freeze_q}}),
    .wbck_dest_dat   (i_rf_wdata & {XLEN{!freeze_q}}),

    .start           (restore_go_q),
    .busy            (),
    .rf_we           (o_rf_we),
    .rf_waddr        (o_rf_waddr),
    .rf_wdata        (o_rf_wdata),
    .done            (done_rf),

    .rf_vote_error     (rf_vote_error),
    .rf_vote_error_cba (rf_vote_error_cba)
);

e203_csr_shadow u_csr_shadow (
    .nonflush_cmt_ena    (1'b0),
    .csr_ena             (csr_ena & !freeze_q),
    .csr_idx             (csr_idx & {12{!freeze_q}}),
    .csr_rd_en           (csr_rd_en & !freeze_q),
    .csr_wr_en           (csr_wr_en & !freeze_q),
    .csr_access_ilgl     (),
    .tm_stop             (),
    .core_cgstop         (),
    .tcm_cgstop          (),
    .itcm_nohold         (),
    .mdv_nob2b           (),
    .read_csr_dat        (read_csr_dat),
    .wbck_csr_dat        (wbck_csr_dat & {XLEN{!freeze_q}}),
    .core_mhartid        ({`E203_HART_ID_W{1'b0}}),
    .ext_irq_r           (1'b0),
    .sft_irq_r           (1'b0),
    .tmr_irq_r           (1'b0),
    .status_mie_r        (),
    .mtie_r              (),
    .msie_r              (),
    .meie_r              (),
    .wr_dcsr_ena         (),
    .wr_dpc_ena          (),
    .wr_dscratch_ena     (),
    .dcsr_r              ({`E203_XLEN{1'b0}}),
    .dpc_r               ({`E203_PC_SIZE{1'b0}}),
    .dscratch_r          ({`E203_XLEN{1'b0}}),
    .wr_csr_nxt          (),
    .dbg_mode            (1'b0),
    .dbg_stopcycle       (1'b1),
    .u_mode              (),
    .s_mode              (),
    .h_mode              (),
    .m_mode              (),

    .cmt_badaddr         (i_cmt_badaddr),
    .cmt_badaddr_ena     (i_cmt_badaddr_ena & !freeze_q),
    .cmt_epc             (i_cmt_epc),
    .cmt_epc_ena         (i_cmt_epc_ena & !freeze_q),
    .cmt_cause           (i_cmt_cause),
    .cmt_cause_ena       (i_cmt_cause_ena & !freeze_q),
    .cmt_status_ena      (i_cmt_status_ena & !freeze_q),
    .cmt_instret_ena     (i_cmt_instret_ena & !freeze_q),
    .cmt_mret_ena        (i_cmt_mret_ena & !freeze_q),
    .csr_epc_r           (),
    .csr_dpc_r           (),
    .csr_mtvec_r         (),

    .clk_aon             (clk),
    .clk                 (clk),
    .rst_n               (rst_n),
    .start               (restore_go_q),
    .busy                (),
    .rf_we               (o_csr_we),
    .rf_waddr            (o_csr_waddr),
    .rf_wdata            (o_csr_wdata),
    .done                (done_csr),

    .csr_vote_error      (csr_vote_error),
    .csr_vote_error_cba  (csr_vote_error_cba)
);

always_comb begin
    unique case (rd_sel)
        2'b00:   begin r_data = XLEN'(o_pc_shadow); r_data_valid = 1'b1; end
        2'b01:   begin r_data = rf_rd_dat;          r_data_valid = 1'b1; end
        2'b10:   begin r_data = read_csr_dat;       r_data_valid = 1'b1; end
        default: begin r_data = '0;                 r_data_valid = 1'b0; end
    endcase
end

assign double_err = rf_vote_error | csr_vote_error;
assign single_err = (|rf_vote_error_cba  & ~rf_vote_error) |
                    (|csr_vote_error_cba & ~csr_vote_error);

endmodule
