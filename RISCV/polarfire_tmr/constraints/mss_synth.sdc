# Full-MSS profile: DUT clock = REF_CLK_50MHz / 4 (tmro_mss_lab_component).
# Synthesis names the divided clocks at the lab boundary; see mss_impl.sdc.
create_generated_clock -name tmro_core -source [get_ports {REF_CLK_50MHz}] -edges {3 7 11} [get_pins {TMRO_LAB/u_lab/clk_50mhz}]
create_generated_clock -name tmro_lf -source [get_ports {REF_CLK_50MHz}] -edges {1525 3051 4577} [get_pins {TMRO_LAB/u_lab/clk_32khz}]
# The FIC3 (pclk) side reaches the DUT only through the APB/IPC clock bridges
# and resynchronized resets.
set_clock_groups -asynchronous -group [get_clocks {tmro_core tmro_lf}] -group [get_clocks {CLOCKS_AND_RESETS_0/CCC_FIC_x_CLK/PF_CCC_C0_0/pll_inst_0/OUT3}]
