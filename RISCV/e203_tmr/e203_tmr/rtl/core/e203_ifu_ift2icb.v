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

`include "e203_defines.v"

module e203_ifu_ift2icb(

  input  itcm_nohold,

  input  ifu_req_valid,
  output ifu_req_ready,

  input  [`E203_PC_SIZE-1:0] ifu_req_pc,
  input  ifu_req_seq,
  input  ifu_req_seq_rv32,
  input  [`E203_PC_SIZE-1:0] ifu_req_last_pc,

  output ifu_rsp_valid,
  input  ifu_rsp_ready,
  output ifu_rsp_err,

  output [32-1:0] ifu_rsp_instr,

  `ifdef E203_HAS_ITCM

  input [`E203_ADDR_SIZE-1:0] itcm_region_indic,

  output ifu2itcm_icb_cmd_valid,
  input  ifu2itcm_icb_cmd_ready,

  output [`E203_ITCM_ADDR_WIDTH-1:0]   ifu2itcm_icb_cmd_addr,

  input  ifu2itcm_icb_rsp_valid,
  output ifu2itcm_icb_rsp_ready,
  input  ifu2itcm_icb_rsp_err,

  input  [`E203_ITCM_DATA_WIDTH-1:0] ifu2itcm_icb_rsp_rdata,

  `endif

  `ifdef E203_HAS_MEM_ITF

  output ifu2biu_icb_cmd_valid,
  input  ifu2biu_icb_cmd_ready,

  output [`E203_ADDR_SIZE-1:0]   ifu2biu_icb_cmd_addr,

  input  ifu2biu_icb_rsp_valid,
  output ifu2biu_icb_rsp_ready,
  input  ifu2biu_icb_rsp_err,

  input  [`E203_SYSMEM_DATA_WIDTH-1:0] ifu2biu_icb_rsp_rdata,

  `endif

  `ifdef E203_HAS_ITCM
  input  ifu2itcm_holdup,

  `endif

  input  clk,
  input  rst_n
  );

`ifndef E203_HAS_ITCM
  `ifndef E203_HAS_MEM_ITF
    !!! ERROR: There is no ITCM and no System interface, where to fetch the instructions? must be wrong configuration.
  `endif
`endif

  wire i_ifu_rsp_valid;
  wire i_ifu_rsp_ready;
  wire i_ifu_rsp_err;
  wire [`E203_INSTR_SIZE-1:0] i_ifu_rsp_instr;
  wire [`E203_INSTR_SIZE+1-1:0]ifu_rsp_bypbuf_i_data;
  wire [`E203_INSTR_SIZE+1-1:0]ifu_rsp_bypbuf_o_data;

  assign ifu_rsp_bypbuf_i_data = {
                          i_ifu_rsp_err,
                          i_ifu_rsp_instr
                          };

  assign {
                          ifu_rsp_err,
                          ifu_rsp_instr
                          } = ifu_rsp_bypbuf_o_data;

  sirv_gnrl_bypbuf # (
    .DP(1),
    .DW(`E203_INSTR_SIZE+1)
  ) u_e203_ifetch_rsp_bypbuf(
      .i_vld   (i_ifu_rsp_valid),
      .i_rdy   (i_ifu_rsp_ready),

      .o_vld   (ifu_rsp_valid),
      .o_rdy   (ifu_rsp_ready),

      .i_dat   (ifu_rsp_bypbuf_i_data),
      .o_dat   (ifu_rsp_bypbuf_o_data),

      .clk     (clk  ),
      .rst_n   (rst_n)
  );

  `ifdef E203_HAS_ITCM
  wire ifu_req_pc2itcm = (ifu_req_pc[`E203_ITCM_BASE_REGION] == itcm_region_indic[`E203_ITCM_BASE_REGION]);
  `endif

  `ifdef E203_HAS_MEM_ITF
  wire ifu_req_pc2mem = 1'b1
            `ifdef E203_HAS_ITCM
              & ~(ifu_req_pc2itcm)
            `endif
              ;
  `endif

  wire ifu_req_lane_cross = 1'b0
                    `ifdef E203_HAS_ITCM
                         | (
                            ifu_req_pc2itcm
                         `ifdef E203_ITCM_DATA_WIDTH_IS_32
                            & (ifu_req_pc[1] == 1'b1)
                         `endif
                         `ifdef E203_ITCM_DATA_WIDTH_IS_64
                            & (ifu_req_pc[2:1] == 2'b11)
                         `endif
                           )
                    `endif
                    `ifdef E203_HAS_MEM_ITF
                         | (
                            ifu_req_pc2mem
                         `ifdef E203_SYSMEM_DATA_WIDTH_IS_32
                            & (ifu_req_pc[1] == 1'b1)
                         `endif
                         `ifdef E203_SYSMEM_DATA_WIDTH_IS_64
                            & (ifu_req_pc[2:1] == 2'b11)
                         `endif
                           )
                    `endif
                    ;

  wire ifu_req_lane_begin = 1'b0
                    `ifdef E203_HAS_ITCM
                         | (
                            ifu_req_pc2itcm
                         `ifdef E203_ITCM_DATA_WIDTH_IS_32
                            & (ifu_req_pc[1] == 1'b0)
                         `endif
                         `ifdef E203_ITCM_DATA_WIDTH_IS_64
                            & (ifu_req_pc[2:1] == 2'b00)
                         `endif
                           )
                    `endif
                    `ifdef E203_HAS_MEM_ITF
                         | (
                            ifu_req_pc2mem
                         `ifdef E203_SYSMEM_DATA_WIDTH_IS_32
                            & (ifu_req_pc[1] == 1'b0)
                         `endif
                         `ifdef E203_SYSMEM_DATA_WIDTH_IS_64
                            & (ifu_req_pc[2:1] == 2'b00)
                         `endif
                           )
                    `endif
                    ;

  wire req_lane_cross_r;
  wire ifu_req_lane_same = ifu_req_seq & (ifu_req_lane_begin ? req_lane_cross_r : 1'b1);

  wire ifu_req_lane_holdup = 1'b0
            `ifdef E203_HAS_ITCM
            | (ifu_req_pc2itcm & ifu2itcm_holdup & (~itcm_nohold))
            `endif
            ;

  wire ifu_req_hsked = ifu_req_valid & ifu_req_ready;
  wire i_ifu_rsp_hsked = i_ifu_rsp_valid & i_ifu_rsp_ready;
  wire ifu_icb_cmd_valid;
  wire ifu_icb_cmd_ready;
  wire ifu_icb_cmd_hsked = ifu_icb_cmd_valid & ifu_icb_cmd_ready;
  wire ifu_icb_rsp_valid;
  wire ifu_icb_rsp_ready;
  wire ifu_icb_rsp_hsked = ifu_icb_rsp_valid & ifu_icb_rsp_ready;

  wire req_need_2uop_r;
  wire req_need_0uop_r;

  localparam ICB_STATE_WIDTH  = 2;

  localparam ICB_STATE_IDLE = 2'd0;

  localparam ICB_STATE_1ST  = 2'd1;

  localparam ICB_STATE_WAIT2ND  = 2'd2;

  localparam ICB_STATE_2ND  = 2'd3;

  wire [ICB_STATE_WIDTH-1:0] icb_state_nxt;
  wire [ICB_STATE_WIDTH-1:0] icb_state_r;
  wire icb_state_ena;
  wire [ICB_STATE_WIDTH-1:0] state_idle_nxt   ;
  wire [ICB_STATE_WIDTH-1:0] state_1st_nxt    ;
  wire [ICB_STATE_WIDTH-1:0] state_wait2nd_nxt;
  wire [ICB_STATE_WIDTH-1:0] state_2nd_nxt    ;
  wire state_idle_exit_ena     ;
  wire state_1st_exit_ena      ;
  wire state_wait2nd_exit_ena  ;
  wire state_2nd_exit_ena      ;

  wire icb_sta_is_idle    = (icb_state_r == ICB_STATE_IDLE   );
  wire icb_sta_is_1st     = (icb_state_r == ICB_STATE_1ST    );
  wire icb_sta_is_wait2nd = (icb_state_r == ICB_STATE_WAIT2ND);
  wire icb_sta_is_2nd     = (icb_state_r == ICB_STATE_2ND    );

  assign state_idle_exit_ena = icb_sta_is_idle & ifu_req_hsked;
  assign state_idle_nxt      = ICB_STATE_1ST;

  wire ifu_icb_rsp2leftover;
  assign state_1st_exit_ena  = icb_sta_is_1st & (
                ifu_icb_rsp2leftover ? ifu_icb_rsp_hsked : i_ifu_rsp_hsked);
  assign state_1st_nxt     =
                (

                  (req_need_2uop_r & (~ifu_icb_cmd_ready)) ?  ICB_STATE_WAIT2ND

                  : (req_need_2uop_r & (ifu_icb_cmd_ready)) ?  ICB_STATE_2ND

                  :  ifu_req_hsked  ?  ICB_STATE_1ST
                                    : ICB_STATE_IDLE
                ) ;

  assign state_wait2nd_exit_ena = icb_sta_is_wait2nd &  ifu_icb_cmd_ready;
  assign state_wait2nd_nxt      = ICB_STATE_2ND;

  assign state_2nd_exit_ena     =  icb_sta_is_2nd &  i_ifu_rsp_hsked;
  assign state_2nd_nxt          =
                (

                  ifu_req_hsked  ?  ICB_STATE_1ST :

                      ICB_STATE_IDLE
                );

  assign icb_state_ena =
            state_idle_exit_ena | state_1st_exit_ena | state_wait2nd_exit_ena | state_2nd_exit_ena;

  assign icb_state_nxt =
              ({ICB_STATE_WIDTH{state_idle_exit_ena   }} & state_idle_nxt   )
            | ({ICB_STATE_WIDTH{state_1st_exit_ena    }} & state_1st_nxt    )
            | ({ICB_STATE_WIDTH{state_wait2nd_exit_ena}} & state_wait2nd_nxt)
            | ({ICB_STATE_WIDTH{state_2nd_exit_ena    }} & state_2nd_nxt    )
              ;

  sirv_gnrl_dfflr #(ICB_STATE_WIDTH) icb_state_dfflr (icb_state_ena, icb_state_nxt, icb_state_r, clk, rst_n);

  wire req_same_cross_holdup_r;

  wire req_same_cross_holdup = ifu_req_lane_same & ifu_req_lane_cross & ifu_req_lane_holdup;
  wire req_need_2uop         = (  ifu_req_lane_same  & ifu_req_lane_cross & (~ifu_req_lane_holdup))
                             | ((~ifu_req_lane_same) & ifu_req_lane_cross);
  wire req_need_0uop         = ifu_req_lane_same & (~ifu_req_lane_cross) & ifu_req_lane_holdup;

  sirv_gnrl_dfflr #(1) req_same_cross_holdup_dfflr (ifu_req_hsked, req_same_cross_holdup, req_same_cross_holdup_r, clk, rst_n);
  sirv_gnrl_dfflr #(1) req_need_2uop_dfflr         (ifu_req_hsked, req_need_2uop,         req_need_2uop_r,         clk, rst_n);
  sirv_gnrl_dfflr #(1) req_need_0uop_dfflr         (ifu_req_hsked, req_need_0uop,         req_need_0uop_r,         clk, rst_n);
  sirv_gnrl_dfflr #(1) req_lane_cross_dfflr        (ifu_req_hsked, ifu_req_lane_cross,    req_lane_cross_r,        clk, rst_n);

  wire [`E203_PC_SIZE-1:0] ifu_icb_cmd_addr;
  `ifdef E203_HAS_ITCM
  wire ifu_icb_cmd2itcm;
  wire icb_cmd2itcm_r;
  sirv_gnrl_dfflr #(1) icb2itcm_dfflr(ifu_icb_cmd_hsked, ifu_icb_cmd2itcm, icb_cmd2itcm_r, clk, rst_n);
  `endif
  `ifdef E203_HAS_MEM_ITF
  wire ifu_icb_cmd2biu ;
  wire icb_cmd2biu_r;
  sirv_gnrl_dfflr #(1) icb2mem_dfflr (ifu_icb_cmd_hsked, ifu_icb_cmd2biu , icb_cmd2biu_r,  clk, rst_n);
  `endif
  wire icb_cmd_addr_2_1_ena = ifu_icb_cmd_hsked | ifu_req_hsked;
  wire [1:0] icb_cmd_addr_2_1_r;
  sirv_gnrl_dffl #(2)icb_addr_2_1_dffl(icb_cmd_addr_2_1_ena, ifu_icb_cmd_addr[2:1], icb_cmd_addr_2_1_r, clk);

  wire leftover_ena;
  wire [15:0] leftover_nxt;
  wire [15:0] leftover_r;
  wire leftover_err_nxt;
  wire leftover_err_r;

  wire holdup2leftover_sel = req_same_cross_holdup;
  wire holdup2leftover_ena = ifu_req_hsked & holdup2leftover_sel;
  wire [15:0]  put2leftover_data = 16'b0

                     `ifdef E203_HAS_ITCM
                      | ({16{icb_cmd2itcm_r}} & ifu2itcm_icb_rsp_rdata[`E203_ITCM_DATA_WIDTH-1:`E203_ITCM_DATA_WIDTH-16])
                     `endif
                     `ifdef E203_HAS_MEM_ITF
                      | ({16{icb_cmd2biu_r}} & ifu2biu_icb_rsp_rdata [`E203_SYSMEM_DATA_WIDTH-1:`E203_SYSMEM_DATA_WIDTH-16])
                     `endif
                      ;

  wire uop1st2leftover_sel = ifu_icb_rsp2leftover;
  wire uop1st2leftover_ena = ifu_icb_rsp_hsked & uop1st2leftover_sel;

  wire uop1st2leftover_err = 1'b0
                     `ifdef E203_HAS_ITCM
                      | (icb_cmd2itcm_r & ifu2itcm_icb_rsp_err)
                     `endif
                     `ifdef E203_HAS_MEM_ITF
                      | (icb_cmd2biu_r & ifu2biu_icb_rsp_err)
                     `endif
                      ;

  assign leftover_ena = holdup2leftover_ena
                      | uop1st2leftover_ena;

  assign leftover_nxt =

                        put2leftover_data[15:0]
                      ;

  assign leftover_err_nxt =
                        (holdup2leftover_sel & 1'b0)
                      | (uop1st2leftover_sel & uop1st2leftover_err)
                      ;

  sirv_gnrl_dffl #(16) leftover_dffl     (leftover_ena, leftover_nxt,     leftover_r,     clk);
  sirv_gnrl_dfflr #(1) leftover_err_dfflr(leftover_ena, leftover_err_nxt, leftover_err_r, clk, rst_n);

  wire rsp_instr_sel_leftover = (   icb_sta_is_1st
                                  & req_same_cross_holdup_r
                                )
                              | icb_sta_is_2nd;

  wire rsp_instr_sel_icb_rsp = ~rsp_instr_sel_leftover;

  wire [16-1:0] ifu_icb_rsp_rdata_lsb16 = 16'b0
                     `ifdef E203_HAS_ITCM
                       | ({16{icb_cmd2itcm_r}} & ifu2itcm_icb_rsp_rdata[15:0])
                     `endif
                     `ifdef E203_HAS_MEM_ITF
                       | ({16{icb_cmd2biu_r}}  & ifu2biu_icb_rsp_rdata[15:0])
                     `endif
                        ;

  `ifdef E203_HAS_ITCM
  wire[31:0] ifu2itcm_icb_rsp_instr =
     `ifdef E203_ITCM_DATA_WIDTH_IS_32
                    ifu2itcm_icb_rsp_rdata;
     `else
        `ifdef E203_ITCM_DATA_WIDTH_IS_64
                    ({32{icb_cmd_addr_2_1_r == 2'b00}} & ifu2itcm_icb_rsp_rdata[31: 0])
                  | ({32{icb_cmd_addr_2_1_r == 2'b01}} & ifu2itcm_icb_rsp_rdata[47:16])
                  | ({32{icb_cmd_addr_2_1_r == 2'b10}} & ifu2itcm_icb_rsp_rdata[63:32])
                     ;
        `else
            !!! ERROR: There must be something wrong, we dont support the width
            other than 32bits and 64bits, leave this message to catch this error by
            compilation message.
        `endif
     `endif
  `endif

  `ifdef E203_HAS_MEM_ITF
  wire[31:0] ifu2biu_icb_rsp_instr =
     `ifdef E203_SYSMEM_DATA_WIDTH_IS_32
                    ifu2biu_icb_rsp_rdata;
     `else
        `ifdef E203_SYSMEM_DATA_WIDTH_IS_64
                    ({32{icb_cmd_addr_2_1_r == 2'b00}} & ifu2biu_icb_rsp_rdata[31: 0])
                    ({32{icb_cmd_addr_2_1_r == 2'b01}} & ifu2biu_icb_rsp_rdata[47:16])
                    ({32{icb_cmd_addr_2_1_r == 2'b10}} & ifu2biu_icb_rsp_rdata[63:32])
                     ;
        `else
            !!! ERROR: There must be something wrong, we dont support the width
            other than 32bits and 64bits, leave this message to catch this error by
            compilation message.
        `endif
     `endif
  `endif

  wire [32-1:0] ifu_icb_rsp_instr = 32'b0
                     `ifdef E203_HAS_ITCM
                       | ({32{icb_cmd2itcm_r}} & ifu2itcm_icb_rsp_instr)
                     `endif
                     `ifdef E203_HAS_MEM_ITF
                       | ({32{icb_cmd2biu_r}}  & ifu2biu_icb_rsp_instr)
                     `endif
                        ;

  wire ifu_icb_rsp_err = 1'b0
                     `ifdef E203_HAS_ITCM
                       | (icb_cmd2itcm_r & ifu2itcm_icb_rsp_err)
                     `endif
                     `ifdef E203_HAS_MEM_ITF
                       | (icb_cmd2biu_r  & ifu2biu_icb_rsp_err)
                     `endif
                        ;

  assign i_ifu_rsp_instr =
              ({32{rsp_instr_sel_leftover}} & {ifu_icb_rsp_rdata_lsb16, leftover_r})
            | ({32{rsp_instr_sel_icb_rsp }} & ifu_icb_rsp_instr);
  assign i_ifu_rsp_err =
              (rsp_instr_sel_leftover & (|{ifu_icb_rsp_err, leftover_err_r}))
            | (rsp_instr_sel_icb_rsp  & ifu_icb_rsp_err);

  wire holdup_gen_fake_rsp_valid = icb_sta_is_1st & req_need_0uop_r;

  assign ifu_icb_rsp2leftover = req_need_2uop_r & icb_sta_is_1st;
  wire ifu_icb_rsp2ir_ready;

  wire ifu_icb_rsp2ir_valid = ifu_icb_rsp2leftover ? 1'b0 : ifu_icb_rsp_valid;
  assign ifu_icb_rsp_ready  = ifu_icb_rsp2leftover ? 1'b1 : ifu_icb_rsp2ir_ready;

  assign i_ifu_rsp_valid = holdup_gen_fake_rsp_valid | ifu_icb_rsp2ir_valid;
  assign ifu_icb_rsp2ir_ready = i_ifu_rsp_ready;

  assign ifu_icb_rsp_valid = 1'b0
                     `ifdef E203_HAS_ITCM
                       | (icb_cmd2itcm_r & ifu2itcm_icb_rsp_valid)
                     `endif
                     `ifdef E203_HAS_MEM_ITF
                       | (icb_cmd2biu_r  & ifu2biu_icb_rsp_valid)
                     `endif
                        ;

  wire ifu_req_valid_pos;
  assign ifu_icb_cmd_valid =
                   (ifu_req_valid_pos & (~req_need_0uop))
                 | (
                     req_need_2uop_r &
                     (
                         ((icb_sta_is_1st & ifu_icb_rsp_hsked)
                       |  icb_sta_is_wait2nd)
                     )
                   )
                     ;

  wire icb_addr_sel_1stnxtalgn = holdup2leftover_sel;

  wire icb_addr_sel_2ndnxtalgn = req_need_2uop_r &
                     (
                          icb_sta_is_1st
                       |  icb_sta_is_wait2nd
                     );

  wire icb_addr_sel_cur = (~icb_addr_sel_1stnxtalgn) & (~icb_addr_sel_2ndnxtalgn);

  wire [`E203_PC_SIZE-1:0] nxtalgn_plus_offset =
               icb_addr_sel_2ndnxtalgn ? `E203_PC_SIZE'd2 :
               ifu_req_seq_rv32        ? `E203_PC_SIZE'd6 :
                                         `E203_PC_SIZE'd4;

  wire [`E203_PC_SIZE-1:0] icb_algn_nxt_lane_addr = ifu_req_last_pc + nxtalgn_plus_offset;

  assign ifu_icb_cmd_addr =
      ({`E203_PC_SIZE{icb_addr_sel_1stnxtalgn | icb_addr_sel_2ndnxtalgn}} & icb_algn_nxt_lane_addr)
    | ({`E203_PC_SIZE{icb_addr_sel_cur}} & ifu_req_pc);

  wire ifu_req_ready_condi =
                (
                    icb_sta_is_idle
                  | ((~req_need_2uop_r) & icb_sta_is_1st & i_ifu_rsp_hsked)
                  | (  req_need_2uop_r  & icb_sta_is_2nd & i_ifu_rsp_hsked)
                );
  assign ifu_req_ready     = ifu_icb_cmd_ready & ifu_req_ready_condi;
  assign ifu_req_valid_pos = ifu_req_valid     & ifu_req_ready_condi;

  `ifdef E203_HAS_ITCM
  assign ifu_icb_cmd2itcm = (ifu_icb_cmd_addr[`E203_ITCM_BASE_REGION] == itcm_region_indic[`E203_ITCM_BASE_REGION]);

  assign ifu2itcm_icb_cmd_valid = ifu_icb_cmd_valid & ifu_icb_cmd2itcm;
  assign ifu2itcm_icb_cmd_addr = ifu_icb_cmd_addr[`E203_ITCM_ADDR_WIDTH-1:0];

  assign ifu2itcm_icb_rsp_ready = ifu_icb_rsp_ready;
  `endif

  `ifdef E203_HAS_MEM_ITF
  assign ifu_icb_cmd2biu = 1'b1
            `ifdef E203_HAS_ITCM
              & ~(ifu_icb_cmd2itcm)
            `endif
              ;
  wire ifu2biu_icb_cmd_valid_pre  = ifu_icb_cmd_valid & ifu_icb_cmd2biu;
  wire [`E203_ADDR_SIZE-1:0]   ifu2biu_icb_cmd_addr_pre = ifu_icb_cmd_addr[`E203_ADDR_SIZE-1:0];

  assign ifu2biu_icb_rsp_ready = ifu_icb_rsp_ready;

  wire ifu2biu_icb_cmd_ready_pre;
  `endif

  assign ifu_icb_cmd_ready = 1'b0
    `ifdef E203_HAS_ITCM
        | (ifu_icb_cmd2itcm & ifu2itcm_icb_cmd_ready)
    `endif
    `ifdef E203_HAS_MEM_ITF
        | (ifu_icb_cmd2biu  & ifu2biu_icb_cmd_ready_pre )
    `endif
        ;

    `ifdef E203_HAS_MEM_ITF

     assign ifu2biu_icb_cmd_addr      = ifu2biu_icb_cmd_addr_pre;
     assign ifu2biu_icb_cmd_valid     = ifu2biu_icb_cmd_valid_pre;
     assign ifu2biu_icb_cmd_ready_pre = ifu2biu_icb_cmd_ready;
    `endif

endmodule
