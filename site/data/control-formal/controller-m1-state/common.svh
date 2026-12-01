// HMR/TMR formal pilot: one edge-aligned stored-state upset per reset epoch.
`ifndef COVER_CYCLE
`define COVER_CYCLE 60
`endif
reg [7:0] cycle = 0;
always @(posedge clk) if (cycle != 255) cycle <= cycle + 1;
wire reset_n = cycle >= 2;
wire [FI_WIDTH-1:0] fi_mask = (FI_ENABLE && fi_fire) ? ({{(FI_WIDTH-1){1'b0}},1'b1} << fi_index) : 0;
reg injected = 0;
always @(posedge clk) if (fi_fire) injected <= 1;
`ifdef FORMAL
always @* begin
    if (!FI_ENABLE) assume (!fi_fire);
    if (fi_fire) begin
        assume (!injected);
        assume (fi_index < FI_WIDTH);
        assume (cycle >= FI_FIRST && cycle <= FI_LAST);
    end
end
always @(posedge clk) begin
    if (reset_n) assert (bad == 0);
    cover (FI_ENABLE ? injected : (cycle == `COVER_CYCLE && completed));
end
`endif
