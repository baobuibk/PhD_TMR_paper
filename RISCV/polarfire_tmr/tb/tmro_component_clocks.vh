// Included inside a lab testbench module (run_lab_tests.py --component).
// The DUT is the real tmro_mss_lab_component: pclk is the 50 MHz FIC3 clock
// (OUT3 of the reference CCC) with an arbitrary phase, clk_50mhz is the board
// reference, and the DUT and LF clocks come from the component's own dividers.
initial begin #3; forever #10 pclk=~pclk; end
always #10 clk_50mhz=~clk_50mhz;
tmro_mss_lab_component dut(.*);
integer core_periods=0,lf_periods=0;
realtime core_edge=0,lf_edge=0;
always @(posedge dut.core_clk or negedge reset_n)
 if(!reset_n)core_edge=0;
 else begin
  if(core_edge!=0)begin
   if($realtime-core_edge!=80)$fatal(1,"TEST_FAIL DUT clock period %0t",$realtime-core_edge);
   core_periods++;
  end
  core_edge=$realtime;
 end
always @(posedge dut.lfclk or negedge reset_n)
 if(!reset_n)lf_edge=0;
 else begin
  if(lf_edge!=0)begin
   if($realtime-lf_edge!=30520)$fatal(1,"TEST_FAIL LF clock period %0t",$realtime-lf_edge);
   lf_periods++;
  end
  lf_edge=$realtime;
 end
final $display("[COMPONENT] checked DUT periods=%0d LF periods=%0d",core_periods,lf_periods);
