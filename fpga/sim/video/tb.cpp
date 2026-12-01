// Verilator testbench for video_core: Avalon memory model with random
// waitrequest/latency, AXI3 register accesses, ADV7513 I2C slave model.
#include "Vvideo_core.h"
#include "verilated.h"
#include "verilated_vcd_c.h"
#include <cstdio>
#include <cstdint>
#include <deque>
#include <vector>
#include <random>

static Vvideo_core* t;
static uint64_t cyc = 0;
static std::mt19937 rng(1234);
static VerilatedVcdC* vcd = nullptr;

// ---------- memory model: frame at 0x3F000000 (and 0x3F200000 for a 2nd buffer)
static const uint32_t BASE = 0x3F000000;
static std::vector<uint32_t> mem(4u << 20 >> 2);   // 4 MiB window
static uint32_t pix_at(uint32_t byteaddr) { return mem[(byteaddr - BASE) >> 2]; }

struct Burst { uint32_t waddr; int left; int delay; };
static std::deque<Burst> q;

// ---------- audio: ring in the same memory window, port 1 (64-bit words)
static const uint32_t ABASE = 0x3F380000, ASIZE = 16384;      // 4096 frames
struct ABurst { uint32_t waddr; int left; int delay; };
static std::deque<ABurst> aq;
static uint64_t t_ps = 0, next_aud_edge = 20345; static int aud_clk = 0;
static const uint64_t PIX_HALF = 19861, AUD_HALF = 20345;     // 25.175 / 24.576 MHz
// I2S receiver
static int rx_prev_sclk = 0, rx_last_lr = 0, rx_cnt = 0; static uint32_t rx_sh = 0;
static std::vector<uint32_t> rx_frames; static uint16_t rx_left = 0;
static void i2s_rx() {
  int sclk = t->i2s_sclk, lr = t->i2s_lrclk, d = t->i2s_data;
  if (sclk && !rx_prev_sclk) {
    if (lr != rx_last_lr) {           // slot boundary: this bit is the delay bit
      uint16_t sample = rx_sh & 0xFFFF;
      if (rx_last_lr == 0) rx_left = sample; else rx_frames.push_back(((uint32_t)sample << 16) | rx_left);
      rx_last_lr = lr; rx_cnt = 0; rx_sh = 0;
    } else {
      rx_cnt++;
      if (rx_cnt >= 1 && rx_cnt <= 16) rx_sh = (rx_sh << 1) | d;
    }
  }
  rx_prev_sclk = sclk;
}
static void advance_audio_to(uint64_t tt) {
  while (next_aud_edge <= tt) {
    aud_clk ^= 1; t->clk_audio = aud_clk; t->eval();
    if (vcd) vcd->dump(next_aud_edge);
    if (aud_clk) i2s_rx();
    next_aud_edge += AUD_HALF;
  }
}

// ---------- I2C slave (ADV7513 @0x72) ----------
struct I2C {
  uint8_t regs[256] = {0};
  int state = 0; // 0 idle, 1 addr, 2 data
  int bit = 0; uint8_t sh = 0; bool rd = false; int byten = 0; uint8_t ptr = 0;
  bool drive_low = false; bool ack_phase = false; bool reading = false;
  int prev_scl = 1, prev_sda = 1; int writes = 0, reads = 0, starts = 0;
  void step(int scl, int sda) {
    if (scl && prev_scl && prev_sda && !sda) { state = 1; bit = 0; sh = 0; byten = 0; drive_low = false; ack_phase=false; reading=false; starts++; }
    else if (scl && prev_scl && !prev_sda && sda) { state = 0; drive_low = false; }
    else if (!prev_scl && scl && state) { // rising: sample
      if (!ack_phase && !reading) { sh = (sh << 1) | sda; bit++; }
      else if (reading && !ack_phase) { bit++; }
      else if (reading && ack_phase) { /* master ack/nack */ if (sda) state = 0; }
    } else if (prev_scl && !scl && state) { // falling: drive
      if (ack_phase) { // end of ack slot
        ack_phase = false; drive_low = false; bit = 0;
        if (reading) { sh = regs[ptr++]; drive_low = !(sh & 0x80); }
      } else if (!reading && bit == 8) {
        // byte received
        bool ack = true;
        if (byten == 0) { ack = ((sh & 0xFE) == 0x72); rd = sh & 1; if (rd) { reading = true; reads++; } }
        else if (byten == 1) ptr = sh;
        else { regs[ptr++] = sh; writes++; }
        byten++; ack_phase = true; drive_low = ack; if (!ack) state = 0;
        if (reading) { /* first data byte sent after ack */ }
      } else if (reading && bit < 8) {
        drive_low = !((sh << bit) & 0x80);
      } else if (reading && bit == 8) { ack_phase = true; drive_low = false; }
    }
    prev_scl = scl; prev_sda = sda;
  }
} adv;

