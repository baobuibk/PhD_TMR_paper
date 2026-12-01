// HMR/TMR F-7: implemented CSR storage bits available to laboratory injection.
function automatic [31:0] tmro_fi_csr_mask(input [11:0] address);
 begin
  case(address)
   12'h300:tmro_fi_csr_mask=32'h00000088;
   12'h304,12'h344:tmro_fi_csr_mask=32'h00000888;
`ifdef E203_SUPPORT_MTVEC
   12'h305:tmro_fi_csr_mask=32'hffffffff;
`endif
`ifdef E203_SUPPORT_MSCRATCH
   12'h340:tmro_fi_csr_mask=32'hffffffff;
`endif
   12'h341:tmro_fi_csr_mask=32'hfffffffe;
   12'h342:tmro_fi_csr_mask=32'h8000000f;
   12'h343:tmro_fi_csr_mask=32'hffffffff;
`ifdef E203_SUPPORT_MCYCLE_MINSTRET
   12'hb00,12'hb80,12'hb02,12'hb82:tmro_fi_csr_mask=32'hffffffff;
   12'hbff:tmro_fi_csr_mask=7;
`endif
   12'hbfe:tmro_fi_csr_mask=3;
   12'hbfd,12'hbf0:tmro_fi_csr_mask=1;
   default:tmro_fi_csr_mask=0;
  endcase
 end
endfunction
