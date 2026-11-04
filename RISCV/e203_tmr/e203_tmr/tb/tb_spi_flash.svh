// Behavioural SPI flash (READ 0x03, mode 0) on the QSPI0 pads for the SPI_LOAD case.

`ifndef TB_SPI_FLASH_SVH
`define TB_SPI_FLASH_SVH

module tb_spi_flash #(
  parameter AW = 17
)(
  input  wire sck,
  input  wire cs_n,
  input  wire mosi,
  output wire miso
);
  reg [7:0] mem [0:(1<<AW)-1];

  reg [7:0]  cmd;
  reg [23:0] addr;
  integer    bitcnt;
  reg        miso_r;

  integer n_xfer;
  integer n_bytes;
  reg [23:0] first_addr;
  reg [23:0] last_addr;

  integer k;
  initial begin
    for (k = 0; k < (1<<AW); k = k + 1) mem[k] = 8'hFF;
    cmd = 8'h00; addr = 24'h0; bitcnt = 0; miso_r = 1'b1;
    n_xfer = 0; n_bytes = 0; first_addr = 24'h0; last_addr = 24'h0;
  end

  always @(negedge cs_n) begin
    bitcnt = 0; cmd = 8'h00; addr = 24'h0;
  end

  always @(posedge cs_n) miso_r = 1'b1;

  always @(posedge sck) if (cs_n === 1'b0) begin
    if (bitcnt < 8)        cmd  = {cmd[6:0], mosi};
    else if (bitcnt < 32)  addr = {addr[22:0], mosi};
    bitcnt = bitcnt + 1;
    if (bitcnt == 32 && cmd == 8'h03) begin
      if (n_xfer == 0) first_addr = addr;
      last_addr = addr;
      n_xfer = n_xfer + 1;
      if (n_xfer <= 4)
        $display("[SPI] flash READ #%0d at %0t: address 0x%h, data %h%h%h%h", n_xfer, $realtime, addr,
                 mem[addr[AW-1:0]+3], mem[addr[AW-1:0]+2], mem[addr[AW-1:0]+1], mem[addr[AW-1:0]]);
    end
    if (bitcnt > 32 && cmd == 8'h03 && ((bitcnt - 32) % 8) == 0) n_bytes = n_bytes + 1;
  end

  wire [AW-1:0] rd_idx = addr[AW-1:0] + ((bitcnt - 32) >> 3);

  always @(negedge sck) if (cs_n === 1'b0) begin
    if (bitcnt >= 32 && cmd == 8'h03) miso_r = mem[rd_idx][7 - ((bitcnt - 32) & 7)];
    else                              miso_r = 1'b1;
  end

  assign miso = miso_r;
endmodule

`endif
