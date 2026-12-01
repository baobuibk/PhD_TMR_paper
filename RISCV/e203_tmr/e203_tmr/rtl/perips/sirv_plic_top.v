/*
 Copyright 2018-2020 Nuclei System Technology, Inc.

 Licensed under the Apache License, Version 2.0 (the "License");
 you may not use this file except in compliance with the License.
 You may obtain a copy of the License at

     http://www.apache.org/licenses/LICENSE-2.0

  Unless required by applicable law or agreed to in writing, software
 distributed under the License is distributed on an "AS IS" BASIS,
 WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 See the License for the specific language governing permissions and
 limitations under the License.
 */
// Modified for the TMR E203 (fault-tolerant RISC-V thesis, 2026).

// The PLIC is triplicated by default. The unprotected single-core reference
// (TRIPLE_CASE) keeps one copy; E203_PLIC_SINGLE forces one copy for comparison.
`ifdef E203_PLIC_SINGLE
  `define E203_PLIC_TMR_DEFAULT 0
`elsif TRIPLE_CASE
  `define E203_PLIC_TMR_DEFAULT 0
`else
  `define E203_PLIC_TMR_DEFAULT 1
`endif

module sirv_plic_top #(
  // 1: three PLIC copies with voted state feedback and voted outputs
  parameter PLIC_TMR = `E203_PLIC_TMR_DEFAULT
)(
  input   clk,
  input   rst_n,

  input                      i_icb_cmd_valid,
  output                     i_icb_cmd_ready,
  input  [32-1:0]            i_icb_cmd_addr,
  input                      i_icb_cmd_read,
  input  [32-1:0]            i_icb_cmd_wdata,

  output                     i_icb_rsp_valid,
  input                      i_icb_rsp_ready,
  output [32-1:0]            i_icb_rsp_rdata,

  input   io_devices_0_0,
  input   io_devices_0_1,
  input   io_devices_0_2,
  input   io_devices_0_3,
  input   io_devices_0_4,
  input   io_devices_0_5,
  input   io_devices_0_6,
  input   io_devices_0_7,
  input   io_devices_0_8,
  input   io_devices_0_9,
  input   io_devices_0_10,
  input   io_devices_0_11,
  input   io_devices_0_12,
  input   io_devices_0_13,
  input   io_devices_0_14,
  input   io_devices_0_15,

  output  io_harts_0_0,

  output  io_claim_15,

  input   io_retract_15
);

wire plic_irq;
assign io_harts_0_0 = plic_irq;

localparam PLIC_IRQ_NUM = 17;
wire [PLIC_IRQ_NUM-1:0] plic_claim_irq;
assign io_claim_15 = plic_claim_irq[15];
wire [PLIC_IRQ_NUM-1:0] plic_retract_irq = {{(PLIC_IRQ_NUM-16){1'b0}}, io_retract_15, 15'b0};
wire [PLIC_IRQ_NUM-1:0] plic_irq_i = {

                  io_devices_0_15  ,
                  io_devices_0_14  ,
                  io_devices_0_13  ,
                  io_devices_0_12  ,
                  io_devices_0_11  ,
                  io_devices_0_10  ,

                  io_devices_0_9  ,
                  io_devices_0_8  ,
                  io_devices_0_7  ,
                  io_devices_0_6  ,
                  io_devices_0_5  ,
                  io_devices_0_4  ,
                  io_devices_0_3  ,
                  io_devices_0_2  ,
                  io_devices_0_1  ,
                  io_devices_0_0  ,

                  1'b0 };

localparam PLIC_STATE_W = 5*PLIC_IRQ_NUM + 32*(((PLIC_IRQ_NUM-1)/32)+1) + 3;
localparam PLIC_COPIES  = PLIC_TMR ? 3 : 1;

wire [PLIC_STATE_W-1:0] st    [0:PLIC_COPIES-1];
wire [PLIC_STATE_W-1:0] st_vote;
wire [PLIC_COPIES-1:0]  c_cmd_ready, c_rsp_valid, c_irq;
wire [31:0]             c_rdata [0:PLIC_COPIES-1];
wire [PLIC_IRQ_NUM-1:0] c_claim [0:PLIC_COPIES-1];

genvar c;
generate
  for (c = 0; c < PLIC_COPIES; c = c + 1) begin: g_copy
    // Replicas are logically identical: synthesis must not merge them.
    (* DONT_TOUCH = "yes", KEEP_HIERARCHY = "yes", syn_hier = "hard" *)
    sirv_plic_man #(
        .PLIC_PRIO_WIDTH   (3),
        .PLIC_IRQ_NUM      (PLIC_IRQ_NUM),
        .PLIC_IRQ_NUM_LOG2 (6),
        .PLIC_ICB_RSP_FLOP (1),
        .PLIC_IRQ_I_FLOP   (1),
        .PLIC_IRQ_O_FLOP   (1),
        .TMR_STATE         (PLIC_TMR)
    ) u_sirv_plic_man(
        .clk              (clk            ),
        .rst_n            (rst_n          ),

        .icb_cmd_valid  (i_icb_cmd_valid),
        .icb_cmd_addr   (i_icb_cmd_addr[24-1:0] ),
        .icb_cmd_read   (i_icb_cmd_read ),
        .icb_cmd_wdata  (i_icb_cmd_wdata),
        .icb_rsp_ready  (i_icb_rsp_ready),

        .icb_rsp_valid  (c_rsp_valid[c]),
        .icb_cmd_ready  (c_cmd_ready[c]),
        .icb_rsp_rdata  (c_rdata[c]),

        .plic_irq_i (plic_irq_i),
        .plic_irq_o (c_irq[c]   ),
        .o_claim_irq(c_claim[c]),
        .i_retract_irq(plic_retract_irq),

        .i_state_vote(st_vote),
        .o_state     (st[c])
    );
  end

  if (PLIC_TMR) begin: g_vote
    assign st_vote         = (st[0] & st[1]) | (st[0] & st[2]) | (st[1] & st[2]);
    assign i_icb_cmd_ready = (c_cmd_ready[0] & c_cmd_ready[1]) | (c_cmd_ready[0] & c_cmd_ready[2]) | (c_cmd_ready[1] & c_cmd_ready[2]);
    assign i_icb_rsp_valid = (c_rsp_valid[0] & c_rsp_valid[1]) | (c_rsp_valid[0] & c_rsp_valid[2]) | (c_rsp_valid[1] & c_rsp_valid[2]);
    assign i_icb_rsp_rdata = (c_rdata[0] & c_rdata[1]) | (c_rdata[0] & c_rdata[2]) | (c_rdata[1] & c_rdata[2]);
    assign plic_irq        = (c_irq[0] & c_irq[1]) | (c_irq[0] & c_irq[2]) | (c_irq[1] & c_irq[2]);
    assign plic_claim_irq  = (c_claim[0] & c_claim[1]) | (c_claim[0] & c_claim[2]) | (c_claim[1] & c_claim[2]);
  end
  else begin: g_single
    assign st_vote         = {PLIC_STATE_W{1'b0}};
    assign i_icb_cmd_ready = c_cmd_ready[0];
    assign i_icb_rsp_valid = c_rsp_valid[0];
    assign i_icb_rsp_rdata = c_rdata[0];
    assign plic_irq        = c_irq[0];
    assign plic_claim_irq  = c_claim[0];
  end
endgenerate

endmodule
