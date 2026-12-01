// Copyright 2017 ETH Zurich and University of Bologna.
// -- Adaptable modifications made for hbirdv2 SoC. --
// Copyright 2020 Nuclei System Technology, Inc.
// Copyright and related rights are licensed under the Solderpad Hardware
// License, Version 0.51 (the "License"); you may not use this file except in
// compliance with the License.  You may obtain a copy of the License at
// http://solderpad.org/licenses/SHL-0.51. Unless required by applicable law
// or agreed to in writing, software, hardware and materials distributed under
// this License is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR
// CONDITIONS OF ANY KIND, either express or implied. See the License for the
// specific language governing permissions and limitations under the License.
//
// HMR controller: APB registers, recovery FSM, watchdog and memory-error interrupt.

`default_nettype none

module csr_triple_controller
#(
    parameter int APB_ADDR_WIDTH  = 12,
    parameter int COOLDOWN_CYCLES = 2,
    parameter int RETRY_LIMIT     = 3,
    parameter int RETRY_WINDOW    = 64
)
(
    input  wire logic                        PCLK,
    input  wire logic                        PRESETn,
    input  wire logic [APB_ADDR_WIDTH - 1:0] PADDR,
    input  wire logic [31:0]                 PWDATA,
    input  wire logic                        PWRITE,
    input  wire logic                        PSEL,
    input  wire logic                        PENABLE,
    output logic      [31:0]                 PRDATA,
    output logic                             PREADY,
    output logic                             PSLVERR,

    output logic                             enable,
    output logic      [2:0]                  error_mask,
    input  wire logic [2:0]                  error,
    input  wire logic                        recover_done,

    input  wire logic                        hmr_claim,
    output logic                             o_hmr_irq,
    output logic                             o_hmr_irq_retract,
    input  wire logic                        drain_tmo,

    input  wire logic [2:0]                  itcm_err_ev,
    input  wire logic [2:0]                  dtcm_err_ev,
    input  wire logic                        tcm_ctrl_err_ev,
    input  wire logic                        itcm_scrub_hit,
    input  wire logic [15:0]                 itcm_err_addr,
    input  wire logic [15:0]                 dtcm_err_addr,
    input  wire logic                        scrub_pass_ev,
    input  wire logic                        dtcm_resync_ev,
    output logic                             o_scrub_en,
    output logic      [15:0]                 o_scrub_interval,
    output logic                             o_hmr_mem_irq
);

    localparam logic [3:0] REG_HMR_ENABLE     = 4'h0;
    localparam logic [3:0] REG_HMR_ERROR_MASK = 4'h1;
    localparam logic [3:0] REG_HMR_STATUS     = 4'h2;
    localparam logic [3:0] REG_HMR_ERR_CNT    = 4'h3;
    localparam logic [3:0] REG_HMR_RCV_CNT    = 4'h4;
    localparam logic [3:0] REG_HMR_IRQ_TMO    = 4'h5;
    localparam logic [3:0] REG_HMR_TMO_CNT    = 4'h6;
    localparam logic [3:0] REG_HMR_MEM_CTRL      = 4'h7;
    localparam logic [3:0] REG_HMR_MEM_STATUS    = 4'h8;
    localparam logic [3:0] REG_HMR_ITCM_ERR_ADDR = 4'h9;
    localparam logic [3:0] REG_HMR_DTCM_ERR_ADDR = 4'hA;
    localparam logic [3:0] REG_HMR_MEM_ERR_CNT   = 4'hB;
    localparam logic [3:0] REG_HMR_SCRUB_CNT     = 4'hC;
    localparam logic [31:0] IRQ_TMO_RESET     = 32'd10000;

    logic [3:0] s_apb_addr;
    logic       s_apb_hit;
    logic       s_apb_wr;

    assign s_apb_addr = PADDR[5:2];
    assign s_apb_hit  = (PADDR[APB_ADDR_WIDTH-1:6] == '0);
    assign s_apb_wr   = PSEL & PENABLE & PWRITE & s_apb_hit;

    logic        hmr_enable_q;
    logic        rcv_mode_q;
    logic        irq_en_q;
    logic [2:0]  hmr_error_mask_q;
    logic [31:0] irq_tmo_q;
    logic [2:0]  auto_mask_set;

    always_ff @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) begin
            hmr_enable_q     <= 1'b0;
            rcv_mode_q       <= 1'b1;
            irq_en_q         <= 1'b0;
            hmr_error_mask_q <= 3'b000;
            irq_tmo_q        <= IRQ_TMO_RESET;
        end else begin
            if (s_apb_wr) begin
                case (s_apb_addr)
                    REG_HMR_ENABLE: begin
                        hmr_enable_q <= PWDATA[0];
                        rcv_mode_q   <= PWDATA[1];
                        irq_en_q     <= PWDATA[2];
                    end
                    REG_HMR_ERROR_MASK: hmr_error_mask_q <= PWDATA[2:0];
                    REG_HMR_IRQ_TMO:    irq_tmo_q        <= PWDATA;
                    default: ;
                endcase
            end

            if (|auto_mask_set) hmr_error_mask_q <= hmr_error_mask_q | auto_mask_set;
        end
    end

    assign error_mask = hmr_error_mask_q;

    logic [2:0] error_masked;
    logic       error_any;
    logic       error_any_q;
    logic       error_event;

    assign error_masked = error & ~hmr_error_mask_q;
    assign error_any    = |error_masked;
    assign error_event  = error_any & ~error_any_q;

    always_ff @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) error_any_q <= 1'b0;
        else          error_any_q <= error_any;
    end

    typedef enum logic [1:0] {
        ST_IDLE       = 2'd0,
        ST_RECOVER    = 2'd1,
        ST_COOLDOWN   = 2'd2,
        ST_WAIT_CLAIM = 2'd3
    } rcv_state_e;

    logic [31:0] wd_cnt_q;
    logic        wd_fire;
    assign wd_fire = (irq_tmo_q != 32'd0) && (wd_cnt_q >= irq_tmo_q - 32'd1);

    localparam int CD_W = (COOLDOWN_CYCLES > 1) ? $clog2(COOLDOWN_CYCLES + 1) : 1;

    logic            retry_exhausted;

    rcv_state_e      state_q, state_d;
    logic [CD_W-1:0] cd_cnt_q, cd_cnt_d;
    logic            recover_en;
    logic            recover_complete;

    assign recover_complete = (state_q == ST_RECOVER) & recover_done;

    always_comb begin
        state_d  = state_q;
        cd_cnt_d = cd_cnt_q;
        unique case (state_q)
            ST_IDLE: begin
                if (hmr_enable_q && error_any && !retry_exhausted) begin

                    state_d = rcv_mode_q ? ST_WAIT_CLAIM : ST_RECOVER;
                end
            end
            ST_WAIT_CLAIM: begin
                if (!hmr_enable_q) begin
                    state_d = ST_IDLE;
                end else if (hmr_claim || wd_fire) begin
                    state_d = ST_RECOVER;
                end
            end
            ST_RECOVER: begin
                if (recover_done) begin
                    state_d  = ST_COOLDOWN;
                    cd_cnt_d = CD_W'(COOLDOWN_CYCLES - 1);
                end
            end
            ST_COOLDOWN: begin
                if (cd_cnt_q == '0) begin
                    state_d = ST_IDLE;
                end else begin
                    cd_cnt_d = cd_cnt_q - 1'b1;
                end
            end
            default: begin
                state_d  = ST_IDLE;
                cd_cnt_d = '0;
            end
        endcase
    end

    always_ff @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) begin
            state_q  <= ST_IDLE;
            cd_cnt_q <= '0;
        end else begin
            state_q  <= state_d;
            cd_cnt_q <= cd_cnt_d;
        end
    end

    assign recover_en = (state_q == ST_RECOVER);
    assign enable     = recover_en;

    logic        irq_pend_q;
    logic        tmo_flag_q;
    logic [31:0] tmo_cnt_q;
    logic        enter_wait;
    logic        wd_recover;

    assign enter_wait = (state_q == ST_IDLE) & (state_d == ST_WAIT_CLAIM);
    assign wd_recover = (state_q == ST_WAIT_CLAIM) & hmr_enable_q & ~hmr_claim & wd_fire;

    always_ff @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) begin
            wd_cnt_q <= '0;
        end else if (state_q == ST_WAIT_CLAIM) begin
            if (wd_cnt_q != '1) wd_cnt_q <= wd_cnt_q + 32'd1;
        end else begin
            wd_cnt_q <= '0;
        end
    end

    assign o_hmr_irq = irq_en_q & irq_pend_q;

    logic wd_started_q;
    logic abort_wait;

    assign abort_wait = (state_q == ST_WAIT_CLAIM) & ~hmr_enable_q;

    always_ff @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn)              wd_started_q <= 1'b0;
        else if (wd_recover)       wd_started_q <= 1'b1;
        else if (recover_complete) wd_started_q <= 1'b0;
    end

    localparam int RETRACT_DLY = 3;
    logic                   retract_evt;
    logic [RETRACT_DLY-1:0] retract_sr_q;

    assign retract_evt = (recover_complete & wd_started_q)
                       | (s_apb_wr & (s_apb_addr == REG_HMR_STATUS) & PWDATA[9] & irq_pend_q)
                       | abort_wait;

    always_ff @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) retract_sr_q <= '0;
        else          retract_sr_q <= {retract_sr_q[RETRACT_DLY-2:0], retract_evt};
    end

    assign o_hmr_irq_retract = retract_sr_q[RETRACT_DLY-1];

    localparam int WIN_W = $clog2(RETRY_WINDOW + 1);
    logic [WIN_W-1:0] win_cnt_q;
    logic [3:0]       retry_cnt_q;
    logic             leave_idle;
    logic             limit_hit;
    logic             err_onehot;
    logic [2:0]       perm_q;
    logic             unrec_q;
    logic             drain_tmo_q;

    assign leave_idle      = (state_q == ST_IDLE) & (state_d != ST_IDLE);
    assign retry_exhausted = (win_cnt_q != '0) & (retry_cnt_q >= 4'(RETRY_LIMIT));
    assign limit_hit       = (state_q == ST_IDLE) & hmr_enable_q & error_any & retry_exhausted;
    assign err_onehot      = (error_masked == 3'b001) | (error_masked == 3'b010) | (error_masked == 3'b100);
    assign auto_mask_set   = (limit_hit & err_onehot) ? error_masked : 3'b000;

    always_ff @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) begin
            win_cnt_q   <= '0;
            retry_cnt_q <= '0;
        end else begin
            if (recover_complete)        win_cnt_q <= WIN_W'(RETRY_WINDOW);
            else if (win_cnt_q != '0)    win_cnt_q <= win_cnt_q - 1'b1;

            if (limit_hit)               retry_cnt_q <= '0;
            else if (leave_idle)         retry_cnt_q <= (win_cnt_q != '0) ? retry_cnt_q + 4'd1 : 4'd1;
        end
    end

    logic [2:0]  sticky_q;
    logic [2:0]  sticky_clr;
    logic [31:0] err_cnt_q;
    logic [31:0] rcv_cnt_q;

    assign sticky_clr = (s_apb_wr && (s_apb_addr == REG_HMR_STATUS)) ? PWDATA[6:4] : 3'b000;

    logic status_w1c;
    assign status_w1c = s_apb_wr && (s_apb_addr == REG_HMR_STATUS);

    always_ff @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) begin
            irq_pend_q <= 1'b0;
            tmo_flag_q <= 1'b0;
            tmo_cnt_q  <= '0;
        end else begin

            if (enter_wait)                            irq_pend_q <= 1'b1;
            // HMR/TMR K-31: drop the level request when firmware claims PLIC ID 15. Keeping it
            // asserted until recover_complete let the PLIC gateway re-pend the source on the
            // handler's complete write, giving a second, recovery-less handler invocation.
            else if ((state_q == ST_WAIT_CLAIM) & hmr_claim) irq_pend_q <= 1'b0;
            else if (recover_complete)                 irq_pend_q <= 1'b0;
            else if (abort_wait)                       irq_pend_q <= 1'b0;
            else if (status_w1c && PWDATA[9])          irq_pend_q <= 1'b0;

            if (wd_recover)                            tmo_flag_q <= 1'b1;
            else if (status_w1c && PWDATA[10])         tmo_flag_q <= 1'b0;

            if (wd_recover && (tmo_cnt_q != '1))       tmo_cnt_q  <= tmo_cnt_q + 32'd1;
        end
    end

    always_ff @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) begin
            drain_tmo_q <= 1'b0;
            perm_q      <= 3'b000;
            unrec_q     <= 1'b0;
        end else begin
            if (drain_tmo)                             drain_tmo_q <= 1'b1;
            else if (status_w1c && PWDATA[11])         drain_tmo_q <= 1'b0;

            perm_q <= (perm_q & ~(status_w1c ? PWDATA[14:12] : 3'b000)) | auto_mask_set;

            if (limit_hit && !err_onehot)              unrec_q <= 1'b1;
            else if (status_w1c && PWDATA[15])         unrec_q <= 1'b0;
        end
    end

    always_ff @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) begin
            sticky_q  <= 3'b000;
            err_cnt_q <= '0;
            rcv_cnt_q <= '0;
        end else begin
            sticky_q <= (sticky_q & ~sticky_clr) | error;
            if (error_event && (err_cnt_q != '1)) begin
                err_cnt_q <= err_cnt_q + 32'd1;
            end
            if (recover_complete && (rcv_cnt_q != '1)) begin
                rcv_cnt_q <= rcv_cnt_q + 32'd1;
            end
        end
    end

    logic        mem_irq_en_q;
    logic        scrub_en_q;
    logic [15:0] scrub_interval_q;
    logic [2:0]  itcm_err_q;
    logic        itcm_multi_q;
    logic [2:0]  dtcm_err_q;
    logic        dtcm_multi_q;
    logic        tcm_ctrl_err_q;
    logic        scrub_hit_q;
    logic        tcm_resync_q;
    logic [15:0] itcm_err_addr_q;
    logic [15:0] dtcm_err_addr_q;
    logic [31:0] mem_err_cnt_q;
    logic [31:0] scrub_cnt_q;

    logic        mem_ctrl_wr;
    logic        mem_status_w1c;
    logic        itcm_multi_ev;
    logic        dtcm_multi_ev;
    logic        mem_err_any_ev;

    assign mem_ctrl_wr    = s_apb_wr && (s_apb_addr == REG_HMR_MEM_CTRL);
    assign mem_status_w1c = s_apb_wr && (s_apb_addr == REG_HMR_MEM_STATUS);

    assign itcm_multi_ev  = (itcm_err_ev[0] & itcm_err_ev[1]) | (itcm_err_ev[0] & itcm_err_ev[2]) | (itcm_err_ev[1] & itcm_err_ev[2]);
    assign dtcm_multi_ev  = (dtcm_err_ev[0] & dtcm_err_ev[1]) | (dtcm_err_ev[0] & dtcm_err_ev[2]) | (dtcm_err_ev[1] & dtcm_err_ev[2]);
    assign mem_err_any_ev = (|itcm_err_ev) | (|dtcm_err_ev) | tcm_ctrl_err_ev;

    always_ff @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) begin
            mem_irq_en_q     <= 1'b0;
            scrub_en_q       <= 1'b0;
            scrub_interval_q <= 16'd64;
        end else if (mem_ctrl_wr) begin
            mem_irq_en_q     <= PWDATA[0];
            scrub_en_q       <= PWDATA[1];
            scrub_interval_q <= PWDATA[31:16];
        end
    end

    always_ff @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) begin
            itcm_err_q      <= 3'b000;
            itcm_multi_q    <= 1'b0;
            dtcm_err_q      <= 3'b000;
            dtcm_multi_q    <= 1'b0;
            tcm_ctrl_err_q  <= 1'b0;
            scrub_hit_q     <= 1'b0;
            tcm_resync_q    <= 1'b0;
            itcm_err_addr_q <= '0;
            dtcm_err_addr_q <= '0;
            mem_err_cnt_q   <= '0;
            scrub_cnt_q     <= '0;
        end else begin

            itcm_err_q     <= (itcm_err_q     & ~(mem_status_w1c ? PWDATA[2:0] : 3'b000)) | itcm_err_ev;
            itcm_multi_q   <= (itcm_multi_q   & ~(mem_status_w1c & PWDATA[3])) | itcm_multi_ev;
            dtcm_err_q     <= (dtcm_err_q     & ~(mem_status_w1c ? PWDATA[6:4] : 3'b000)) | dtcm_err_ev;
            dtcm_multi_q   <= (dtcm_multi_q   & ~(mem_status_w1c & PWDATA[7])) | dtcm_multi_ev;
            tcm_ctrl_err_q <= (tcm_ctrl_err_q & ~(mem_status_w1c & PWDATA[8])) | tcm_ctrl_err_ev;
            scrub_hit_q    <= (scrub_hit_q    & ~(mem_status_w1c & PWDATA[9])) | itcm_scrub_hit;
            tcm_resync_q   <= (tcm_resync_q   & ~(mem_status_w1c & PWDATA[11])) | dtcm_resync_ev;

            if ((|itcm_err_ev) && (itcm_err_q == 3'b000)) itcm_err_addr_q <= itcm_err_addr;
            if ((|dtcm_err_ev) && (dtcm_err_q == 3'b000)) dtcm_err_addr_q <= dtcm_err_addr;

            if (mem_err_any_ev && (mem_err_cnt_q != '1)) mem_err_cnt_q <= mem_err_cnt_q + 32'd1;
            if (scrub_pass_ev  && (scrub_cnt_q   != '1)) scrub_cnt_q   <= scrub_cnt_q   + 32'd1;
        end
    end

    assign o_scrub_en       = scrub_en_q;
    assign o_scrub_interval = scrub_interval_q;
    assign o_hmr_mem_irq    = mem_irq_en_q & ((|itcm_err_q) | (|dtcm_err_q) | tcm_ctrl_err_q);

    always_comb begin
        PRDATA = 32'h0;
        if (s_apb_hit) begin
            case (s_apb_addr)
                REG_HMR_ENABLE:     PRDATA = {29'h0, irq_en_q, rcv_mode_q, hmr_enable_q};
                REG_HMR_ERROR_MASK: PRDATA = {29'h0, hmr_error_mask_q};
                REG_HMR_STATUS:     PRDATA = {16'h0, unrec_q, perm_q, drain_tmo_q, tmo_flag_q, irq_pend_q, recover_en, 1'b0, sticky_q, 1'b0, error};
                REG_HMR_ERR_CNT:    PRDATA = err_cnt_q;
                REG_HMR_RCV_CNT:    PRDATA = rcv_cnt_q;
                REG_HMR_IRQ_TMO:    PRDATA = irq_tmo_q;
                REG_HMR_TMO_CNT:    PRDATA = tmo_cnt_q;
                REG_HMR_MEM_CTRL:   PRDATA = {scrub_interval_q, 14'h0, scrub_en_q, mem_irq_en_q};
                REG_HMR_MEM_STATUS: PRDATA = {20'h0, tcm_resync_q, o_hmr_mem_irq, scrub_hit_q, tcm_ctrl_err_q,
                                              dtcm_multi_q, dtcm_err_q, itcm_multi_q, itcm_err_q};
                REG_HMR_ITCM_ERR_ADDR: PRDATA = {16'h0, itcm_err_addr_q};
                REG_HMR_DTCM_ERR_ADDR: PRDATA = {16'h0, dtcm_err_addr_q};
                REG_HMR_MEM_ERR_CNT:   PRDATA = mem_err_cnt_q;
                REG_HMR_SCRUB_CNT:     PRDATA = scrub_cnt_q;
                default:            PRDATA = 32'h0;
            endcase
        end
    end

    assign PREADY  = 1'b1;
    assign PSLVERR = 1'b0;

endmodule

`default_nettype wire
