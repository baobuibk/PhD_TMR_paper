# Fabric target, not measured board frequency. No blanket false paths.
create_clock -name hfextclk -period 20.000 [get_ports clk_50mhz]
create_clock -name lfextclk -period 30517.578 [get_ports clk_32khz]
create_clock -name cpu_jtag_tck -period 100.000 [get_ports cpu_jtag_tck]
