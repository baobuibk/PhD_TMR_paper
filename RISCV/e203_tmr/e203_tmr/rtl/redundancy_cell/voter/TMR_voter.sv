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

module TMR_voter #(
  parameter VoterType = 2
) (
  input  logic a_i,
  input  logic b_i,
  input  logic c_i,
  output logic majority_o
);

  if (VoterType == 0) begin : gen_classical_mv
    assign majority_o = (a_i & b_i) | (a_i & c_i) | (b_i & c_i);
  end else if (VoterType == 1) begin : gen_kp_mv
    logic n_1, n_2, p;
    assign n_1 = a_i ^ b_i;
    assign n_2 = b_i ^ c_i;
    assign p = n_1 & ~n_2;
    assign majority_o = p ? c_i : a_i;
  end else if (VoterType == 2) begin : gen_bn_mv
    logic n;
    assign n = a_i ^ b_i;
    assign majority_o = n ? c_i : b_i;
  end else begin : gen_unsupported
  end

endmodule
