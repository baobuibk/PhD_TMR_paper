// TMR-oriented V1 integration checks. Observe actual accepted restore enables
// and compare the full CSR write set to an independent, fixed specification.
`ifdef TMRO_V1
`ifndef TRIPLE_CASE
integer tmro_csr_count=0, tmro_csr_mask=0, tmro_restore_runs=0;
integer tmro_ack_count[0:2];
function integer tmro_expected_csr_bit(input reg [11:0] address);
  case(address)
    12'h300:tmro_expected_csr_bit=0;
    12'h304:tmro_expected_csr_bit=1;
    12'h305:tmro_expected_csr_bit=2;
    12'h340:tmro_expected_csr_bit=3;
    12'h341:tmro_expected_csr_bit=4;
    12'h342:tmro_expected_csr_bit=5;
    12'h343:tmro_expected_csr_bit=6;
    12'h344:tmro_expected_csr_bit=7;
    12'hb00:tmro_expected_csr_bit=8;
    12'hb80:tmro_expected_csr_bit=9;
    12'hb02:tmro_expected_csr_bit=10;
    12'hb82:tmro_expected_csr_bit=11;
    12'hbff:tmro_expected_csr_bit=12;
    12'hbfe:tmro_expected_csr_bit=13;
    12'hbfd:tmro_expected_csr_bit=14;
    12'hbf0:tmro_expected_csr_bit=15;
    default:tmro_expected_csr_bit=-1;
  endcase
endfunction
`define TMRO_SHADOW `U_CPU.u_triple_unit.u_shadow_register
always @(posedge `U_CPU.clk) begin: tmro_restore_contract
  integer bit_id;
  if(!`U_CPU.rst_n) begin
    tmro_csr_count=0;tmro_csr_mask=0;
  end else begin
    if(`TMRO_SHADOW.o_csr_we) begin
      bit_id=tmro_expected_csr_bit(`TMRO_SHADOW.o_csr_waddr);
      if(bit_id<0 || (tmro_csr_mask & (1<<bit_id)))
        $fatal(1,"TEST_FAIL [TMRO] invalid/duplicate CSR restore address %h",`TMRO_SHADOW.o_csr_waddr);
      tmro_csr_mask=tmro_csr_mask | (1<<bit_id);
      tmro_csr_count=tmro_csr_count+1;
    end
    if(`TMRO_SHADOW.done_csr) begin
      if(tmro_csr_count!=16 || tmro_csr_mask!=16'hffff)
        $fatal(1,"TEST_FAIL [TMRO] incomplete CSR restore count=%0d mask=%h",tmro_csr_count,tmro_csr_mask);
      tmro_restore_runs=tmro_restore_runs+1;
      $display("[TMRO-RESTORE] run=%0d csr_writes=%0d csr_mask=%04h",tmro_restore_runs,tmro_csr_count,tmro_csr_mask);
      tmro_csr_count=0;tmro_csr_mask=0;
    end
  end
end
for(genvar tr=0;tr<3;tr=tr+1) begin: tmro_port_contract
  always @(posedge `U_CPU.clk) begin
    if(!`U_CPU.rst_n) tmro_ack_count[tr]=0;
    else begin
      if(`U_CPU.gen_cores[tr].tmro_observation.restore_csr_strobe)
        tmro_ack_count[tr]=tmro_ack_count[tr]+1;
      if(`TMRO_SHADOW.done_csr) begin
        if(tmro_ack_count[tr]!=16)
          $fatal(1,"TEST_FAIL [TMRO] core%0d received %0d CSR writes",tr,tmro_ack_count[tr]);
        tmro_ack_count[tr]=0;
      end
    end
  end
end
`undef TMRO_SHADOW
`endif
`endif
