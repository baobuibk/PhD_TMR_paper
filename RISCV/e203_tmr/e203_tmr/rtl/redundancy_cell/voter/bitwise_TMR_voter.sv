// Copyright 2020 ETH Zurich and University of Bologna.
// Copyright and related rights are licensed under the Solderpad Hardware
// License, Version 0.51 (the "License"); you may not use this file except in
// compliance with the License.  You may obtain a copy of the License at
// http://solderpad.org/licenses/SHL-0.51. Unless required by applicable law
// or agreed to in writing, software, hardware and materials distributed under
// this License is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR
// CONDITIONS OF ANY KIND, either express or implied. See the License for the
// specific language governing permissions and limitations under the License.
//

module bitwise_TMR_voter #(
  parameter DataWidth = 32,
  parameter VoterType = 2
) (
  input  wire [DataWidth-1:0] a_i,
  input  wire [DataWidth-1:0] b_i,
  input  wire [DataWidth-1:0] c_i,
  output reg [DataWidth-1:0] majority_o,
  output reg                 error_o,
  output reg [          2:0] error_cba_o
);

  wire [DataWidth-1:0] err_a_all, err_b_all, err_c_all;
  genvar i;
  generate
  for (i = 0; i < DataWidth; i=i+1) begin : gen_bit_voters
    TMR_voter_detect #(
      .VoterType ( VoterType )
    ) i_voter (
      .a_i (a_i[i]),
      .b_i (b_i[i]),
      .c_i (c_i[i]),
      .majority_o ( majority_o[i] ),
      .error_cba_o( { err_c_all[i], err_b_all[i], err_a_all[i] } )
    );
  end
  endgenerate
  assign error_cba_o[0] = |err_a_all;
  assign error_cba_o[1] = |err_b_all;
  assign error_cba_o[2] = |err_c_all;

  TMR_voter #(
    .VoterType(0)
  ) i_triple_mismatch (
    .a_i(error_cba_o[0]),
    .b_i(error_cba_o[1]),
    .c_i(error_cba_o[2]),
    .majority_o (error_o)
  );

endmodule
