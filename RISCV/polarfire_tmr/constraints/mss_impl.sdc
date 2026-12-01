# Same clocks as mss_synth.sdc, on the mapped divider Q pins.
create_generated_clock -name tmro_core -source [get_ports {REF_CLK_50MHz}] -edges {3 7 11} [get_pins {TMRO_LAB/core_clk/Q}]
create_generated_clock -name tmro_lf -source [get_ports {REF_CLK_50MHz}] -edges {1525 3051 4577} [get_pins {TMRO_LAB/lfclk/Q}]
set_clock_groups -asynchronous -group [get_clocks {tmro_core tmro_lf}] -group [get_clocks {CLOCKS_AND_RESETS_0/CCC_FIC_x_CLK/PF_CCC_C0_0/pll_inst_0/OUT3}]
# PWM timers sample the LF clock as data through a 3-stage synchronizer.
set_false_path -to [get_pins {TMRO_LAB/*/r_ls_clk_sync[0]/D}]
