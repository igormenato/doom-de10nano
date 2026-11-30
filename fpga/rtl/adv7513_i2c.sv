// ADV7513 I2C controller (single master, 7-bit addr 0x39 = 8-bit 0x72).
//  * Runs the init table after reset, on 'reinit', and every ~2 s if 'auto_reinit'
//    (cheap way to survive monitor hot-plug: ADV7513 drops settings on HPD loss).
//  * Host register access: host_go with host_rw (1=read), host_reg, host_wdata.
// No clock stretching (ADV7513 never stretches). ~98 kHz SCL at 25.175 MHz.
module adv7513_i2c #(
  parameter int QDIV = 64,                    // clk cycles per quarter SCL period
  parameter int REINIT_CYCLES = 50_000_000    // ~2 s at 25 MHz
)(
  input  logic       clk,
  input  logic       rst,
  input  logic       reinit,
  input  logic       auto_reinit,
  input  logic       host_go,
  input  logic       host_rw,
  input  logic [7:0] host_reg,
  input  logic [7:0] host_wdata,
  output logic [7:0] host_rdata,
  output logic       host_busy,
  output logic       host_nack,
  output logic       init_done,              // init table completed at least once
  output logic       init_nack,              // a NACK happened in the last init pass
  output logic [15:0] init_passes,
  output logic       scl_oe,                 // 1 = pull SCL low
  output logic       sda_oe,                 // 1 = pull SDA low
  input  logic       sda_in
);
  // ---------------- init table ----------------
  localparam int N_INIT = 40;
  function automatic logic [15:0] init_rom(input int i);
    case (i)
      0:  return 16'hD6C0;  // HPD control: treat HPD as always high (keeps chip up)
      1:  return 16'h4110;  // power up
      2:  return 16'h9803;  // fixed
      3:  return 16'h9902;  // fixed
      4:  return 16'h9AE0;  // fixed
      5:  return 16'h9C30;  // fixed (PLL filter)
      6:  return 16'h9D61;  // fixed, clock divide = 1
      7:  return 16'hA2A4;  // fixed
      8:  return 16'hA3A4;  // fixed
      9:  return 16'hE0D0;  // fixed
      10: return 16'hF900;  // fixed (I2C addr of fixed regs)
      11: return 16'h1520;  // 48 kHz audio fs; input ID 0 = 24-bit RGB 4:4:4, separate syncs
      12: return 16'h1630;  // output 4:4:4, 8 bit/colour
      13: return 16'h1700;  // 4:3 aspect, sync polarity passthrough
      14: return 16'h1800;  // CSC off
      15: return 16'h4080;  // GC packet enable
      16: return 16'h4808;  // video input justification: normal
      17: return 16'h49A8;  // no dither / truncation defaults
      18: return 16'h5510;  // AVI infoframe: RGB, active format info present
      19: return 16'h5618;  // AVI: picture aspect 4:3, active = same as picture
      20: return 16'h96F6;  // clear interrupts
      21: return 16'hAB40;  // default
      22: return 16'hAF06;  // HDMI mode (not DVI): needed for audio
      23: return 16'hBA60;  // no input clock delay
      24: return 16'hD1FF;  // default
      25: return 16'hDE10;  // default (TMDS PLL)
      26: return 16'hE460;  // default (VCO swing)
      27: return 16'hFA7D;  // default
      // ---- audio: I2S 48 kHz 16-bit stereo, N = 6144, CTS automatic
      28: return 16'h0100;  // N[19:16]
      29: return 16'h0218;  // N[15:8]   (N = 0x001800 = 6144)
      30: return 16'h0300;  // N[7:0]
      31: return 16'h0A00;  // [7]=0 CTS automatic, [6:4]=000 I2S input (MiSTer value)
      32: return 16'h0B0E;  // audio clock / MCLK config (as MiSTer)
      33: return 16'h0C04;  // I2S0 enable, standard I2S format
      34: return 16'h1402;  // channel status word length 16 bit
      35: return 16'h0D10;  // I2S word width 16 (right-justified only; as MiSTer)
      36: return 16'h0701;  // CTS[19:16]  manual CTS = 74250 (only used if 0x0A[7]=1;
      37: return 16'h0822;  // CTS[15:8]   written anyway, same as MiSTer)
      38: return 16'h090A;  // CTS[7:0]
      39: return 16'h7301;  // audio infoframe: 2 channels
      default: return 16'h7600;  // [40] speaker allocation FL/FR
    endcase
  endfunction

  // ---------------- bit engine ----------------
  // op codes
  localparam logic [1:0] OP_START = 2'd0, OP_BYTE = 2'd1, OP_RBYTE = 2'd2, OP_STOP = 2'd3;

  logic [7:0]  qcnt;
  logic        qtick;
  logic [1:0]  q;          // quarter within a bit/condition
  logic [3:0]  bitn;       // 0..8 within a byte
  logic [7:0]  sh;
  logic        e_busy;
  logic [1:0]  e_op;
  logic        e_nack;     // NACK seen on last byte
  logic        e_start;
  logic [1:0]  e_start_op;
  logic [7:0]  e_start_byte;

  always_ff @(posedge clk) begin
    if (rst || !e_busy) begin qcnt <= '0; qtick <= 1'b0; end
    else begin
      qtick <= (qcnt == QDIV - 1);
      qcnt  <= (qcnt == QDIV - 1) ? '0 : qcnt + 1'b1;
    end
  end

  logic [7:0] rbyte;
  always_ff @(posedge clk) begin
    if (rst) begin
      e_busy <= 1'b0; scl_oe <= 1'b0; sda_oe <= 1'b0; q <= '0; bitn <= '0; e_nack <= 1'b0;
    end else if (!e_busy) begin
      if (e_start) begin
        e_busy <= 1'b1; e_op <= e_start_op; sh <= e_start_byte; q <= '0; bitn <= '0;
      end
    end else if (qtick) begin
      q <= q + 1'b1;
      case (e_op)
        OP_START: case (q)          // works for start and repeated start
          2'd0: begin sda_oe <= 1'b0; end                    // SDA high (SCL may be low)
          2'd1: begin scl_oe <= 1'b0; end                    // SCL high
          2'd2: begin sda_oe <= 1'b1; end                    // SDA falls while SCL high
          2'd3: begin scl_oe <= 1'b1; e_busy <= 1'b0; end    // SCL low
        endcase
        OP_STOP: case (q)
          2'd0: begin scl_oe <= 1'b1; sda_oe <= 1'b1; end
          2'd1: begin scl_oe <= 1'b0; end
          2'd2: begin sda_oe <= 1'b0; end                    // SDA rises while SCL high
          2'd3: begin e_busy <= 1'b0; end
        endcase
        default: case (q)           // OP_BYTE / OP_RBYTE, 9 bits each
          2'd0: begin
                  scl_oe <= 1'b1;
                  if (bitn < 8) sda_oe <= (e_op == OP_BYTE) ? ~sh[7] : 1'b0;
                  else          sda_oe <= 1'b0;   // ack slot: release (write) / NACK (read)
                end
          2'd1: scl_oe <= 1'b0;
          2'd2: begin
                  if (bitn < 8) begin sh <= {sh[6:0], sda_in}; end
                  else if (e_op == OP_BYTE) e_nack <= sda_in;
                end
          2'd3: begin
                  scl_oe <= 1'b1;
                  if (bitn == 8) begin
                    e_busy <= 1'b0;
                    if (e_op == OP_RBYTE) rbyte <= sh;
                  end
                  bitn <= bitn + 1'b1;
                end
        endcase
      endcase
    end
  end

  // ---------------- transaction sequencer ----------------
  typedef enum logic [2:0] {S_IDLE, S_ISSUE, S_WAIT} s_t;
  s_t s;
  logic [2:0] step;
  logic       t_rw;
  logic [7:0] t_reg, t_data;
  logic       t_is_init;
  logic       t_nack;
  logic [5:0] init_idx;
  logic       init_run;
  logic       host_pend;
  logic       h_rw; logic [7:0] h_reg, h_wdata;
  logic [25:0] reinit_cnt;
  logic       reinit_req;

  // what op/byte belongs to 'step'
  always_comb begin
    e_start_op = OP_STOP; e_start_byte = 8'h00;
    case (step)
      3'd0: e_start_op = OP_START;
      3'd1: begin e_start_op = OP_BYTE; e_start_byte = 8'h72; end
      3'd2: begin e_start_op = OP_BYTE; e_start_byte = t_reg; end
      3'd3: if (!t_rw) begin e_start_op = OP_BYTE; e_start_byte = t_data; end
            else e_start_op = OP_START;
      3'd4: if (!t_rw) e_start_op = OP_STOP;
            else begin e_start_op = OP_BYTE; e_start_byte = 8'h73; end
      3'd5: e_start_op = OP_RBYTE;
      default: e_start_op = OP_STOP;
    endcase
  end
  wire last_step = t_rw ? (step == 3'd6) : (step == 3'd4);

  always_ff @(posedge clk) begin
    if (rst) begin
      s <= S_IDLE; e_start <= 1'b0; init_run <= 1'b1; init_idx <= '0; init_done <= 1'b0;
      init_nack <= 1'b0; host_pend <= 1'b0; host_nack <= 1'b0; host_rdata <= '0;
      reinit_cnt <= '0; reinit_req <= 1'b0; init_passes <= '0; t_nack <= 1'b0;
    end else begin
      e_start <= 1'b0;
      if (host_go) begin host_pend <= 1'b1; h_rw <= host_rw; h_reg <= host_reg; h_wdata <= host_wdata; end
      reinit_cnt <= reinit_cnt + 1'b1;
      if (reinit || (auto_reinit && reinit_cnt == REINIT_CYCLES[25:0])) reinit_req <= 1'b1;
      if (reinit_cnt == REINIT_CYCLES[25:0]) reinit_cnt <= '0;
      case (s)
        S_IDLE: begin
          if (init_run) begin
            {t_reg, t_data} <= init_rom(int'(init_idx)); t_rw <= 1'b0; t_is_init <= 1'b1;
            step <= '0; t_nack <= 1'b0; s <= S_ISSUE;
          end else if (host_pend) begin
            host_pend <= 1'b0;
            t_reg <= h_reg; t_data <= h_wdata; t_rw <= h_rw; t_is_init <= 1'b0;
            step <= '0; t_nack <= 1'b0; s <= S_ISSUE;
          end else if (reinit_req) begin
            reinit_req <= 1'b0; init_run <= 1'b1; init_idx <= '0;
          end
        end
        S_ISSUE: begin e_start <= 1'b1; s <= S_WAIT; end
        S_WAIT: if (!e_start && !e_busy) begin
          if (e_nack && (step == 3'd1 || step == 3'd2 || step == 3'd3 || step == 3'd4)) t_nack <= 1'b1;
          if (last_step) begin
            s <= S_IDLE;
            if (t_is_init) begin
              if (init_idx == 0) init_nack <= 1'b0;
              if (t_nack || e_nack) init_nack <= 1'b1;
              if (init_idx == N_INIT) begin
                init_run <= 1'b0; init_done <= 1'b1; init_passes <= init_passes + 1'b1;
              end else init_idx <= init_idx + 1'b1;
            end else begin
              host_nack <= t_nack;
              if (t_rw) host_rdata <= rbyte;
            end
          end else begin
            step <= step + 1'b1; s <= S_ISSUE;
          end
        end
        default: s <= S_IDLE;
      endcase
    end
  end
  assign host_busy = host_pend || (s != S_IDLE && !t_is_init) || host_go;
endmodule
