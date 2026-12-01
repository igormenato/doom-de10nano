// Framebuffer scanout: Avalon-MM burst reader (f2sdram, 128-bit) -> FIFO ->
// pixels in step with video_timing. Single clock (pixel clock).
//
// pal8=0: XRGB8888, 4 px / 128-bit word, 76800 words/frame.
// pal8=1: 8-bit indices, 16 px / word, 19200 words/frame; pix_rgb = palette[idx].
//
// Per frame: at vblank_start the reader waits for in-flight reads to drain,
// flushes the FIFO, latches fb_base and fetches the whole frame in BURST-word
// bursts, keeping the FIFO from overflowing.
module fb_reader #(
  parameter int AW_FIFO = 9,                 // 512 x 128 bit
  parameter int BURST   = 32                 // words per burst (512 bytes)
)(
  input  logic         clk,
  input  logic         rst,
  input  logic         enable,
  input  logic         pal8,                 // 1 = 8bpp + palette
  input  logic         pal_wr,
  input  logic [7:0]   pal_idx,
  input  logic [23:0]  pal_rgb,
  input  logic [31:0]  fb_base,              // byte address, 16-byte aligned
  input  logic         vblank_start,
  // pixel side (from video_timing)
  input  logic         de,
  input  logic [3:0]   x_nibble,             // x[3:0]
  output logic [23:0]  pix_rgb,              // valid 1 cycle after de
  output logic         pix_ok,               // 0 = FIFO underflow for this pixel
  // Avalon-MM master
  output logic [27:0]  avm_address,          // 128-bit word address
  output logic [7:0]   avm_burstcount,
  output logic         avm_read,
  input  logic         avm_waitrequest,
  input  logic [127:0] avm_readdata,
  input  logic         avm_readdatavalid,
  // stats
  output logic [31:0]  underflow_cnt,        // 4-pixel groups with no data
  output logic [31:0]  words_cnt,            // total words received
  output logic [31:0]  stall_cnt,            // cycles with read && waitrequest
  output logic [AW_FIFO:0] fifo_level,
  output logic         busy
);
  localparam int DEPTH = 1 << AW_FIFO;

  typedef enum logic [1:0] {IDLE, DRAIN, FETCH} st_t;
  st_t st;

  logic [16:0] req_words;                    // words requested this frame
  logic [9:0]  pending;                      // words requested, not yet returned
  logic [27:0] base_w;
  logic        flush;
  logic        armed;                        // a frame fetch has been started
  logic        fifo_valid, pop;
  logic [127:0] fifo_dout;

  wire issue = avm_read && !avm_waitrequest;
  wire [AW_FIFO+1:0] committed = fifo_level + pending;
  wire room = (committed + BURST) <= DEPTH;

  always_ff @(posedge clk) begin
    if (rst) begin
      st <= IDLE; avm_read <= 1'b0; req_words <= '0; flush <= 1'b1; armed <= 1'b0;
      base_w <= '0; avm_address <= '0;
    end else begin
      flush <= 1'b0;
      if (!enable) armed <= 1'b0;
      if (issue) begin
        avm_read  <= 1'b0;
        req_words <= req_words + 17'(BURST);
      end
      if (vblank_start && enable) begin
        st <= DRAIN;                         // (re)start every frame, even if late
      end else case (st)
        IDLE:  ;
        DRAIN: if (pending == 0 && !avm_read) begin
                 flush     <= 1'b1;
                 base_w    <= fb_base[31:4];
                 req_words <= '0;
                 st        <= FETCH;
                 armed     <= 1'b1;
               end
        FETCH: if (!avm_read && !flush) begin
                 if (req_words >= (pal8 ? 17'd19200 : 17'd76800)) st <= IDLE;
                 else if (room) begin
                   avm_read    <= 1'b1;
                   avm_address <= base_w + req_words;
                 end
               end
        default: st <= IDLE;
      endcase
    end
  end
  assign avm_burstcount = BURST[7:0];
  assign busy = (st != IDLE);

  always_ff @(posedge clk) begin
    if (rst) pending <= '0;
    else pending <= pending + (issue ? 10'(BURST) : 10'd0) - (avm_readdatavalid ? 10'd1 : 10'd0);
  end

  fwft_fifo #(.W(128), .AW(AW_FIFO)) fifo (
    .clk(clk), .flush(flush || rst),
    .wr(avm_readdatavalid), .wdata(avm_readdata),
    .rd(pop), .dout(fifo_dout), .valid(fifo_valid), .level(fifo_level));

  // Pixel side: one word every 4 px (XRGB) or 16 px (pal8).
  // Palette is a registered-read M10K (async read infers LEs). XRGB goes
  // through the same extra register so both modes keep identical latency.
  (* ramstyle = "no_rw_check, M10K" *) logic [23:0] pal [0:255];
  logic [127:0] cur;
  logic         cur_ok, pal8_d, ok_d;
  logic [3:0]   x1;
  logic [23:0]  pal_q, xrgb_q;
  wire          word_start = pal8 ? (x_nibble == 4'd0) : (x_nibble[1:0] == 2'd0);
  wire [7:0]    idx8 = cur[8*x1 +: 8];
  assign pop = de && word_start && fifo_valid;

  always_ff @(posedge clk) begin
    if (rst) begin
      cur_ok <= 1'b0; underflow_cnt <= '0; ok_d <= 1'b0; pal8_d <= 1'b0;
    end else begin
      if (de && word_start) begin
        cur    <= fifo_dout;
        cur_ok <= fifo_valid;
        if (!fifo_valid && enable && armed) underflow_cnt <= underflow_cnt + 1'b1;
      end
      x1 <= x_nibble;
      if (pal_wr) pal[pal_idx] <= pal_rgb;
      pal_q  <= pal[idx8];
      xrgb_q <= cur[32*x1[1:0] +: 24];
      pal8_d <= pal8;
      ok_d   <= cur_ok;
    end
  end
  assign pix_rgb = pal8_d ? pal_q : xrgb_q;
  assign pix_ok  = ok_d;

  always_ff @(posedge clk) begin
    if (rst) begin words_cnt <= '0; stall_cnt <= '0; end
    else begin
      if (avm_readdatavalid) words_cnt <= words_cnt + 1'b1;
      if (avm_read && avm_waitrequest) stall_cnt <= stall_cnt + 1'b1;
    end
  end
endmodule
