`timescale 1ns/1ps
module tb_discovery_boot;
 reg ref_clk_50mhz=0,reset_button_n=1,uart_rx=1;
 wire uart_tx;wire [6:0]leds;
 always #10 ref_clk_50mhz=~ref_clk_50mhz;
 discovery_tmr_top dut(.*);
 localparam integer BIT_NS=8720; // 12.5 MHz / (108 + 1), 8N1
 string message="";reg [7:0] ch;integer passes=0;
 initial forever begin
  @(negedge uart_tx);
  if(dut.soc_reset_n===1'b1)begin
   #(BIT_NS/2);
   if(uart_tx!==0)$fatal(1,"TEST_FAIL UART start");
   for(integer i=0;i<8;i++)begin #BIT_NS;ch[i]=uart_tx;end
   #BIT_NS;
   if(uart_tx!==1)$fatal(1,"TEST_FAIL UART stop");
   message={message,ch};
   if(ch==10)begin
    if(message!={"TMR-DISCO PASS",8'd13,8'd10})$fatal(1,"TEST_FAIL unexpected banner %s",message);
    if(leds[1:0]!==2'b11 || leds[6]!==0)$fatal(1,"TEST_FAIL LED status %h",leds);
    passes++;message="";
   end
  end
 end
 initial begin
  wait(passes==1);
  $display("[DISCOVERY] ROM boot, UART pin banner and LED PASS");
  @(negedge ref_clk_50mhz);reset_button_n=0;
  #400000;reset_button_n=1;
  wait(passes==2);
  $display("TEST_PASS [DISCOVERY_BOOT] exact board clock dividers, vendor INIT model, no loader/RAM init, ROM DMA/PLIC self-test and external reset reboot");$finish;
 end
 initial begin #50000000;$fatal(1,"TEST_FAIL boot timeout leds=%h PC=%h reset=%b",leds,dut.u_soc.u_e203_subsys_top.u_e203_subsys_main.inspect_pc,dut.soc_reset_n);end
endmodule