static void tick() {
  // drive inputs (combinational from state before the edge)
  // Avalon slave
  t->avm_waitrequest = (rng() % 100) < 30;
  t->avm_readdatavalid = 0;
  if (!q.empty() && q.front().delay == 0 && (rng() % 100) < 85) {
    Burst& b = q.front();
    for (int i = 0; i < 4; i++) {
      uint32_t a = (b.waddr << 4) + i * 4;
      uint32_t v = (a >= BASE && a < BASE + mem.size() * 4) ? pix_at(a) : 0xA5A5A5A5;
      t->avm_readdata[i] = v;
    }
    t->avm_readdatavalid = 1;
  }
  t->a_avm_waitrequest = (rng() % 100) < 30;
  t->a_avm_readdatavalid = 0;
  if (!aq.empty() && aq.front().delay == 0 && (rng() % 100) < 85) {
    ABurst& b = aq.front(); uint32_t a = b.waddr << 3;
    uint64_t v = 0xDEADDEADDEADDEADull;
    if (a >= BASE && a + 8 <= BASE + mem.size() * 4) v = mem[(a - BASE) >> 2] | ((uint64_t)mem[((a - BASE) >> 2) + 1] << 32);
    t->a_avm_readdata = v; t->a_avm_readdatavalid = 1;
  }
  // I2C bus: open drain
  int scl = !t->scl_oe;
  int sda = !(t->sda_oe || adv.drive_low);
  t->sda_in = sda;
  t->eval();
  // sample handshakes before the edge
  bool issue = t->avm_read && !t->avm_waitrequest;
  uint32_t ia = t->avm_address; int ibc = t->avm_burstcount;
  bool rdv = t->avm_readdatavalid;
  bool a_issue = t->a_avm_read && !t->a_avm_waitrequest;
  uint32_t a_ia = t->a_avm_address; int a_ibc = t->a_avm_burstcount;
  bool a_rdv = t->a_avm_readdatavalid;
  t_ps += PIX_HALF; advance_audio_to(t_ps);
  t->clk = 1; t->eval(); if (vcd) vcd->dump(t_ps);
  t_ps += PIX_HALF; advance_audio_to(t_ps);
  t->clk = 0; t->eval(); if (vcd) vcd->dump(t_ps);
  cyc++;
  if (a_rdv) { ABurst& b = aq.front(); b.waddr++; if (--b.left == 0) aq.pop_front(); }
  if (a_issue) aq.push_back({a_ia, a_ibc, 10 + (int)(rng() % 30)});
  for (auto& b : aq) if (b.delay) { b.delay--; break; }
  if (rdv) { Burst& b = q.front(); b.waddr++; if (--b.left == 0) q.pop_front(); }
  if (issue) q.push_back({ia, ibc, 10 + (int)(rng() % 30)});
  for (auto& b : q) if (b.delay) { b.delay--; break; }
  adv.step(scl, !(t->sda_oe || adv.drive_low));
}

