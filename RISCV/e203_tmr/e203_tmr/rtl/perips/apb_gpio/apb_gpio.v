// Copyright 2017 ETH Zurich and University of Bologna.
// -- Adaptable modifications made for hbirdv2 SoC. --
// Copyright 2020 Nuclei System Technology, Inc.
// Copyright and related rights are licensed under the Solderpad Hardware
// License, Version 0.51 (the “License”); you may not use this file except in
// compliance with the License.  You may obtain a copy of the License at
// http://solderpad.org/licenses/SHL-0.51. Unless required by applicable law
// or agreed to in writing, software, hardware and materials distributed under
// this License is distributed on an “AS IS” BASIS, WITHOUT WARRANTIES OR
// CONDITIONS OF ANY KIND, either express or implied. See the License for the
// specific language governing permissions and limitations under the License.

`define REG_PADDIR      4'b0000
`define REG_PADIN       4'b0001
`define REG_PADOUT      4'b0010
`define REG_INTEN       4'b0011
`define REG_INTTYPE0    4'b0100
`define REG_INTTYPE1    4'b0101
`define REG_INTSTATUS   4'b0110
`define REG_IOFCFG      4'b0111

`define REG_PADCFG0     4'b1000
`define REG_PADCFG1     4'b1001
`define REG_PADCFG2     4'b1010
`define REG_PADCFG3     4'b1011
`define REG_PADCFG4     4'b1100
`define REG_PADCFG5     4'b1101
`define REG_PADCFG6     4'b1110
`define REG_PADCFG7     4'b1111

