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

module sirv_sim_ram
#(parameter DP = 512,
  parameter ECC_ENABLE = 0,
  parameter FORCE_X2ZERO = 0,
  parameter DW = 32,
  parameter MW = 4,
  parameter AW = 32
)
(
  input             clk,
  input             ecc_raw,
  output            ecc_single,
  output            ecc_double,
  input  [DW-1  :0] din,
  input  [AW-1  :0] addr,
  input             cs,
  input             we,
  input  [MW-1:0]   wem,
  output [DW-1:0]   dout
);

    reg [DW-1:0] mem_r [0:DP-1];
    reg [AW-1:0] addr_r;
    wire [MW-1:0] wen;
    wire ren;

    assign ren = cs & (~we);
    assign wen = ({MW{cs & we}} & wem);

    genvar i;

    always @(posedge clk)
    begin
        if (ren) begin
            addr_r <= addr;
        end
    end

    generate
      for (i = 0; i < MW; i = i+1) begin :mem
        if((8*i+8) > DW ) begin: last
          always @(posedge clk) begin
            if (wen[i]) begin
               mem_r[addr][DW-1:8*i] <= din[DW-1:8*i];
            end
          end
        end
        else begin: non_last
          always @(posedge clk) begin
            if (wen[i]) begin
               mem_r[addr][8*i+7:8*i] <= din[8*i+7:8*i];
            end
          end
        end
      end
    endgenerate

  // HMR/TMR: extended Hamming (13,8) per byte. No shared RMW is needed
  // for masked stores. ecc_raw is restricted to the quiesced laboratory port:
  // it reads physical data and mutates data without regenerating check bits.
  function [4:0] ecc_encode;
    input [7:0] data;
    reg [3:0] parity;
    begin
      // Hamming data positions: 3,5,6,7,9,10,11,12.
      parity[0]=data[0]^data[1]^data[3]^data[4]^data[6];
      parity[1]=data[0]^data[2]^data[3]^data[5]^data[6];
      parity[2]=data[1]^data[2]^data[3]^data[7];
      parity[3]=data[4]^data[5]^data[6]^data[7];
      ecc_encode={((^data)^(^parity)),parity};
    end
  endfunction

  // Return {uncorrectable, corrected, data}. SECDED guarantees apply to
  // at most two flipped bits per 13-bit byte codeword, not arbitrary MBUs.
  function [9:0] ecc_decode;
    input [7:0] data;
    input [4:0] check;
    reg [4:0] expected;
    reg [3:0] syndrome;
    reg overall, single_error, double_error;
    reg [7:0] corrected;
    begin
      expected=ecc_encode(data);
      syndrome=expected[3:0]^check[3:0];
      overall=(^data)^(^check);
      single_error=overall && syndrome<=12;
      double_error=(syndrome!=0 && !overall) || (overall && syndrome>12);
      corrected=data;
      if(single_error)begin
        case(syndrome)
          3:corrected[0]=~data[0];
          5:corrected[1]=~data[1];
          6:corrected[2]=~data[2];
          7:corrected[3]=~data[3];
          9:corrected[4]=~data[4];
          10:corrected[5]=~data[5];
          11:corrected[6]=~data[6];
          12:corrected[7]=~data[7];
          default: ; // Hamming/overall parity bit; payload is unchanged.
        endcase
      end
      ecc_decode={double_error,single_error,corrected};
    end
  endfunction

  wire [DW-1:0] dout_pre;
  generate if (ECC_ENABLE) begin: gen_ecc
    reg [5*MW-1:0] check_r [0:DP-1];
    wire [MW-1:0] single_byte, double_byte;
    for (genvar lane=0; lane<MW; lane=lane+1) begin: byte_ecc
      always @(posedge clk)
        if (wen[lane] && !ecc_raw)
          check_r[addr][5*lane+:5] <= ecc_encode(din[8*lane+:8]);
      wire [9:0] decoded;
      assign decoded=ecc_decode(mem_r[addr_r][8*lane+:8],check_r[addr_r][5*lane+:5]);
      assign dout_pre[8*lane+:8]=ecc_raw ? mem_r[addr_r][8*lane+:8] : decoded[7:0];
      assign single_byte[lane]=decoded[8];
      assign double_byte[lane]=decoded[9];
    end
    assign ecc_single=!ecc_raw && (|single_byte);
    assign ecc_double=!ecc_raw && (|double_byte);
  end else begin: gen_no_ecc
    assign dout_pre=mem_r[addr_r];
    assign ecc_single=1'b0;
    assign ecc_double=1'b0;
  end endgenerate

  generate
   if(FORCE_X2ZERO == 1) begin: force_x_to_zero
      for (i = 0; i < DW; i = i+1) begin:force_x_gen
          `ifndef SYNTHESIS
         assign dout[i] = (dout_pre[i] === 1'bx) ? 1'b0 : dout_pre[i];
          `else
         assign dout[i] = dout_pre[i];
          `endif
      end
   end
   else begin:no_force_x_to_zero
     assign dout = dout_pre;
   end
  endgenerate

endmodule
