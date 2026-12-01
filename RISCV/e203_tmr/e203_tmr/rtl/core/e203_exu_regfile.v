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

module e203_exu_regfile(
`include "tmro_fi_core_ports.vh"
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
  input  rst_n
  );

  wire [`E203_XLEN-1:0] rf_r [`E203_RFREG_NUM-1:0];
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
            assign rf_r[i] = `E203_XLEN'b0;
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

            sirv_gnrl_ltch #(`E203_XLEN) rf_ltch (clk_rf_ltch[i], wbck_dest_dat_r, rf_r[i]);
          `else
            // HMR/TMR FI: mutate the normal next value, including a held register.
            // Restoration/normal write is selected before the SEU XOR.
`ifdef TMRO_BOARD_FI
            wire mutate = lab_fire && lab_domain==0 && rst_n && lab_reg==i;
            wire [31:0] normal_next = rf_wen[i] ? wbck_dest_dat : rf_r[i];
            wire [31:0] stored_next = normal_next ^ (mutate ? lab_mask : 32'b0);
            sirv_gnrl_dffl #(`E203_XLEN) rf_dffl (rf_wen[i]|mutate, stored_next, rf_r[i], clk);
`else
            sirv_gnrl_dffl #(`E203_XLEN) rf_dffl (rf_wen[i], wbck_dest_dat, rf_r[i], clk);
`endif
          `endif
        end

      end
  endgenerate

  assign read_src1_dat = rf_r[read_src1_idx];
  assign read_src2_dat = rf_r[read_src2_idx];

  assign x1_r = rf_r[1];

`ifdef TMRO_BOARD_FI
reg ack_q;
reg [4:0] index_q;
reg [31:0] pre_q;
always @(posedge clk or negedge rst_n) begin
  if(!rst_n) begin ack_q<=0;index_q<=0;pre_q<=0;end
  else begin
    ack_q<=lab_fire && lab_domain==0 && lab_reg!=0;
    if(lab_fire && lab_domain==0 && lab_reg!=0) begin
      index_q<=lab_reg;
      pre_q<=(wbck_dest_wen && wbck_dest_idx==lab_reg) ? wbck_dest_dat : rf_r[lab_reg];
    end
  end
end
assign lab_ack=ack_q;
assign lab_error=1'b0;
assign lab_pre=pre_q;
assign lab_post=rf_r[index_q];
assign lab_critical=(rf_r[26]==32'd1);
assign lab_boot=rf_r[24];
assign lab_ready=rf_r[25];
`endif
endmodule
