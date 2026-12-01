`timescale 1ns/10ps
module tb_apb_router;
reg [31:0] s_paddr=0,s_pwdata=32'h56789abc;reg s_psel=1,s_penable=0,s_pwrite=1;
wire [31:0]s_prdata,m_paddr,m_pwdata,l_paddr,l_pwdata;
wire s_pready,s_pslverr,m_psel,m_penable,m_pwrite,l_psel,l_penable,l_pwrite;
reg[31:0]m_prdata=32'hcafebabe,l_prdata=32'h54464931;
reg m_pready=0,m_pslverr=1,l_pready=1,l_pslverr=0;
tmro_apb_router dut(.*);
task check(input[31:0]addr,input bit lab);
 s_paddr=addr;#1;
 if(l_psel!==lab || m_psel!==!lab || m_paddr!==addr || l_paddr!=={19'b0,addr[12:0]} ||
    s_prdata!==(lab?l_prdata:m_prdata) || s_pready!==(lab?l_pready:m_pready) || s_pslverr!==(lab?l_pslverr:m_pslverr) ||
    m_pwdata!==s_pwdata || l_pwdata!==s_pwdata || m_penable!==s_penable || l_penable!==s_penable || m_pwrite!==s_pwrite || l_pwrite!==s_pwrite)
 $fatal(1,"TEST_FAIL routing %h",addr);
endtask
initial begin
 check(32'h40010000,1);s_penable=1;check(32'h40010fff,1);check(32'h4000ffff,0);check(32'h40011000,1);check(32'h40011fff,1);check(32'h40012000,0);
 check(32'h40000000,0);check(32'h50000000,0);s_psel=0;#1;
 if(m_psel || l_psel)$fatal(1,"TEST_FAIL deselect");
 $display("TEST_PASS [ROUTER] aperture boundaries, legacy APB forwarding, wait and error propagation");$finish;
end
endmodule
