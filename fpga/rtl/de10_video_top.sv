// DE10-Nano: HPS DDR framebuffer -> 640x480@60 over HDMI (ADV7513).
// HDMI audio: DDR ring (f2sdram port 1) -> I2S 48 kHz/16-bit -> ADV7513
// (HDMI_I2S T13, HDMI_LRCLK T11, HDMI_MCLK U11, HDMI_SCLK T12).
module de10_video_top (
  input  wire        FPGA_CLK1_50,
  // HDMI (ADV7513)
  output wire        HDMI_TX_CLK,
  output reg  [23:0] HDMI_TX_D,
  output reg         HDMI_TX_DE,
  output reg         HDMI_TX_HS,
  output reg         HDMI_TX_VS,
  input  wire        HDMI_TX_INT,
  inout  wire        HDMI_I2C_SCL,
  inout  wire        HDMI_I2C_SDA,
  output wire        HDMI_MCLK,
  output wire        HDMI_SCLK,
  output wire        HDMI_LRCLK,
  output wire        HDMI_I2S,
  output wire [7:0]  LED
);
  // ---------------- clocks / reset ----------------
  // Hold both PLLs in reset for 64 cycles of the 50 MHz osc after config.
  reg [5:0] por_cnt = 6'h3f;
  always @(posedge FPGA_CLK1_50)
    if (por_cnt != 6'h00) por_cnt <= por_cnt - 1'b1;
  wire pll_por = (por_cnt != 6'h00);

  wire clk_pix, pll_locked;
  altera_pll #(
    .fractional_vco_multiplier("true"),
    .reference_clock_frequency("50.0 MHz"),
    .operation_mode("direct"),
    .number_of_clocks(1),
    .output_clock_frequency0("25.175000 MHz"),
    .phase_shift0("0 ps"),
    .duty_cycle0(50),
    .pll_type("General"),
    .pll_subtype("General")
  ) pll (
    .refclk(FPGA_CLK1_50), .refclk1(1'b0), .fbclk(1'b0), .rst(pll_por),
    .phase_en(1'b0), .updn(1'b0), .num_phase_shifts(3'b0), .scanclk(1'b0),
    .cntsel(5'b0), .reconfig_to_pll(64'b0), .extswitch(1'b0),
    .adjpllin(1'b0), .cclk(1'b0),
    .outclk(clk_pix), .fboutclk(), .locked(pll_locked),
    .phase_done(), .reconfig_from_pll(), .activeclk(), .clkbad(),
    .phout(), .lvds_clk(), .loaden(), .extclk_out(), .cascade_out(), .zdbfbclk()
  );

  wire h2f_rst_n;

  // audio PLL: 24.576 MHz = 512 x 48 kHz (MCLK), separate fractional PLL
  wire clk_audio, apll_locked;
  altera_pll #(
    .fractional_vco_multiplier("true"),
    .reference_clock_frequency("50.0 MHz"),
    .operation_mode("direct"),
    .number_of_clocks(1),
    .output_clock_frequency0("24.576000 MHz"),
    .phase_shift0("0 ps"),
    .duty_cycle0(50),
    .pll_type("General"),
    .pll_subtype("General")
  ) apll (
    .refclk(FPGA_CLK1_50), .refclk1(1'b0), .fbclk(1'b0), .rst(pll_por),
    .phase_en(1'b0), .updn(1'b0), .num_phase_shifts(3'b0), .scanclk(1'b0),
    .cntsel(5'b0), .reconfig_to_pll(64'b0), .extswitch(1'b0),
    .adjpllin(1'b0), .cclk(1'b0),
    .outclk(clk_audio), .fboutclk(), .locked(apll_locked),
    .phase_done(), .reconfig_from_pll(), .activeclk(), .clkbad(),
    .phout(), .lvds_clk(), .loaden(), .extclk_out(), .cascade_out(), .zdbfbclk()
  );
  reg [2:0] arst_sync = 3'b111;
  always @(posedge clk_audio or negedge apll_locked)
    if (!apll_locked) arst_sync <= 3'b111;
    else arst_sync <= {arst_sync[1:0], ~h2f_rst_n};
  wire rst_audio = arst_sync[2];

  reg [2:0] rst_sync = 3'b111;
  always @(posedge clk_pix or negedge pll_locked)
    if (!pll_locked) rst_sync <= 3'b111;
    else rst_sync <= {rst_sync[1:0], ~h2f_rst_n};
  wire rst = rst_sync[2];

  // ---------------- HPS hard interfaces ----------------
  wire [27:0]  avm_address;  wire [7:0] avm_burstcount; wire avm_read;
  wire         avm_waitrequest; wire [127:0] avm_readdata; wire avm_readdatavalid;

  wire [28:0] a_avm_address; wire [3:0] a_avm_burstcount; wire a_avm_read;
  wire        a_avm_waitrequest; wire [63:0] a_avm_readdata; wire a_avm_readdatavalid;
  wire        i2s_sclk, i2s_lrclk, i2s_data;

  wire [11:0] awid, wid, bid, arid, rid;
  wire [20:0] awaddr, araddr;
  wire [3:0]  awlen, arlen, wstrb, awcache, arcache;
  wire [2:0]  awsize, arsize, awprot, arprot;
  wire [1:0]  awburst, arburst, awlock, arlock, bresp, rresp;
  wire        awvalid, awready, wlast, wvalid, wready, bvalid, bready;
  wire        arvalid, arready, rlast, rvalid, rready;
  wire [31:0] wdata, rdata;

  hps_fpga_interfaces hps (
    .h2f_rst_n(h2f_rst_n), .f2h_cold_rst_req_n(1'b1), .f2h_warm_rst_req_n(1'b1), .h2f_user0_clk(),
    // port 0: 128-bit framebuffer reader
    .f2h_sdram0_clk(clk_pix),
    .f2h_sdram0_ADDRESS(avm_address), .f2h_sdram0_BURSTCOUNT(avm_burstcount),
    .f2h_sdram0_WAITREQUEST(avm_waitrequest), .f2h_sdram0_READDATA(avm_readdata),
    .f2h_sdram0_READDATAVALID(avm_readdatavalid), .f2h_sdram0_READ(avm_read),
    .f2h_sdram0_WRITEDATA(128'b0), .f2h_sdram0_BYTEENABLE(16'hFFFF), .f2h_sdram0_WRITE(1'b0),
    // port 1 (64-bit): audio ring reader; port 2 idle
    .f2h_sdram1_clk(clk_pix), .f2h_sdram1_ADDRESS(a_avm_address), .f2h_sdram1_BURSTCOUNT({4'b0, a_avm_burstcount}),
    .f2h_sdram1_WAITREQUEST(a_avm_waitrequest), .f2h_sdram1_READDATA(a_avm_readdata),
    .f2h_sdram1_READDATAVALID(a_avm_readdatavalid),
    .f2h_sdram1_READ(a_avm_read), .f2h_sdram1_WRITEDATA(64'b0), .f2h_sdram1_BYTEENABLE(8'hFF), .f2h_sdram1_WRITE(1'b0),
    .f2h_sdram2_clk(clk_pix), .f2h_sdram2_ADDRESS(29'b0), .f2h_sdram2_BURSTCOUNT(8'd1),
    .f2h_sdram2_WAITREQUEST(), .f2h_sdram2_READDATA(), .f2h_sdram2_READDATAVALID(),
    .f2h_sdram2_READ(1'b0), .f2h_sdram2_WRITEDATA(64'b0), .f2h_sdram2_BYTEENABLE(8'hFF), .f2h_sdram2_WRITE(1'b0),
    // lightweight bridge
    .h2f_lw_axi_clk(clk_pix),
    .h2f_lw_AWID(awid), .h2f_lw_AWADDR(awaddr), .h2f_lw_AWLEN(awlen), .h2f_lw_AWSIZE(awsize),
    .h2f_lw_AWBURST(awburst), .h2f_lw_AWLOCK(awlock), .h2f_lw_AWCACHE(awcache), .h2f_lw_AWPROT(awprot),
    .h2f_lw_AWVALID(awvalid), .h2f_lw_AWREADY(awready),
    .h2f_lw_WID(wid), .h2f_lw_WDATA(wdata), .h2f_lw_WSTRB(wstrb), .h2f_lw_WLAST(wlast),
    .h2f_lw_WVALID(wvalid), .h2f_lw_WREADY(wready),
    .h2f_lw_BID(bid), .h2f_lw_BRESP(bresp), .h2f_lw_BVALID(bvalid), .h2f_lw_BREADY(bready),
    .h2f_lw_ARID(arid), .h2f_lw_ARADDR(araddr), .h2f_lw_ARLEN(arlen), .h2f_lw_ARSIZE(arsize),
    .h2f_lw_ARBURST(arburst), .h2f_lw_ARLOCK(arlock), .h2f_lw_ARCACHE(arcache), .h2f_lw_ARPROT(arprot),
    .h2f_lw_ARVALID(arvalid), .h2f_lw_ARREADY(arready),
    .h2f_lw_RID(rid), .h2f_lw_RDATA(rdata), .h2f_lw_RRESP(rresp), .h2f_lw_RLAST(rlast),
    .h2f_lw_RVALID(rvalid), .h2f_lw_RREADY(rready)
  );

  // ---------------- core ----------------
  wire [23:0] vid_rgb; wire vid_de, vid_hs, vid_vs;
  wire scl_oe, sda_oe;
  wire [7:0] leds;
  video_core core (
    .clk(clk_pix), .rst(rst), .clk_audio(clk_audio), .rst_audio(rst_audio),
    .a_avm_address, .a_avm_burstcount, .a_avm_read, .a_avm_waitrequest, .a_avm_readdata, .a_avm_readdatavalid,
    .i2s_sclk, .i2s_lrclk, .i2s_data,
    .awid, .awaddr, .awlen, .awvalid, .awready, .wdata, .wstrb, .wlast, .wvalid, .wready,
    .bid, .bresp, .bvalid, .bready, .arid, .araddr, .arlen, .arvalid, .arready,
    .rid, .rdata, .rresp, .rlast, .rvalid, .rready,
    .avm_address, .avm_burstcount, .avm_read, .avm_waitrequest, .avm_readdata, .avm_readdatavalid,
    .vid_rgb, .vid_de, .vid_hs, .vid_vs,
    .scl_oe, .sda_oe, .sda_in(HDMI_I2C_SDA), .hdmi_int(HDMI_TX_INT), .leds
  );

  // I/O registers (FAST_OUTPUT_REGISTER in the .qsf)
  always @(posedge clk_pix) begin
    HDMI_TX_D  <= vid_rgb;
    HDMI_TX_DE <= vid_de;
    HDMI_TX_HS <= vid_hs;
    HDMI_TX_VS <= vid_vs;
  end

  // Pixel clock to the ADV7513, inverted via DDIO so its rising edge sits
  // mid-way through each data bit.
  altddio_out #(
    .extend_oe_disable("OFF"), .intended_device_family("Cyclone V"), .invert_output("OFF"),
    .lpm_hint("UNUSED"), .lpm_type("altddio_out"), .oe_reg("UNREGISTERED"),
    .power_up_high("OFF"), .width(1)
  ) txclk (
    .datain_h(1'b0), .datain_l(1'b1), .outclock(clk_pix), .dataout(HDMI_TX_CLK),
    .aclr(1'b0), .aset(1'b0), .oe(1'b1), .outclocken(1'b1), .sclr(1'b0), .sset(1'b0), .oe_out()
  );

  // MCLK forwarded through DDIO (not the clock net straight to a pin);
  // SCLK/LRCLK/data are registers in i2s_tx on clk_audio.
  altddio_out #(
    .extend_oe_disable("OFF"), .intended_device_family("Cyclone V"), .invert_output("OFF"),
    .lpm_hint("UNUSED"), .lpm_type("altddio_out"), .oe_reg("UNREGISTERED"),
    .power_up_high("OFF"), .width(1)
  ) mclk_out (
    .datain_h(1'b1), .datain_l(1'b0), .outclock(clk_audio), .dataout(HDMI_MCLK),
    .aclr(1'b0), .aset(1'b0), .oe(1'b1), .outclocken(1'b1), .sclr(1'b0), .sset(1'b0), .oe_out()
  );
  assign HDMI_SCLK  = i2s_sclk;
  assign HDMI_LRCLK = i2s_lrclk;
  assign HDMI_I2S   = i2s_data;

  assign HDMI_I2C_SCL = scl_oe ? 1'b0 : 1'bz;
  assign HDMI_I2C_SDA = sda_oe ? 1'b0 : 1'bz;
  assign LED = {~(pll_locked & apll_locked), leds[6:0]};
endmodule
