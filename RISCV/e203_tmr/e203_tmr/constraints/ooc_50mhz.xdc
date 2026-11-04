# 50 MHz out-of-context clock on port clk (Genesys2, xc7k325tffg900-2); internal clocks derive from it.
create_clock -period 20.000 -name clk [get_ports clk]
set_property HD.CLK_SRC BUFGCTRL_X0Y0 [get_ports clk]
