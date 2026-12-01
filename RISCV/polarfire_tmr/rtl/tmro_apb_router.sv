// Nonintrusive FIC3 interposer: preserve the vendor reference peripheral map.
module tmro_apb_router(
 input wire [31:0] s_paddr,input wire s_psel,s_penable,s_pwrite,input wire [31:0] s_pwdata,
 output wire [31:0]s_prdata,output wire s_pready,s_pslverr,
 output wire [31:0] m_paddr,output wire m_psel,m_penable,m_pwrite,output wire [31:0]m_pwdata,
 input wire [31:0]m_prdata,input wire m_pready,m_pslverr,
 output wire [31:0] l_paddr,output wire l_psel,l_penable,l_pwrite,output wire [31:0]l_pwdata,
 input wire [31:0]l_prdata,input wire l_pready,l_pslverr
);
 wire select_lab=(s_paddr[31:12]==20'h40010) || (s_paddr[31:12]==20'h40011);
 assign m_paddr=s_paddr;assign m_psel=s_psel && !select_lab;
 assign m_penable=s_penable;assign m_pwrite=s_pwrite;assign m_pwdata=s_pwdata;
 assign l_paddr={19'b0,s_paddr[12:0]};assign l_psel=s_psel && select_lab;
 assign l_penable=s_penable;assign l_pwrite=s_pwrite;assign l_pwdata=s_pwdata;
 assign s_prdata=select_lab?l_prdata:m_prdata;
 assign s_pready=select_lab?l_pready:m_pready;
 assign s_pslverr=select_lab?l_pslverr:m_pslverr;
endmodule