module apb_gpio
#(
    parameter APB_ADDR_WIDTH = 12
)
(
    input  wire                        HCLK,
    input  wire                        HRESETn,
    input  wire [APB_ADDR_WIDTH - 1:0] PADDR,
    input  wire [31:0]                 PWDATA,
    input  wire                        PWRITE,
    input  wire                        PSEL,
    input  wire                        PENABLE,
    output reg  [31:0]                 PRDATA,
    output wire                        PREADY,
    output wire                        PSLVERR,

    input  wire [31:0]                 gpio_in,
    output wire [31:0]                 gpio_in_sync,
    output wire [31:0]                 gpio_out,
    output wire [31:0]                 gpio_dir,
    output reg  [191:0]                gpio_padcfg,
    output wire [31:0]                 gpio_iof,
    output reg                         interrupt
);

    reg [31:0]  r_gpio_inten;
    reg [31:0]  r_gpio_inttype0;
    reg [31:0]  r_gpio_inttype1;
    reg [31:0]  r_gpio_out;
    reg [31:0]  r_gpio_dir;
    reg [31:0]  r_gpio_sync0;
    reg [31:0]  r_gpio_sync1;
    reg [31:0]  r_gpio_in;
    reg [31:0]  r_iofcfg;
    wire [31:0] s_gpio_rise;
    wire [31:0] s_gpio_fall;
    wire [31:0] s_is_int_rise;
    wire [31:0] s_is_int_fall;
    wire [31:0] s_is_int_lev0;
    wire [31:0] s_is_int_lev1;
    wire [31:0] s_is_int_all;
    wire        s_rise_int;

    wire [3:0]  s_apb_addr;
    reg [31:0]  r_status;

    assign s_apb_addr    = PADDR[5:2];
    assign gpio_in_sync  = r_gpio_sync1;
    assign s_gpio_rise   = r_gpio_sync1 & ~r_gpio_in;
    assign s_gpio_fall   = ~r_gpio_sync1 & r_gpio_in;

    assign s_is_int_rise = (r_gpio_inttype1 & ~r_gpio_inttype0) & s_gpio_rise;
    assign s_is_int_fall = (r_gpio_inttype1 & r_gpio_inttype0) & s_gpio_fall;
    assign s_is_int_lev0 = (~r_gpio_inttype1 & r_gpio_inttype0) & ~r_gpio_in;
    assign s_is_int_lev1 = (~r_gpio_inttype1 & ~r_gpio_inttype0) & r_gpio_in;

    assign s_is_int_all  = r_gpio_inten & (((s_is_int_rise | s_is_int_fall) | s_is_int_lev0) | s_is_int_lev1);

    assign s_rise_int    = |s_is_int_all;

    always @(posedge HCLK or negedge HRESETn) begin
        if (~HRESETn) begin
            interrupt <= 1'b0;
            r_status  <= 'h0;
	end else if (!interrupt && s_rise_int) begin
            interrupt <= 1'b1;
            r_status  <= s_is_int_all;
	end else if ((((interrupt && PSEL) && PENABLE) && !PWRITE) && (s_apb_addr == `REG_INTSTATUS)) begin
            interrupt <= 1'b0;
            r_status  <= 'h0;
        end
    end

    always @(posedge HCLK or negedge HRESETn) begin
        if (~HRESETn) begin
            r_gpio_sync0 <= 'h0;
            r_gpio_sync1 <= 'h0;
            r_gpio_in    <= 'h0;
	end else begin
            r_gpio_sync0 <= gpio_in;
            r_gpio_sync1 <= r_gpio_sync0;
            r_gpio_in    <= r_gpio_sync1;
        end
    end

    integer i;
    always @(posedge HCLK or negedge HRESETn) begin
        if (~HRESETn) begin
            r_gpio_inten    <= 'b0;
            r_gpio_inttype0 <= 'b0;
            r_gpio_inttype1 <= 'b0;
            r_gpio_out      <= 'b0;
            r_gpio_dir      <= 'b0;
            r_iofcfg        <= 'b0;

            for (i = 0; i < 32; i = i + 1)
            	gpio_padcfg[i * 6+:6] <= 6'b000010;
        end else if ((PSEL && PENABLE) && PWRITE) begin
            case (s_apb_addr)
            	`REG_PADDIR:   r_gpio_dir      <= PWDATA;
            	`REG_PADOUT:   r_gpio_out      <= PWDATA;
            	`REG_INTEN:    r_gpio_inten    <= PWDATA;
            	`REG_INTTYPE0: r_gpio_inttype0 <= PWDATA;
            	`REG_INTTYPE1: r_gpio_inttype1 <= PWDATA;
            	`REG_IOFCFG:   r_iofcfg        <= PWDATA;
            	`REG_PADCFG0: begin
            	    gpio_padcfg[0+:6]  <= PWDATA[5:0];
            	    gpio_padcfg[6+:6]  <= PWDATA[13:8];
            	    gpio_padcfg[12+:6] <= PWDATA[21:16];
            	    gpio_padcfg[18+:6] <= PWDATA[29:24];
            	end
            	`REG_PADCFG1: begin
            	    gpio_padcfg[24+:6] <= PWDATA[5:0];
            	    gpio_padcfg[30+:6] <= PWDATA[13:8];
            	    gpio_padcfg[36+:6] <= PWDATA[21:16];
            	    gpio_padcfg[42+:6] <= PWDATA[29:24];
            	end
            	`REG_PADCFG2: begin
            	    gpio_padcfg[48+:6] <= PWDATA[5:0];
            	    gpio_padcfg[54+:6] <= PWDATA[13:8];
            	    gpio_padcfg[60+:6] <= PWDATA[21:16];
            	    gpio_padcfg[66+:6] <= PWDATA[29:24];
            	end
            	`REG_PADCFG3: begin
            	    gpio_padcfg[72+:6] <= PWDATA[5:0];
            	    gpio_padcfg[78+:6] <= PWDATA[13:8];
            	    gpio_padcfg[84+:6] <= PWDATA[21:16];
            	    gpio_padcfg[90+:6] <= PWDATA[29:24];
            	end
            	`REG_PADCFG4: begin
            	    gpio_padcfg[96+:6] <= PWDATA[5:0];
            	    gpio_padcfg[102+:6] <= PWDATA[13:8];
            	    gpio_padcfg[108+:6] <= PWDATA[21:16];
            	    gpio_padcfg[114+:6] <= PWDATA[29:24];
            	end
            	`REG_PADCFG5: begin
            	    gpio_padcfg[120+:6] <= PWDATA[5:0];
            	    gpio_padcfg[126+:6] <= PWDATA[13:8];
            	    gpio_padcfg[132+:6] <= PWDATA[21:16];
            	    gpio_padcfg[138+:6] <= PWDATA[29:24];
            	end
            	`REG_PADCFG6: begin
            	    gpio_padcfg[144+:6] <= PWDATA[5:0];
            	    gpio_padcfg[150+:6] <= PWDATA[13:8];
            	    gpio_padcfg[156+:6] <= PWDATA[21:16];
            	    gpio_padcfg[162+:6] <= PWDATA[29:24];
            	end
            	`REG_PADCFG7: begin
            	    gpio_padcfg[168+:6] <= PWDATA[5:0];
            	    gpio_padcfg[174+:6] <= PWDATA[13:8];
            	    gpio_padcfg[180+:6] <= PWDATA[21:16];
            	    gpio_padcfg[186+:6] <= PWDATA[29:24];
            	end
            endcase
	end
    end

    always @(*) begin
        case (s_apb_addr)
            `REG_PADDIR:    PRDATA = r_gpio_dir;
            `REG_PADIN:     PRDATA = r_gpio_in;
            `REG_PADOUT:    PRDATA = r_gpio_out;
            `REG_INTEN:     PRDATA = r_gpio_inten;
            `REG_INTTYPE0:  PRDATA = r_gpio_inttype0;
            `REG_INTTYPE1:  PRDATA = r_gpio_inttype1;
            `REG_INTSTATUS: PRDATA = r_status;
            `REG_IOFCFG:    PRDATA = r_iofcfg;
            `REG_PADCFG0:   PRDATA = {2'b00, gpio_padcfg[18+:6], 2'b00, gpio_padcfg[12+:6], 2'b00, gpio_padcfg[6+:6], 2'b00, gpio_padcfg[0+:6]};
            `REG_PADCFG1:   PRDATA = {2'b00, gpio_padcfg[42+:6], 2'b00, gpio_padcfg[36+:6], 2'b00, gpio_padcfg[30+:6], 2'b00, gpio_padcfg[24+:6]};
            `REG_PADCFG2:   PRDATA = {2'b00, gpio_padcfg[66+:6], 2'b00, gpio_padcfg[60+:6], 2'b00, gpio_padcfg[54+:6], 2'b00, gpio_padcfg[48+:6]};
            `REG_PADCFG3:   PRDATA = {2'b00, gpio_padcfg[90+:6], 2'b00, gpio_padcfg[84+:6], 2'b00, gpio_padcfg[78+:6], 2'b00, gpio_padcfg[72+:6]};
            `REG_PADCFG4:   PRDATA = {2'b00, gpio_padcfg[114+:6], 2'b00, gpio_padcfg[108+:6], 2'b00, gpio_padcfg[102+:6], 2'b00, gpio_padcfg[96+:6]};
            `REG_PADCFG5:   PRDATA = {2'b00, gpio_padcfg[138+:6], 2'b00, gpio_padcfg[132+:6], 2'b00, gpio_padcfg[126+:6], 2'b00, gpio_padcfg[120+:6]};
            `REG_PADCFG6:   PRDATA = {2'b00, gpio_padcfg[162+:6], 2'b00, gpio_padcfg[156+:6], 2'b00, gpio_padcfg[150+:6], 2'b00, gpio_padcfg[144+:6]};
            `REG_PADCFG7:   PRDATA = {2'b00, gpio_padcfg[186+:6], 2'b00, gpio_padcfg[180+:6], 2'b00, gpio_padcfg[174+:6], 2'b00, gpio_padcfg[168+:6]};
            default: PRDATA = 'h0;
        endcase
    end

    assign gpio_iof = r_iofcfg;
    assign gpio_out = r_gpio_out;
    assign gpio_dir = r_gpio_dir;

    assign PREADY  = 1'b1;
    assign PSLVERR = 1'b0;

endmodule
