// audio_ring_reader.sv - bus-clock side of the HPS -> HDMI audio path.
//
// Linux (ALSA driver) owns a ring buffer of S16LE stereo frames in DDR:
//     byte 0-1 = left, byte 2-3 = right, next frame at +4, ...
// It programs BASE/SIZE over the lightweight HPS-to-FPGA bridge, sets CTRL.EN,
// and advances WPTR every time it has written new audio. This block fetches
// [RPTR, WPTR) from DDR through an f2sdram-style Avalon-MM read master
// (64 bit = 2 frames per beat, bursts up to MAX_BURST) and pushes the beats
// into the dual-clock FIFO that feeds the I2S transmitter.
//
// CSR map (Avalon-MM slave, 32-bit, word address, read latency = 1):
//   0 CTRL      [0] EN. While EN=0 and idle, RPTR is held at 0.
//   1 BASE      ring start, byte address, 8-byte aligned (bits [2:0] ignored)
//   2 SIZE      ring size in bytes, multiple of 8
//   3 WPTR      write offset in bytes from BASE (multiple of 8, < SIZE)
//   4 RPTR  RO  read offset in bytes: everything before it has been fetched
//               and may be overwritten. Up to 2**FIFO_AW beats (64 frames
//               by default, 1.3 ms) are still in flight in the FIFO.
//   5 UNDERRUN  number of 48 kHz frames that played as silence because the
//               FIFO was empty (counted only after the first real frame).
//               Any write clears it.
//   6 LEVEL RO  FIFO occupancy in beats (write-domain view)
//   7 ID    RO  0xA0D1_0001
// Ring empty  <=> RPTR == WPTR, so the writer must leave at least 8 bytes free.
// Change BASE/SIZE only while EN=0.
//
// avm_address is a 64-bit *word* address (byte address >> 3), which is what
// the Cyclone V f2sdram port expects (same as MiSTer's ram_address[31:3]).
// Original code; the ring-in-DDR idea follows MiSTer sys/alsa.sv (GPL-2.0),
// but no MiSTer code is copied here.
module audio_ring_reader #(
    parameter int MAX_BURST = 8,
    parameter int FIFO_AW   = 5,
    parameter int BCW       = $clog2(MAX_BURST) + 1   // was a localparam; Quartus std rejects that here
) (
    input  logic          clk,
    input  logic          rst,
    // CSR slave
    input  logic [2:0]    avs_address,
    input  logic          avs_read,
    input  logic          avs_write,
    input  logic [31:0]   avs_writedata,
    output logic [31:0]   avs_readdata,
    // DDR read master
    output logic [28:0]   avm_address,
    output logic [BCW-1:0] avm_burstcount,
    output logic          avm_read,
    input  logic          avm_waitrequest,
    input  logic [63:0]   avm_readdata,
    input  logic          avm_readdatavalid,
    // FIFO write side
    output logic          fifo_wr,
    output logic [63:0]   fifo_wdata,
    input  logic [FIFO_AW:0] fifo_level,
    // misc
    output logic          enable,
    input  logic          underrun_pulse     // already synchronised to clk
);
    localparam int DEPTH = 1 << FIFO_AW;

    logic [28:0] base_w, size_w, wptr_w, rptr_w;   // all in 64-bit words
    logic [31:0] underruns;

    // ---------------- fetch scheduling ----------------
    logic [28:0] avail, to_end, want;
    logic [FIFO_AW:0] space;
    always_comb begin
        avail  = (wptr_w >= rptr_w) ? (wptr_w - rptr_w) : (size_w - rptr_w + wptr_w);
        to_end = size_w - rptr_w;                    // no wrap inside a burst
        want   = 29'(MAX_BURST);
        if (avail  < want) want = avail;
        if (to_end < want) want = to_end;
        space  = DEPTH[FIFO_AW:0] - fifo_level;
    end

    typedef enum logic [1:0] {IDLE, REQ, DATA} state_t;
    state_t      state;
    logic [BCW-1:0] beats_left;

    // beats go straight into the FIFO; room was reserved before issuing
    assign fifo_wr    = avm_readdatavalid && (state == DATA);
    assign fifo_wdata = avm_readdata;

    always_ff @(posedge clk) begin
        if (rst) begin
            state <= IDLE; avm_read <= 1'b0; avm_address <= '0;
            avm_burstcount <= '0; beats_left <= '0; rptr_w <= '0;
        end else begin
            case (state)
            IDLE: begin
                if (!enable) rptr_w <= '0;
                else if (avail != 0 && 29'(space) >= want) begin
                    avm_address    <= base_w + rptr_w;
                    avm_burstcount <= BCW'(want);
                    beats_left     <= BCW'(want);
                    avm_read       <= 1'b1;
                    state          <= REQ;
                end
            end
            REQ: if (!avm_waitrequest) begin            // command accepted
                avm_read <= 1'b0;
                state    <= DATA;
            end
            DATA: if (avm_readdatavalid) begin
                rptr_w     <= (rptr_w + 29'd1 == size_w) ? '0 : rptr_w + 29'd1;
                beats_left <= beats_left - 1'b1;
                if (beats_left == 1) state <= IDLE;
            end
            default: state <= IDLE;
            endcase
        end
    end

    // ---------------- CSR ----------------
    always_ff @(posedge clk) begin
        if (rst) begin
            enable <= 1'b0; base_w <= '0; size_w <= 29'd1; wptr_w <= '0;
            underruns <= '0; avs_readdata <= '0;
        end else begin
            if (avs_write) begin
                case (avs_address)
                3'd0: enable <= avs_writedata[0];
                3'd1: base_w <= avs_writedata[31:3];
                3'd2: size_w <= avs_writedata[31:3];
                3'd3: wptr_w <= avs_writedata[31:3];
                default: ;
                endcase
            end
            if (avs_write && avs_address == 3'd5) underruns <= '0;
            else if (underrun_pulse)               underruns <= underruns + 1;

            if (avs_read) begin
                case (avs_address)
                3'd0: avs_readdata <= {31'd0, enable};
                3'd1: avs_readdata <= {base_w, 3'b0};
                3'd2: avs_readdata <= {size_w, 3'b0};
                3'd3: avs_readdata <= {wptr_w, 3'b0};
                3'd4: avs_readdata <= {rptr_w, 3'b0};
                3'd5: avs_readdata <= underruns;
                3'd6: avs_readdata <= 32'(fifo_level);
                default: avs_readdata <= 32'hA0D1_0001;
                endcase
            end
        end
    end
endmodule
