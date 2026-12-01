// HMR/TMR: optional architectural signature dump, independently checked on host.
// Addresses are CPU byte addresses; all three ITCM copies are recorded.
task automatic tb_dump_signature(output bit ok);
  reg [31:0] first_addr, end_addr;
  reg [8*1024-1:0] filename;
  reg [63:0] word0, word1, word2;
  integer fd, addr, idx, shift_bits;
  begin
    ok = 1'b1;
    if ($value$plusargs("SIG_FILE=%s", filename)) begin
      $display("[ARCH-STATE] s0=%h s1=%h s2=%h s3=%h",
               `EXU.u_e203_exu_regfile.rf_r[8], `EXU.u_e203_exu_regfile.rf_r[9],
               `EXU.u_e203_exu_regfile.rf_r[18], `EXU.u_e203_exu_regfile.rf_r[19]);
      if (!$value$plusargs("SIG_BEGIN=%h", first_addr) ||
          !$value$plusargs("SIG_END=%h", end_addr)) begin
        $display("[SIGNATURE] missing address range");
        ok = 1'b0;
      end else if (first_addr < 32'h80000000 || end_addr <= first_addr ||
                   end_addr > (64'h80000000 + (`E203_ITCM_RAM_DP * 8)) ||
                   first_addr[1:0] != 0 || end_addr[1:0] != 0) begin
        $display("[SIGNATURE] invalid ITCM range %h..%h", first_addr, end_addr);
        ok = 1'b0;
      end else begin
        fd = $fopen(filename, "w");
        if (fd == 0) begin
          $display("[SIGNATURE] cannot open dump file");
          ok = 1'b0;
        end else begin
          for (addr = 0; addr < (end_addr - first_addr); addr = addr + 4) begin
            idx = ((first_addr - 32'h80000000) + addr) >> 3;
            shift_bits = ((first_addr + addr) & 4) * 8;
            word0 = `ITCM_N(0).mem_r[idx] >> shift_bits;
`ifndef TRIPLE_CASE
            word1 = `ITCM_N(1).mem_r[idx] >> shift_bits;
            word2 = `ITCM_N(2).mem_r[idx] >> shift_bits;
            $fdisplay(fd, "%08h %08h %08h %08h", first_addr + addr,
                      word0[31:0], word1[31:0], word2[31:0]);
`else
            $fdisplay(fd, "%08h %08h", first_addr + addr, word0[31:0]);
`endif
          end
          $fclose(fd);
          $display("[SIGNATURE] dumped %0d words per ITCM copy", (end_addr - first_addr) / 4);
        end
      end
    end
  end
endtask
