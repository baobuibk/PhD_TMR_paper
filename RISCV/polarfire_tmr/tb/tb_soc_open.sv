`timescale 1ns/10ps
module tb_soc_open;
reg pclk=0,reset_n=0,clk_50mhz=0,clk_32khz=0;
always #7 pclk=~pclk;always #2 clk_50mhz=~clk_50mhz;always #10 clk_32khz=~clk_32khz;
reg [31:0] paddr=0;reg psel=0,penable=0,pwrite=0;reg[31:0]pwdata=0;
wire [31:0] prdata;wire pready,pslverr,irq;reg [31:0]v;
reg [31:0] program_words[0:511];integer tries,fd;reg[31:0]flags;
tmro_mss_lab_top dut(.*);
task apb(input bit wr,input[31:0]a,input[31:0]d,output[31:0]result);
 @(negedge pclk);paddr=a;pwdata=d;pwrite=wr;psel=1;penable=0;
 @(negedge pclk);penable=1;
 do @(posedge pclk);while(!pready);
 if(pslverr)$fatal(1,"TEST_FAIL APB %h",a);
 result=prdata;@(negedge pclk);penable=0;psel=0;
endtask
task wr(input[31:0]a,input[31:0]d);apb(1,a,d,v);endtask
task rd(input[31:0]a);apb(0,a,0,v);endtask
task memop(input bit read_op,input[16:0]addr,input[31:0]data);
 wr('hb0,addr);wr('hb4,data);wr('hb8,read_op);
 do rd('hbc);while(v[0]);
 if(v[2])$fatal(1,"TEST_FAIL TCM transaction");
endtask

// Environment pad model: pull-ups on released pins; UART0 RX wired to TX.
// No CPU bus/peripheral state is forced by this fixture.
wire bank_b=$test$plusargs("BANK_B");
wire uart2=$test$plusargs("UART2");
wire [31:0] pad_b=(dut.b_out & dut.b_oe) | ~dut.b_oe;
wire [31:0] input_b={pad_b[31:17],pad_b[17],pad_b[15:0]};
wire [31:0] pad_a=(dut.a_out & dut.a_oe) | ~dut.a_oe;
wire [31:0] input_a=uart2 ? {pad_a[31:19],pad_a[19],pad_a[17:0]} : {pad_a[31:17],pad_a[17],pad_a[15:0]};
wire [31:0] active_pad=bank_b ? pad_b : pad_a;
wire [31:0] active_out=bank_b ? dut.b_out : dut.a_out;
wire [31:0] active_oe=bank_b ? dut.b_oe : dut.a_oe;
integer spi_bits=0,pwm_edges=0,i2c_starts=0,i2c_stops=0;
reg [7:0] spi_byte=0;reg prev_pwm=0;
always @(posedge active_out[8]) if(active_oe[9] && !active_out[9])begin
 spi_byte={spi_byte[6:0],active_out[10]};spi_bits++;
end
always @(negedge active_pad[15])if(active_pad[14] && dut.lab_boot==4)i2c_starts++;
always @(posedge active_pad[15])if(active_pad[14] && dut.lab_boot==4)i2c_stops++;
always @(posedge dut.lab_clk)begin
 if(active_oe[0] && active_out[0]!==prev_pwm)pwm_edges++;
 prev_pwm<=active_out[0];
end
initial begin
 force dut.gpio_input_a=input_a;
 force dut.gpio_input_b=input_b;
 for(integer i=0;i<512;i++)program_words[i]=32'h00000013;
 $readmemh("program.hex",program_words);
 #100;reset_n=1;
 do rd('hc4);while(v[1:0]!=3);
 for(integer i=0;i<512;i++)memop(0,i*4,program_words[i]);
 wr('hc8,32'h80000000);wr('hc4,2);
 tries=0;
 do begin
  rd('h50);tries++;
  if(v==32'hbad)begin rd('h54);$fatal(1,"TEST_FAIL firmware stage=%h",dut.lab_boot);end
  if(tries>12000)$fatal(1,"TEST_FAIL firmware timeout stage=%h ready=%h",dut.lab_boot,dut.lab_ready);
 end while(v!=32'h600d);
 if(spi_bits!=8 || spi_byte!==8'ha5)$fatal(1,"TEST_FAIL SPI pins bits=%0d byte=%h",spi_bits,spi_byte);
 if(i2c_starts<1 || i2c_stops<1)$fatal(1,"TEST_FAIL I2C pins start=%0d stop=%0d",i2c_starts,i2c_stops);
 if(pwm_edges<4)$fatal(1,"TEST_FAIL PWM did not toggle: %0d",pwm_edges);
 $display("TEST_PASS [OPEN_SOC] CPU UART loopback, SPI byte=%h bits=%0d, I2C NACK start=%0d stop=%0d, PWM edges=%0d, DMA 16 words, DTCM-to-UART, UART-to-DTCM and PLIC16 claim/complete",spi_byte,spi_bits,i2c_starts,i2c_stops,pwm_edges);
 $finish;
end
initial begin #10000000;$fatal(1,"TEST_FAIL global timeout stage=%h",dut.lab_boot);end
endmodule
