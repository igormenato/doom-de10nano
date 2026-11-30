// Framebuffer scanout: Avalon-MM burst reader (f2sdram, 128-bit) -> FIFO ->
// XRGB8888 pixels in step with video_timing. Single clock (pixel clock).
//
// Per frame: at vblank_start the reader waits for in-flight reads to drain,
// flushes the FIFO, latches fb_base and fetches the whole frame (WORDS words)
// in BURST-word bursts, keeping the FIFO from overflowing.
module fb_reader #(
  parameter int AW_FIFO = 9,                 // 512 x 128 bit
  parameter int BURST   = 32,                // words per burst (512 bytes)
  parameter int WORDS   = 640*480/4          // 128-bit words per frame
)(
  input  logic         clk,
  input  logic         rst,
  input  logic         enable,
  input  logic [31:0]  fb_base,              // byte address, 16-byte aligned
  input  logic         vblank_start,
  // pixel side (from video_timing)
  input  logic         de,
  input  logic [1:0]   x_lsb,                // x[1:0]
  output logic [23:0]  pix_rgb,              // valid 1 cycle after de/x_lsb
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
        req_words <= req_words + BURST;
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
                 if (req_words >= WORDS) st <= IDLE;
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

  // Pixel side: grab one word per 4 pixels at x%4==0.
  logic [127:0] cur;
  logic         cur_ok;
  logic [1:0]   x1;
  assign pop = de && (x_lsb == 2'd0) && fifo_valid;

  always_ff @(posedge clk) begin
    if (rst) begin
      cur_ok <= 1'b0; underflow_cnt <= '0;
    end else if (de && x_lsb == 2'd0) begin
      cur    <= fifo_dout;
      cur_ok <= fifo_valid;
      if (!fifo_valid && enable && armed) underflow_cnt <= underflow_cnt + 1'b1;
    end
    x1 <= x_lsb;
  end

  always_comb begin
    case (x1)
      2'd0: pix_rgb = cur[23:0];
      2'd1: pix_rgb = cur[55:32];
      2'd2: pix_rgb = cur[87:64];
      default: pix_rgb = cur[119:96];
    endcase
  end
  assign pix_ok = cur_ok;

  always_ff @(posedge clk) begin
    if (rst) begin words_cnt <= '0; stall_cnt <= '0; end
    else begin
      if (avm_readdatavalid) words_cnt <= words_cnt + 1'b1;
      if (avm_read && avm_waitrequest) stall_cnt <= stall_cnt + 1'b1;
    end
  end
endmodule
