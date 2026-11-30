// i2s_tx.sv - audio-clock side: 48 kHz frame timing + I2S serializer.
//
// clk = 24.576 MHz = 512 fs. It is also forwarded to the ADV7513 as MCLK.
// SCLK  = clk / 8   = 3.072 MHz = 64 fs (two 32-bit slots per frame)
// LRCLK = clk / 512 = 48 kHz, low = left, high = right
// Format: Philips/standard I2S (ADV7513 reg 0x0C[1:0] = 00): data changes on
// the SCLK falling edge, MSB one SCLK after the LRCLK edge, 16 valid bits
// (reg 0x14 = 0x02), the remaining 15 bits of each slot are 0.
// Matches Main_MiSTer hdmi_config_audio(): 0x0A=0x00 (I2S), 0x0C=0x04,
// 0x15=0x20 (48 kHz), N = 6144.
//
// One stereo frame is taken from the FIFO per LRCLK period (64-bit FIFO word
// = 2 frames, low half first). If the FIFO is empty the frame is silence and
// underrun_toggle flips (counted only after the first real frame since EN).
// 2026-11-30 fpga-video: added played_toggle (samples-played counter).
// Original code; the format matches MiSTer sys/i2s.v (GPL-2.0), but no code
// is copied from it.
module i2s_tx (
    input  logic        clk,            // 24.576 MHz
    input  logic        rst,
    input  logic        enable_async,   // CTRL.EN from the bus domain
    // FIFO read side (first-word-fall-through)
    input  logic        fifo_empty,
    input  logic [63:0] fifo_rdata,
    output logic        fifo_rd,
    // status back to the bus domain
    output logic        underrun_toggle,
    output logic        played_toggle,   // flips once per real (non-silence) frame
    // I2S pins (all registered on clk, so they are glitch-free)
    output logic        sclk,
    output logic        lrclk,
    output logic        sdata
);
    // CDC: quasi-static enable bit, 2-FF synchroniser
    logic en_q1, en;
    always_ff @(posedge clk) {en, en_q1} <= {en_q1, enable_async};

    logic [8:0]  cnt;                     // position inside the 512-clock frame
    logic [8:0]  cnt_n;
    assign cnt_n = cnt + 9'd1;

    logic [31:0] cur_frame, next_frame;   // {R, L}
    logic [31:0] hi_frame;                // second frame of the last 64-bit word
    logic        have_hi, primed;

    // fetch the next frame mid-frame, well before it is needed
    wire fetch = (cnt == 9'd255);
    assign fifo_rd = fetch && !have_hi && !fifo_empty;

    // serializer: slot k (0..31) of the current half carries bit 16-k for k=1..16
    wire [4:0]  k    = cnt_n[7:3];
    wire        rch  = cnt_n[8];
    wire [15:0] word = rch ? cur_frame[31:16] : cur_frame[15:0];
    wire [3:0]  bidx = 4'(5'd16 - k);   // only used when 1 <= k <= 16
    wire        bit_n = (k >= 5'd1 && k <= 5'd16) ? word[bidx] : 1'b0;

    always_ff @(posedge clk) begin
        if (rst) begin
            cnt <= '0; sclk <= 1'b0; lrclk <= 1'b0; sdata <= 1'b0;
            cur_frame <= '0; next_frame <= '0; hi_frame <= '0;
            have_hi <= 1'b0; primed <= 1'b0; underrun_toggle <= 1'b0;
            played_toggle <= 1'b0;
        end else begin
            cnt   <= cnt_n;
            sclk  <= cnt_n[2];        // falls when cnt_n[2:0] wraps to 0
            lrclk <= cnt_n[8];
            sdata <= bit_n;
            if (cnt_n == 9'd0) cur_frame <= next_frame;   // new frame at LRCLK fall

            if (!en) primed <= 1'b0;
            if (fetch) begin
                if (have_hi) begin
                    next_frame <= hi_frame;
                    have_hi    <= 1'b0;
                    played_toggle <= ~played_toggle;
                end else if (!fifo_empty) begin
                    next_frame <= fifo_rdata[31:0];
                    hi_frame   <= fifo_rdata[63:32];
                    have_hi    <= 1'b1;
                    primed     <= en;
                    played_toggle <= ~played_toggle;
                end else begin
                    next_frame <= '0;                     // silence
                    if (primed && en) underrun_toggle <= ~underrun_toggle;
                end
            end
        end
    end
endmodule