// ---------- AXI master ----------
static void axi_write(uint32_t off, uint32_t v) {
  t->awaddr = off; t->awlen = 0; t->awid = 5; t->awvalid = 1;
  while (true) { t->eval(); bool ok = t->awready; tick(); if (ok) break; }
  t->awvalid = 0;
  t->wdata = v; t->wstrb = 0xF; t->wlast = 1; t->wvalid = 1;
  while (true) { t->eval(); bool ok = t->wready; tick(); if (ok) break; }
  t->wvalid = 0; t->bready = 1;
  while (true) { t->eval(); bool ok = t->bvalid; tick(); if (ok) break; }
  t->bready = 0;
}
static uint32_t axi_read(uint32_t off) {
  t->araddr = off; t->arlen = 0; t->arid = 3; t->arvalid = 1;
  while (true) { t->eval(); bool ok = t->arready; tick(); if (ok) break; }
  t->arvalid = 0; t->rready = 1;
  uint32_t v;
  while (true) { t->eval(); bool ok = t->rvalid; v = t->rdata; tick(); if (ok) break; }
  t->rready = 0;
  return v;
}

int main(int argc, char** argv) {
  Verilated::commandArgs(argc, argv);
  t = new Vvideo_core;
  if (getenv("VCD")) { Verilated::traceEverOn(true); vcd = new VerilatedVcdC; t->trace(vcd, 99); vcd->open("wave.vcd"); }
  // frame A at BASE: gradient + grid; frame B at BASE+2MiB: checker
  for (int y = 0; y < 480; y++) for (int x = 0; x < 640; x++) {
    uint32_t r = x * 255 / 639, g = y * 255 / 479, b = ((x / 32 + y / 32) & 1) ? 0xC0 : 0x20;
    if (x % 64 == 0 || y % 64 == 0) r = g = b = 0xFF;
    mem[y * 640 + x] = 0xFF000000 | (r << 16) | (g << 8) | b;      // X byte = FF (ignored)
    mem[(0x200000 >> 2) + y * 640 + x] = (((x / 40) ^ (y / 40)) & 1) ? 0x00FF8000 : 0x000040FF;
  }
  adv.regs[0x42] = 0x70;  // HPD + monitor sense
  for (uint32_t i = 0; i < ASIZE / 4; i++) {   // ring: L = i, R = 0x8000 ^ (i*7)
    uint32_t L = i & 0xFFFF, R = (0x8000 ^ (i * 7)) & 0xFFFF;
    mem[(ABASE - BASE) / 4 + i] = (R << 16) | L;
  }
  t->rst = 1; t->rst_audio = 1; for (int i = 0; i < 20; i++) tick(); t->rst = 0; t->rst_audio = 0;

  printf("ID=%08x CTRL=%08x FB=%08x\n", axi_read(0x00), axi_read(0x04), axi_read(0x08));

  // run until 3 frames done, capture frame 3
  FILE* f = fopen("frame.raw", "wb");
  std::vector<uint32_t> cap; int frames_seen = 0; bool prev_vs = true; int line = 0; bool prev_de = false;
  uint64_t mism = 0, checked = 0; int capx = 0, capy = 0;
  while (frames_seen < 4) {
    tick();
    bool vs = t->vid_vs;
    if (prev_vs && !vs) frames_seen++;
    prev_vs = vs;
    if (frames_seen == 2 && t->vid_de) {
      uint32_t got = t->vid_rgb;
      uint32_t exp = mem[capy * 640 + capx] & 0xFFFFFF;
      checked++; if (got != exp) { if (mism < 5) printf("mismatch @%d,%d got %06x exp %06x\n", capx, capy, got, exp); mism++; }
      fwrite(&got, 4, 1, f);
      if (++capx == 640) { capx = 0; capy++; }
    }
  }
  fclose(f);
  printf("frame compare: %llu pixels, %llu mismatches\n", (unsigned long long)checked, (unsigned long long)mism);
  uint32_t st = axi_read(0x0C);
  printf("FRAMES=%u UNDERFLOW=%u WORDS=%u STALLS=%u STATUS=%08x\n", axi_read(0x10), axi_read(0x14), axi_read(0x1C), axi_read(0x20), st);
  printf("i2c: starts=%d writes=%d reg41=%02x regD6=%02x regAF=%02x reg15=%02x\n", adv.starts, adv.writes, adv.regs[0x41], adv.regs[0xD6], adv.regs[0xAF], adv.regs[0x15]);
  // host i2c read of 0x42
  axi_write(0x18, (1 << 16) | (0x42 << 8));
  uint32_t r; do { r = axi_read(0x18); } while (r & 0x100);
  printf("host i2c read reg 0x42 -> %08x (expect data 0x70, nack 0)\n", r);
  axi_write(0x18, (0 << 16) | (0x10 << 8) | 0x5A);
  do { r = axi_read(0x18); } while (r & 0x100);
  printf("host i2c write reg 0x10=0x5A -> model reg %02x, status %08x\n", adv.regs[0x10], r);

  // switch buffer mid-frame, check next frame shows buffer B
  axi_write(0x08, BASE + 0x200000);
  uint32_t fr0 = axi_read(0x10);
  while (axi_read(0x10) < fr0 + 2) for (int i = 0; i < 1000; i++) tick();
  // capture one full frame and compare against B
  frames_seen = 0; prev_vs = true; capx = capy = 0; mism = checked = 0;
  while (frames_seen < 2) {
    tick();
    bool vs = t->vid_vs; if (prev_vs && !vs) frames_seen++; prev_vs = vs;
    if (frames_seen == 1 && t->vid_de) {
      uint32_t exp = mem[(0x200000 >> 2) + capy * 640 + capx] & 0xFFFFFF;
      checked++; if (t->vid_rgb != exp) mism++;
      if (++capx == 640) { capx = 0; capy++; }
    }
  }
  printf("buffer switch compare: %llu pixels, %llu mismatches\n", (unsigned long long)checked, (unsigned long long)mism);

  // pal8: 8bpp frame at BASE+3MiB, identity-ish LUT, CTRL.pal8=1
  static uint32_t pal_exp[256];
  for (int i = 0; i < 256; i++) {
    uint32_t rgb = ((i * 3) & 255) << 16 | ((i * 5) & 255) << 8 | ((i * 7) & 255);
    pal_exp[i] = rgb;
    axi_write(0x40, ((uint32_t)i << 24) | rgb);
  }
  const uint32_t P8 = 0x300000;
  for (int y = 0; y < 480; y++)
    for (int x = 0; x < 640; x++) {
      uint8_t idx = (uint8_t)((x * 3 + y * 5) & 255);
      uint32_t a = (P8 + y * 640 + x) >> 2;
      int sh = ((P8 + y * 640 + x) & 3) * 8;
      mem[a] = (mem[a] & ~(0xFFu << sh)) | ((uint32_t)idx << sh);
    }
  axi_write(0x08, BASE + P8);
  axi_write(0x04, 0x19);   // dma_en | auto_reinit | pal8
  printf("pal8 CTRL=%08x FB=%08x\n", axi_read(0x04), axi_read(0x08));
  frames_seen = 0; prev_vs = true; capx = capy = 0; mism = checked = 0;
  while (frames_seen < 3) {
    tick();
    bool vs = t->vid_vs; if (prev_vs && !vs) frames_seen++; prev_vs = vs;
    if (frames_seen == 2 && t->vid_de) {
      uint32_t ba = P8 + capy * 640 + capx;
      uint8_t idx = (mem[ba >> 2] >> ((ba & 3) * 8)) & 0xFF;
      uint32_t exp = pal_exp[idx];
      checked++; if (t->vid_rgb != exp) {
        if (mism < 5) printf("pal8 mismatch @%d,%d idx %u got %06x exp %06x\n", capx, capy, idx, t->vid_rgb, exp);
        mism++;
      }
      if (++capx == 640) { capx = 0; capy++; }
    }
  }
  printf("pal8 compare: %llu pixels, %llu mismatches  WORDS=%u (expect 19200/frame)\n",
         (unsigned long long)checked, (unsigned long long)mism, axi_read(0x1C));

  // test pattern mode
  axi_write(0x04, 0x0B);
  for (int i = 0; i < 1000; i++) tick();
  printf("CTRL=%08x SCRATCH test: ", axi_read(0x04)); axi_write(0x2C, 0x12345678); printf("%08x\n", axi_read(0x2C));
  printf("UNDERFLOW final=%u\n", axi_read(0x14));
  // ---------------- audio ----------------
  printf("A_ID=%08x\n", axi_read(0x11C));
  axi_write(0x104, ABASE); axi_write(0x108, ASIZE); axi_write(0x10C, ASIZE - 8); axi_write(0x100, 1);
  printf("A_CTRL=%08x A_BASE=%08x A_SIZE=%08x A_WPTR=%08x\n", axi_read(0x100), axi_read(0x104), axi_read(0x108), axi_read(0x10C));
  // keep the writer ahead: every ~1 ms set WPTR = RPTR - 8 (ring fully 'written')
  uint32_t pl0 = axi_read(0x30);
  uint64_t t_start = t_ps;
  for (int ms = 0; ms < 200; ms++) {
    for (int i = 0; i < 25175; i++) tick();
    uint32_t rp = axi_read(0x110);
    axi_write(0x10C, (rp + ASIZE - 8) % ASIZE);
    if (ms % 50 == 49) printf("t=%3d ms RPTR=%5u PLAYED=%u UNDERRUN=%u LEVEL=%u\n", ms + 1, rp, axi_read(0x30), axi_read(0x114), axi_read(0x118));
  }
  double secs = (t_ps - t_start) / 1e12;
  uint32_t pl1 = axi_read(0x30);
  printf("played %u frames in %.4f s -> %.1f frames/s\n", pl1 - pl0, secs, (pl1 - pl0) / secs);
  // compare received I2S frames with the ring sequence
  size_t first = 0; while (first < rx_frames.size() && rx_frames[first] == 0) first++;
  uint64_t ok = 0, bad = 0;
  if (first < rx_frames.size()) {
    uint32_t idx = rx_frames[first] & 0xFFFF;   // L = ring index
    for (size_t k = first; k < rx_frames.size(); k++, idx = (idx + 1) % (ASIZE / 4)) {
      uint32_t exp = mem[(ABASE - BASE) / 4 + idx];
      if (rx_frames[k] == exp) ok++; else { if (bad < 5) printf("i2s mismatch k=%zu got %08x exp %08x\n", k, rx_frames[k], exp); bad++; }
    }
  }
  printf("i2s: %zu frames received, first data at %zu (idx %u), %llu ok, %llu bad\n", rx_frames.size(), first,
         first < rx_frames.size() ? rx_frames[first] & 0xFFFF : 0, (unsigned long long)ok, (unsigned long long)bad);
  // stop writer -> must underrun into silence, counter increments
  for (int i = 0; i < 25175 * 120; i++) tick();
  printf("after writer stop: RPTR=%u WPTR=%u UNDERRUN=%u (expect >0) PLAYED=%u\n", axi_read(0x110), axi_read(0x10C), axi_read(0x114), axi_read(0x30));
  axi_write(0x100, 0); for (int i = 0; i < 1000; i++) tick();
  printf("disabled: RPTR=%u (expect 0)\n", axi_read(0x110));
  printf("ADV model: 01..03=%02x %02x %02x 0A=%02x 0B=%02x 0C=%02x 0D=%02x 14=%02x 15=%02x 07..09=%02x %02x %02x\n",
    adv.regs[1], adv.regs[2], adv.regs[3], adv.regs[0x0A], adv.regs[0x0B], adv.regs[0x0C], adv.regs[0x0D], adv.regs[0x14], adv.regs[0x15], adv.regs[7], adv.regs[8], adv.regs[9]);
  if (vcd) vcd->close();
  delete t;
  return 0;
}
