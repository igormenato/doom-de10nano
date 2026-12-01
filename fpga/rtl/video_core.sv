// Everything except the HPS atoms, PLL and pins: register file on the
// lightweight HPS-to-FPGA AXI3 bridge, scanout, timing, ADV7513 control.
// Single clock domain (pixel clock).
//
// Register map (lw bridge, base 0xFF200000):
//  0x00 ID        RO  0xD00DF802
//  0x04 CTRL      RW  [0] dma_en (reset 1)  [1] test pattern (reset 0)
//                     [2] W1: re-run ADV7513 init  [3] auto re-init every ~2 s (reset 1)
//                     [4] pal8: 8bpp framebuffer + palette (reset 0 = XRGB8888)
//  0x08 FB_BASE   RW  byte address of the frame (reset 0x3F000000)
//  0x40 PALETTE   W   [31:24] index  [23:0] RGB  (one colour per write)
//  0x0C STATUS    RO  [0] i2c init done [1] init NACK [2] HDMI_TX_INT pin
//                     [3] reader busy [4] fifo valid [31:16] init passes
//  0x10 FRAMES    RO  frame counter (vblank starts)
//  0x14 UNDERFLOW RO  4-pixel groups output without data (while dma_en)
//  0x18 I2C       W:  [7:0] data [15:8] reg [16] 1=read -> starts a transfer
//                 R:  [7:0] last read data [8] busy [9] NACK on last host transfer
//  0x1C WORDS     RO  128-bit words received from f2sdram
//  0x20 STALLS    RO  cycles with read asserted and waitrequest high
//  0x24 POS       RO  [10:0] x  [26:16] y
//  0x28 FIFO      RO  [9:0] fifo level
//  0x2C SCRATCH   RW
//  0x30 A_PLAYED  RO  48 kHz stereo frames played from the ring (not silence)
//  0x100.. audio ring reader CSR (audio_ring_reader.sv), offset = 0x100 + 4*n:
//  0x100 A_CTRL [0] EN   0x104 A_BASE   0x108 A_SIZE   0x10C A_WPTR (SW)
//  0x110 A_RPTR (HW)     0x114 A_UNDERRUN (write clears)  0x118 A_LEVEL  0x11C A_ID 0xA0D10001
module video_core #(parameter int I2C_QDIV = 64, parameter int REINIT_CYCLES = 50_000_000) (
  input  logic         clk,
  input  logic         rst,
  input  logic         clk_audio,           // 24.576 MHz = 512 fs (also MCLK)
  input  logic         rst_audio,
  // f2sdram port 1 (64-bit) Avalon master for the audio ring
  output logic [28:0]  a_avm_address, output logic [3:0] a_avm_burstcount, output logic a_avm_read,
  input  logic         a_avm_waitrequest, input logic [63:0] a_avm_readdata, input logic a_avm_readdatavalid,
  // I2S to ADV7513 (clk_audio domain, registered)
  output logic         i2s_sclk, output logic i2s_lrclk, output logic i2s_data,
  // lw AXI3 slave (32-bit)
  input  logic [11:0]  awid,  input  logic [20:0] awaddr, input logic [3:0] awlen,
  input  logic         awvalid, output logic awready,
  input  logic [31:0]  wdata, input  logic [3:0] wstrb, input logic wlast,
  input  logic         wvalid, output logic wready,
  output logic [11:0]  bid,   output logic [1:0] bresp, output logic bvalid, input logic bready,
  input  logic [11:0]  arid,  input  logic [20:0] araddr, input logic [3:0] arlen,
  input  logic         arvalid, output logic arready,
  output logic [11:0]  rid,   output logic [31:0] rdata, output logic [1:0] rresp,
  output logic         rlast, output logic rvalid, input logic rready,
  // f2sdram Avalon master
  output logic [27:0]  avm_address, output logic [7:0] avm_burstcount, output logic avm_read,
  input  logic         avm_waitrequest, input logic [127:0] avm_readdata, input logic avm_readdatavalid,
  // video out (registered)
  output logic [23:0]  vid_rgb, output logic vid_de, output logic vid_hs, output logic vid_vs,
  // ADV7513 I2C (open drain enables) and interrupt
  output logic         scl_oe, output logic sda_oe, input logic sda_in, input logic hdmi_int,
  output logic [7:0]   leds
);
  // ---------------- registers ----------------
  logic        dma_en, test_pat, auto_reinit, pal8, pal_wr, reinit_pulse, i2c_go, i2c_rw;
  logic [7:0]  pal_idx;
  logic [23:0] pal_col;
  logic [7:0]  i2c_reg, i2c_wdata, i2c_rdata;
  logic        i2c_busy, i2c_nack, init_done, init_nack;
  logic [15:0] init_passes;
  logic [31:0] fb_base, scratch, frames, underflow, words, stalls;
  logic [9:0]  fifo_level;
  logic        rd_busy, fifo_valid_unused;
  logic [10:0] x, y;
  logic        de, hs_n, vs_n, vblank_start;
  logic        a_csr_read, a_csr_write, a_en;
  logic [2:0]  a_csr_addr;
  logic [31:0] a_csr_rdata, a_played;
  logic        a_fifo_wr, a_fifo_rd, a_fifo_empty, a_fifo_full;
  logic [63:0] a_fifo_wdata, a_fifo_rdata;
  logic [5:0]  a_fifo_level;
  logic        a_ur_toggle, a_pl_toggle;
  logic [2:0]  a_ur_sync, a_pl_sync;


  // ---- AXI write: accept AW, then W beats (all beats hit the same reg), then B
  logic        w_active;
  logic [6:0]  w_idx;
  assign awready = !w_active && !bvalid;
  assign wready  = w_active;
  always_ff @(posedge clk) begin
    reinit_pulse <= 1'b0; i2c_go <= 1'b0; pal_wr <= 1'b0;
    if (rst) begin
      w_active <= 1'b0; bvalid <= 1'b0; bresp <= 2'b00;
      dma_en <= 1'b1; test_pat <= 1'b0; auto_reinit <= 1'b1; pal8 <= 1'b0;
      fb_base <= 32'h3F00_0000; scratch <= '0;
    end else begin
      if (awvalid && awready) begin w_active <= 1'b1; w_idx <= awaddr[8:2]; bid <= awid; end
      if (wvalid && wready) begin
        if (wlast) begin w_active <= 1'b0; bvalid <= 1'b1; end
        if (wstrb != 4'b0) case (w_idx)
          7'h01: begin dma_en <= wdata[0]; test_pat <= wdata[1]; reinit_pulse <= wdata[2]; auto_reinit <= wdata[3]; pal8 <= wdata[4]; end
          7'h02: fb_base <= {wdata[31:4], 4'b0};
          7'h06: begin i2c_wdata <= wdata[7:0]; i2c_reg <= wdata[15:8]; i2c_rw <= wdata[16]; i2c_go <= 1'b1; end
          7'h0B: scratch <= wdata;
          7'h10: begin pal_wr <= 1'b1; pal_idx <= wdata[31:24]; pal_col <= wdata[23:0]; end
          default: ;
        endcase
      end
      if (bvalid && bready) bvalid <= 1'b0;
    end
  end

  // ---- AXI read: accept AR, return arlen+1 beats of the same reg
  logic [6:0] r_idx;
  logic [3:0] r_left;
  logic [31:0] reg_q;
  assign arready = !rvalid;
  assign rresp = 2'b00;
  always_comb begin
    case (r_idx)
      7'h00: reg_q = 32'hD00D_F802;
      7'h01: reg_q = {27'b0, pal8, auto_reinit, 1'b0, test_pat, dma_en};
      7'h02: reg_q = fb_base;
      7'h03: reg_q = {init_passes, 11'b0, fifo_valid_unused, rd_busy, hdmi_int, init_nack, init_done};
      7'h04: reg_q = frames;
      7'h05: reg_q = underflow;
      7'h06: reg_q = {22'b0, i2c_nack, i2c_busy, i2c_rdata};
      7'h07: reg_q = words;
      7'h08: reg_q = stalls;
      7'h09: reg_q = {5'b0, y, 5'b0, x};
      7'h0A: reg_q = {22'b0, fifo_level};
      7'h0B: reg_q = scratch;
      7'h0C: reg_q = a_played;
      default: reg_q = 32'hDEAD_BEEF;
    endcase
  end
  always_ff @(posedge clk) begin
    if (rst) begin rvalid <= 1'b0; rlast <= 1'b0; end
    else begin
      if (arvalid && arready) begin
        r_idx <= araddr[8:2]; r_left <= arlen; rid <= arid; rvalid <= 1'b1; rlast <= (arlen == 0);
      end else if (rvalid && rready) begin
        if (r_left == 0) rvalid <= 1'b0;
        else begin r_left <= r_left - 1'b1; rlast <= (r_left == 1); end
      end
    end
  end
  assign rdata = (r_idx[6:3] == 4'h8) ? a_csr_rdata : reg_q;

  // ---------------- audio: DDR ring -> async FIFO -> I2S ----------------
  // CSR: same Avalon semantics as in audio-sim (read latency 1, data held).
  assign a_csr_read  = arvalid && arready && (araddr[8:5] == 4'h8);
  assign a_csr_write = wvalid && wready && (wstrb != 4'b0) && (w_idx[6:3] == 4'h8);
  assign a_csr_addr  = a_csr_write ? w_idx[2:0] : araddr[4:2];

  audio_ring_reader #(.MAX_BURST(8), .FIFO_AW(5)) a_reader (
    .clk, .rst,
    .avs_address(a_csr_addr), .avs_read(a_csr_read), .avs_write(a_csr_write),
    .avs_writedata(wdata), .avs_readdata(a_csr_rdata),
    .avm_address(a_avm_address), .avm_burstcount(a_avm_burstcount), .avm_read(a_avm_read),
    .avm_waitrequest(a_avm_waitrequest), .avm_readdata(a_avm_readdata),
    .avm_readdatavalid(a_avm_readdatavalid),
    .fifo_wr(a_fifo_wr), .fifo_wdata(a_fifo_wdata), .fifo_level(a_fifo_level),
    .enable(a_en), .underrun_pulse(a_ur_sync[2] ^ a_ur_sync[1]));

  async_fifo #(.DW(64), .AW(5)) a_fifo (
    .wclk(clk), .wrst(rst), .wr_en(a_fifo_wr), .wdata(a_fifo_wdata),
    .wfull(a_fifo_full), .wlevel(a_fifo_level),
    .rclk(clk_audio), .rrst(rst_audio), .rd_en(a_fifo_rd),
    .rdata(a_fifo_rdata), .rempty(a_fifo_empty));

  i2s_tx a_i2s (
    .clk(clk_audio), .rst(rst_audio), .enable_async(a_en),
    .fifo_empty(a_fifo_empty), .fifo_rdata(a_fifo_rdata), .fifo_rd(a_fifo_rd),
    .underrun_toggle(a_ur_toggle), .played_toggle(a_pl_toggle),
    .sclk(i2s_sclk), .lrclk(i2s_lrclk), .sdata(i2s_data));

  // toggle -> pulse synchronisers (events >= 20 us apart)
  always_ff @(posedge clk) begin
    if (rst) begin a_ur_sync <= '0; a_pl_sync <= '0; a_played <= '0; end
    else begin
      a_ur_sync <= {a_ur_sync[1:0], a_ur_toggle};
      a_pl_sync <= {a_pl_sync[1:0], a_pl_toggle};
      if (a_pl_sync[2] ^ a_pl_sync[1]) a_played <= a_played + 1'b1;
    end
  end

  // ---------------- video ----------------
  video_timing tg (.clk, .rst, .x, .y, .de, .hs_n, .vs_n, .vblank_start);

  logic [23:0] pix_rgb; logic pix_ok;
  fb_reader rdr (
    .clk, .rst, .enable(dma_en), .pal8, .pal_wr, .pal_idx, .pal_rgb(pal_col),
    .fb_base, .vblank_start,
    .de, .x_nibble(x[3:0]), .pix_rgb, .pix_ok,
    .avm_address, .avm_burstcount, .avm_read, .avm_waitrequest, .avm_readdata, .avm_readdatavalid,
    .underflow_cnt(underflow), .words_cnt(words), .stall_cnt(stalls), .fifo_level, .busy(rd_busy));
  assign fifo_valid_unused = (fifo_level != 0);

  always_ff @(posedge clk) begin
    if (rst) frames <= '0;
    else if (vblank_start) frames <= frames + 1'b1;
  end

  // three-stage delay: fb_reader latches the word, then the M10K/XRGB pixel
  // register, then this output register.
  logic de1, hs1, vs1, de2, hs2, vs2;
  logic [10:0] x1, y1, x2, y2;
  always_ff @(posedge clk) begin
    de1 <= de; hs1 <= hs_n; vs1 <= vs_n; x1 <= x; y1 <= y;
    de2 <= de1; hs2 <= hs1; vs2 <= vs1; x2 <= x1; y2 <= y1;
  end

  // test pattern: 8 vertical colour bars, white 1-pixel border, gradient bottom quarter
  logic [23:0] bars;
  always_comb begin
    bars = 24'h000000;
    // 640/8 = 80 px bars
    case (x2 / 11'd80)
      11'd0: bars = 24'hFFFFFF;  11'd1: bars = 24'hFFFF00;
      11'd2: bars = 24'h00FFFF;  11'd3: bars = 24'h00FF00;
      11'd4: bars = 24'hFF00FF;  11'd5: bars = 24'hFF0000;
      11'd6: bars = 24'h0000FF;  default: bars = 24'h000000;
    endcase
    if (y2 >= 11'd360) bars = {x2[9:2], x2[9:2], x2[9:2]};
    if (x2 == 0 || x2 == 639 || y2 == 0 || y2 == 479) bars = 24'hFFFFFF;
  end

  always_ff @(posedge clk) begin
    vid_de <= de2; vid_hs <= hs2; vid_vs <= vs2;
    if (!de2)                     vid_rgb <= 24'h000000;
    else if (test_pat || !dma_en) vid_rgb <= bars;
    else if (!pix_ok)             vid_rgb <= 24'h400000;   // dark red = underflow
    else                          vid_rgb <= pix_rgb;
  end

  // ---------------- ADV7513 ----------------
  adv7513_i2c #(.QDIV(I2C_QDIV), .REINIT_CYCLES(REINIT_CYCLES)) i2c (
    .clk, .rst, .reinit(reinit_pulse), .auto_reinit,
    .host_go(i2c_go), .host_rw(i2c_rw), .host_reg(i2c_reg), .host_wdata(i2c_wdata),
    .host_rdata(i2c_rdata), .host_busy(i2c_busy), .host_nack(i2c_nack),
    .init_done, .init_nack, .init_passes, .scl_oe, .sda_oe, .sda_in);

  logic a_ur_led;
  always_ff @(posedge clk) begin
    if (rst) a_ur_led <= 1'b0;
    else if (a_ur_sync[2] ^ a_ur_sync[1]) a_ur_led <= 1'b1;
  end
  // [0] vblank heartbeat  [1] HDMI init  [2] dma  [3] reader busy
  // [4] video underflow   [5] pal8       [6] audio underrun (sticky)
  // [7] unused here; de10_video_top overlays PLL unlock
  assign leds = {1'b0, a_ur_led, pal8, (underflow != 0), rd_busy, dma_en, init_done, frames[5]};
endmodule
