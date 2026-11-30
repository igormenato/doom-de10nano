create_clock -name clk50 -period 20.000 [get_ports FPGA_CLK1_50]
derive_pll_clocks
derive_clock_uncertainty
# Video outputs: launched from fast I/O registers, ADV7513 samples them on the
# inverted forwarded clock (half a 39.7 ns period of margin) -> not constrained.
set_false_path -to [get_ports {HDMI_TX_D[*] HDMI_TX_DE HDMI_TX_HS HDMI_TX_VS HDMI_TX_CLK}]
set_false_path -to [get_ports {HDMI_I2C_SCL HDMI_I2C_SDA LED[*]}]
set_false_path -from [get_ports {HDMI_I2C_SDA HDMI_I2C_SCL HDMI_TX_INT}]
# pixel/bus clock and audio clock come from two unrelated PLLs; crossings use
# the gray-code async FIFO and 2-FF/toggle synchronisers.
set_clock_groups -asynchronous -group [get_clocks {pll|*}] -group [get_clocks {apll|*}]
set_false_path -to [get_ports {HDMI_MCLK HDMI_SCLK HDMI_LRCLK HDMI_I2S}]
