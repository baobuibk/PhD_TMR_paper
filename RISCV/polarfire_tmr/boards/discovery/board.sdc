create_clock -name ref50 -period 20.000 [get_ports {ref_clk_50mhz}]
create_generated_clock -name core12m5 -source [get_ports {ref_clk_50mhz}] -edges {3 7 11} [get_pins {u_soc/hfextclk}]
create_generated_clock -name lf32k -source [get_ports {ref_clk_50mhz}] -edges {1525 3051 4577} [get_pins {u_soc/lfextclk}]
# Async button/UART RX are synchronized in RTL. Restrict exceptions to inputs.
set_false_path -from [get_ports {reset_button_n}]
set_false_path -from [get_ports {uart_rx}]
# Conservative external budgets for slow UART and LED outputs, not broad clock exceptions.
set_output_delay -max 5.000 -clock [get_clocks {core12m5}] [get_ports {uart_tx leds[*]}]
set_output_delay -min 0.000 -clock [get_clocks {core12m5}] [get_ports {uart_tx leds[*]}]
