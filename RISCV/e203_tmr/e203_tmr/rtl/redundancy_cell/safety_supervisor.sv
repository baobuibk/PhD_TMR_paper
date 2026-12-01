// HMR/TMR F-2: retained supervisor, outside the operational reset domain.
// pair_diff[0]=0/1, [1]=0/2, [2]=1/2 on the qualified voted signals.
// Cold reset preserves legacy boot. After a fatal event, GPIO remains safe
// until firmware acknowledges boot with healthy replicas. RAM is not erased.
module safety_supervisor #(
    parameter integer ISOLATE_CYCLES = 2,
    parameter integer RESET_CYCLES = 16,
    parameter integer BOOT_TIMEOUT = 65536,
    parameter integer SETTLE_CYCLES = 8
) (
    input wire clk,
    input wire rst_n,
    input wire domain_ready,
    input wire [2:0] pair_diff,
    input wire compare_valid,
    input wire recover_done,
    input wire boot_ack,
    output wire safe_active,
    output wire isolate,
    output wire reset_req,
    output wire [2:0] state_q,
    output wire [2:0] suspect_q,
    output wire [2:0] cause_q,
    output wire [31:0] fatal_count_q
);
    localparam [2:0] RUN=0, ISOLATE=1, RESET=2, BOOT=3, LOCKED=4;
    // HMR/TMR F-2H: voted storage with majority feedback repairs one SEU
    // per register triplet at the next edge. Operational reset is not rst_n.
    // DONT_TOUCH prevents equivalent replicas collapsing during synthesis.
    reg [2:0] state_d;
    safety_tmr_reg #(.WIDTH(3), .RESET_VALUE(RUN)) u_state (
        .clk(clk), .rst_n(rst_n), .d(state_d), .q(state_q));
    reg [2:0] suspect_d;
    safety_tmr_reg #(.WIDTH(3), .RESET_VALUE(0)) u_suspect (
        .clk(clk), .rst_n(rst_n), .d(suspect_d), .q(suspect_q));
    reg [2:0] cause_d;
    safety_tmr_reg #(.WIDTH(3), .RESET_VALUE(0)) u_cause (
        .clk(clk), .rst_n(rst_n), .d(cause_d), .q(cause_q));
    reg [31:0] fatal_count_d;
    safety_tmr_reg #(.WIDTH(32), .RESET_VALUE(0)) u_fatal_count (
        .clk(clk), .rst_n(rst_n), .d(fatal_count_d), .q(fatal_count_q));
    wire [31:0] timer_q;
    reg [31:0] timer_d;
    safety_tmr_reg #(.WIDTH(32), .RESET_VALUE(0)) u_timer (
        .clk(clk), .rst_n(rst_n), .d(timer_d), .q(timer_q));
    wire [31:0] settle_q;
    reg [31:0] settle_d;
    safety_tmr_reg #(.WIDTH(32), .RESET_VALUE(SETTLE_CYCLES)) u_settle (
        .clk(clk), .rst_n(rst_n), .d(settle_d), .q(settle_q));
    wire [31:0] healthy_q;
    reg [31:0] healthy_d;
    safety_tmr_reg #(.WIDTH(32), .RESET_VALUE(0)) u_healthy (
        .clk(clk), .rst_n(rst_n), .d(healthy_d), .q(healthy_q));
    wire [0:0] safe_q;
    reg [0:0] safe_d;
    safety_tmr_reg #(.WIDTH(1), .RESET_VALUE(0)) u_safe (
        .clk(clk), .rst_n(rst_n), .d(safe_d), .q(safe_q));
    wire monitor_en = domain_ready && compare_valid && (settle_q == 0);
    wire remaining_disagree = ((suspect_q == 3'b001) && pair_diff[2]) ||
                              ((suspect_q == 3'b010) && pair_diff[1]) ||
                              ((suspect_q == 3'b100) && pair_diff[0]);
    wire ambiguous = (suspect_q == 0) && (pair_diff == 3'b111);
    wire fatal = monitor_en && (remaining_disagree || ambiguous);

    // Independent, protected hold: an FSM upset cannot release actuator pads.
    assign safe_active = safe_q || (state_q != RUN);
    assign isolate = (state_q != RUN) && (state_q != BOOT);
    assign reset_req = (state_q == RESET) || (state_q == LOCKED) || (state_q > LOCKED);

    always @* begin
        state_d = state_q;
        suspect_d = suspect_q;
        cause_d = cause_q;
        fatal_count_d = fatal_count_q;
        timer_d = timer_q;
        settle_d = settle_q;
        healthy_d = healthy_q;
        safe_d = safe_q;
        if (settle_q != 0) settle_d = settle_q - 1;
        case (state_q)
            RUN: begin
                timer_d = 0;
                healthy_d = 0;
                // Restore deliberately changes individual register ports.
                // Start a new monitoring epoch only after recovery completes.
                if (recover_done) begin
                    suspect_d = 0;
                    settle_d = SETTLE_CYCLES;
                end else if (fatal) begin
                    state_d = ISOLATE;
                    safe_d = 1;
                    cause_d = ambiguous ? 3'd2 : 3'd1;
                    if (fatal_count_q != 32'hffffffff)
                        fatal_count_d = fatal_count_q + 1;
                end else if (monitor_en && suspect_q == 0) begin
                    case (pair_diff)
                        3'b011: suspect_d = 3'b001;
                        3'b101: suspect_d = 3'b010;
                        3'b110: suspect_d = 3'b100;
                        default: ;
                    endcase
                end
            end
            ISOLATE: begin
                if (timer_q >= ISOLATE_CYCLES-1) begin
                    state_d = RESET;
                    timer_d = 0;
                end else timer_d = timer_q + 1;
            end
            RESET: begin
                if (timer_q >= RESET_CYCLES-1) begin
                    state_d = BOOT;
                    timer_d = 0;
                    suspect_d = 0;
                    settle_d = SETTLE_CYCLES;
                end else timer_d = timer_q + 1;
            end
            BOOT: begin
                if (timer_q < BOOT_TIMEOUT-1) timer_d = timer_q + 1;
                if (domain_ready && compare_valid && pair_diff == 0)
                    healthy_d = healthy_q + (healthy_q < SETTLE_CYCLES ? 1 : 0);
                else healthy_d = 0;
                if (fatal || (monitor_en && pair_diff != 0)) begin
                    state_d = LOCKED;
                    cause_d = 3'd3;
                end else if (timer_q >= BOOT_TIMEOUT-1) begin
                    state_d = LOCKED;
                    cause_d = 3'd4;
                end else if (boot_ack && domain_ready && compare_valid && pair_diff == 0 &&
                             healthy_q >= SETTLE_CYCLES) begin
                    state_d = RUN;
                    safe_d = 0;
                    settle_d = SETTLE_CYCLES;
                end
            end
            LOCKED: ; // External reset required; retain safe outputs.
            default: begin state_d = LOCKED; safe_d = 1; cause_d = 3'd5; end
        endcase
    end
endmodule

// HMR/TMR F-2H: protects stored bits, not shared clock/reset or combinational
// logic faults. Physical separation and voter hardening require implementation
// constraints and verification beyond this RTL stored-SEU model.
(* KEEP_HIERARCHY = "yes", DONT_TOUCH = "yes" *)
module safety_tmr_reg #(
    parameter integer WIDTH = 1,
    parameter [WIDTH-1:0] RESET_VALUE = 0
) (
    input wire clk,
    input wire rst_n,
    input wire [WIDTH-1:0] d,
    output wire [WIDTH-1:0] q
);
    (* DONT_TOUCH = "yes", KEEP = "yes" *) reg [WIDTH-1:0] q0;
    (* DONT_TOUCH = "yes", KEEP = "yes" *) reg [WIDTH-1:0] q1;
    (* DONT_TOUCH = "yes", KEEP = "yes" *) reg [WIDTH-1:0] q2;
    assign q = (q0 & q1) | (q0 & q2) | (q1 & q2);
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            q0 <= RESET_VALUE;
            q1 <= RESET_VALUE;
            q2 <= RESET_VALUE;
        end else begin
            q0 <= d;
            q1 <= d;
            q2 <= d;
        end
    end
endmodule
