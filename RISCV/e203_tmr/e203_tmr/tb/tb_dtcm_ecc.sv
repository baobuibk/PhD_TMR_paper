`timescale 1ns/1ps
// HMR/TMR: physical data/check-bit injection; expected payload is independent
// of the DUT encoder/decoder. Exhaust every byte value, code bit and bit pair.
module tb_dtcm_ecc;
  reg clk=0; always #5 clk=~clk;
  reg cs=0,we=0,raw=0;
  reg [3:0] addr=0,wem=0;
  reg [31:0] din=0;
  wire [31:0] dout; wire ce,ue;
  sirv_sim_ram #(.DP(16),.AW(4),.DW(32),.MW(4),.ECC_ENABLE(1),.FORCE_X2ZERO(0)) dut(
    .clk(clk),.cs(cs),.we(we),.addr(addr),.wem(wem),.din(din),
    .dout(dout),.ecc_raw(raw),.ecc_single(ce),.ecc_double(ue));
  integer checks=0;
  reg [31:0] saved_data; reg [19:0] saved_check;
  task tick; @(posedge clk); #1; endtask
  task write_word(input [3:0] a,input [31:0] d,input [3:0] mask);
    @(negedge clk);cs=1;we=1;addr=a;din=d;wem=mask;tick;
    @(negedge clk);cs=0;we=0;
  endtask
  task read_word(input [3:0] a);
    @(negedge clk);cs=1;we=0;addr=a;tick;
    @(negedge clk);cs=0;
  endtask
  task expect_word(input [31:0] expected,input bit single_error,input bit double_error);
    #1;checks++;
    if(dout!==expected || ce!==single_error || ue!==double_error)
      $fatal(1,"TEST_FAIL ECC check=%0d got=%h ce=%b ue=%b expected=%h ce=%b ue=%b",checks,dout,ce,ue,expected,single_error,double_error);
  endtask
  task flip(input integer lane,input integer bitno);
    if(bitno<8) dut.mem_r[0][8*lane+bitno]=~dut.mem_r[0][8*lane+bitno];
    else dut.gen_ecc.check_r[0][5*lane+bitno-8]=~dut.gen_ecc.check_r[0][5*lane+bitno-8];
  endtask
  initial begin
    for(integer value=0;value<256;value++)begin
      write_word(0,{4{8'(value)}},15);read_word(0);
      expect_word({4{8'(value)}},0,0);
      saved_data=dut.mem_r[0];saved_check=dut.gen_ecc.check_r[0];
      for(integer lane=0;lane<4;lane++)begin
        for(integer bitno=0;bitno<13;bitno++)begin
          flip(lane,bitno);expect_word(saved_data,1,0);
          dut.mem_r[0]=saved_data;dut.gen_ecc.check_r[0]=saved_check;
        end
        for(integer first=0;first<13;first++)
          for(integer second=first+1;second<13;second++)begin
            flip(lane,first);flip(lane,second);#1;checks++;
            if(ue!==1 || ce!==0)$fatal(1,"TEST_FAIL double error value=%d lane=%d bits=%d,%d",value,lane,first,second);
            dut.mem_r[0]=saved_data;dut.gen_ecc.check_r[0]=saved_check;
          end
      end
    end
    write_word(0,32'h12345678,15);read_word(0);
    // Different byte codewords each correct independently.
    flip(0,0);flip(1,2);flip(2,9);flip(3,12);expect_word(32'h12345678,1,0);
    // Byte stores repair only the selected byte, preserving other bytes/parity.
    write_word(0,32'h000000ab,1);read_word(0);expect_word(32'h123456ab,1,0);
    write_word(0,32'hcdef0000,12);read_word(0);expect_word(32'hcdef56ab,1,0);
    write_word(0,32'h00008900,2);read_word(0);expect_word(32'hcdef89ab,0,0);
    write_word(0,32'hffffffff,0);read_word(0);expect_word(32'hcdef89ab,0,0);
    // Address isolation and idle hold.
    write_word(1,32'hdeadbeef,15);read_word(1);expect_word(32'hdeadbeef,0,0);
    addr=0;repeat(3)tick;expect_word(32'hdeadbeef,0,0);
    read_word(0);expect_word(32'hcdef89ab,0,0);
    // Raw laboratory mutation must preserve stale check bits and expose raw data.
    @(negedge clk);raw=1;
    write_word(0,32'hcdef89aa,15);read_word(0);expect_word(32'hcdef89aa,0,0);
    raw=0;expect_word(32'hcdef89ab,1,0);
    write_word(0,32'hcdef89ab,15);read_word(0);expect_word(32'hcdef89ab,0,0);
    $display("TEST_PASS [DTCM_ECC] checks=%0d exhaustive 256 payloads x 4 lanes x (13 single + 78 double), masked stores and raw FI",checks);
    $finish;
  end
  initial begin #10000000;$fatal(1,"TEST_FAIL timeout");end
endmodule
