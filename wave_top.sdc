create_clock -name clk -period 20.000 [get_ports clk]
derive_clock_uncertainty
set_false_path -from [get_ports {key[*]}] -to [get_registers {*|sync1}]
# 理论回读窗口 500 ns，器件数据延迟最大 240 ns。
set_max_delay 40.000 -from [get_ports adc_dout] -to [get_registers {tlv1549:adc|shift[0]}]
set_min_delay 0.000 -from [get_ports adc_dout] -to [get_registers {tlv1549:adc|shift[0]}]
set_false_path -to [get_ports {led[*]}]

set dac_out [get_ports {dac_cs dac_sclk dac_din}]
set_max_delay 10.000 -from [get_clocks clk] -to $dac_out
set_min_delay 0.000 -from [get_clocks clk] -to $dac_out

set adc_out [get_ports {adc_cs adc_sck}]
set_max_delay 10.000 -from [get_clocks clk] -to $adc_out
set_min_delay 0.000 -from [get_clocks clk] -to $adc_out

set tft_out [get_ports {tft_sck tft_sda tft_rst tft_dc tft_cs}]
set_max_delay 10.000 -from [get_clocks clk] -to $tft_out
set_min_delay 0.000 -from [get_clocks clk] -to $tft_out
