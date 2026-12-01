// Activity capture on the post-layout netlist of discovery_tmr_top
// (firmware sw/discovery/boot_power.S). Pins only, so it works for both variants.
`timescale 1ns/1ps
module tb_power;
 reg ref_clk_50mhz=0,reset_button_n=1,uart_rx=1;
 wire uart_tx;wire [6:0] leds;
 always #10 ref_clk_50mhz=~ref_clk_50mhz;
 discovery_tmr_top dut(.ref_clk_50mhz(ref_clk_50mhz),.reset_button_n(reset_button_n),.uart_rx(uart_rx),.uart_tx(uart_tx),.leds(leds));
 integer window_ns=400000,toggles=0;
 reg capturing=0;
 always @(leds[2]) if(capturing)toggles++;
 always @(posedge ref_clk_50mhz) if(leds[6]===1'b1)$fatal(1,"TEST_FAIL firmware self-test failed");
 initial begin
  void'($value$plusargs("WINDOW_NS=%d",window_ns));
  wait(leds[2]===1'b1);
  $display("[POWER] workload running at %0t ns",$realtime);
  #50000;
  $dumpfile("activity.vcd");$dumpvars(0,tb_power.dut);
  capturing=1;
  $display("[POWER] capture start %0t",$realtime);
  #(window_ns);
  $dumpoff;$dumpflush;
  if(toggles<4 || leds[1:0]!==2'b11)$fatal(1,"TEST_FAIL workload inactive toggles=%0d leds=%b",toggles,leds);
  $display("TEST_PASS [POWER] window=%0d ns workload_led_toggles=%0d",window_ns,toggles);$finish;
 end
 initial forever begin #500000;$display("[POWER] progress %0t ns leds=%b",$realtime,leds);$fflush();end
 initial begin #30000000;$fatal(1,"TEST_FAIL timeout leds=%b",leds);end
endmodule
