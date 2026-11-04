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

`ifdef E203_HAS_NICE
module e203_exu_nice(

  input  nice_i_xs_off,
  input  nice_i_valid,
  output nice_i_ready,
  input [`E203_XLEN-1:0]   nice_i_instr,
  input [`E203_XLEN-1:0]   nice_i_rs1,
  input [`E203_XLEN-1:0]   nice_i_rs2,

  input  [`E203_ITAG_WIDTH-1:0] nice_i_itag,
  output nice_o_longpipe,

  output                        nice_o_valid,
  input                         nice_o_ready,

  output                        nice_o_itag_valid,
  input                         nice_o_itag_ready,
  output [`E203_ITAG_WIDTH-1:0] nice_o_itag,

  input                          nice_rsp_multicyc_valid ,
  output                         nice_rsp_multicyc_ready ,

  output                         nice_req_valid,
  input                          nice_req_ready,
  output [`E203_XLEN-1:0]        nice_req_instr,
  output [`E203_XLEN-1:0]        nice_req_rs1,
  output [`E203_XLEN-1:0]        nice_req_rs2,

  input  clk,
  input  rst_n
  );

  wire  nice_i_hsked = nice_i_valid & nice_i_ready;

  wire   nice_req_valid_pos = nice_i_valid & nice_o_ready;
  assign nice_req_valid = ~nice_i_xs_off &  nice_req_valid_pos;

  wire   nice_req_ready_pos = nice_i_xs_off ? 1'b1 : nice_req_ready;

  assign nice_i_ready   = nice_req_ready_pos & nice_o_ready  ;

  assign nice_o_valid   = nice_i_valid   & nice_req_ready_pos;

  wire   fifo_o_vld;
  assign nice_rsp_multicyc_ready = nice_o_itag_ready & fifo_o_vld;

  assign nice_req_instr = nice_i_instr;
  assign nice_req_rs1 = nice_i_rs1;
  assign nice_req_rs2 = nice_i_rs2;

  assign nice_o_longpipe = ~nice_i_xs_off;

 wire itag_fifo_wen = nice_o_longpipe & (nice_req_valid & nice_req_ready);
 wire itag_fifo_ren = nice_rsp_multicyc_valid & nice_rsp_multicyc_ready;

wire          fifo_i_vld  = itag_fifo_wen;
wire          fifo_i_rdy;
wire [`E203_ITAG_WIDTH-1:0] fifo_i_dat = nice_i_itag;

wire          fifo_o_rdy = itag_fifo_ren;
wire [`E203_ITAG_WIDTH-1:0] fifo_o_dat;
assign nice_o_itag_valid = fifo_o_vld & nice_rsp_multicyc_valid;

assign nice_o_itag = fifo_o_dat;

 sirv_gnrl_fifo # (
       .DP(4),
       .DW(`E203_ITAG_WIDTH),
       .CUT_READY(1)
  ) u_nice_itag_fifo(
    .i_vld   (fifo_i_vld),
    .i_rdy   (fifo_i_rdy),
    .i_dat   (fifo_i_dat),
    .o_vld   (fifo_o_vld),
    .o_rdy   (fifo_o_rdy),
    .o_dat   (fifo_o_dat),
    .clk     (clk  ),
    .rst_n   (rst_n)
  );

endmodule
`endif
