// Verilator testbench for hdmi_audio_top.
//  - 100 MHz bus clock, 24.576 MHz audio clock (independent, incommensurate)
//  - behavioural DDR: Avalon-MM burst slave with random waitrequest, random
//    read latency and random gaps between readdatavalid beats
//  - "CPU"/ALSA writer: fills the DDR ring in random-sized chunks at random
//    1 ms-ish intervals, reads RPTR, writes WPTR over the CSR slave; stalls
//    for 40 ms in the middle to force an underrun
//  - I2S receiver: deserialises SDATA on SCLK rising edges using LRCLK only
#include "Vhdmi_audio_top.h"
#include "verilated.h"
#include "verilated_vcd_c.h"
#include <cstdio>
#include <cstdlib>
#include <cstdint>
#include <vector>
#include <deque>
#include <random>
#include <algorithm>

static Vhdmi_audio_top* top;
static VerilatedVcdC* tfp;
static int64_t now_fs = 0;
static uint64_t bus_n = 0, aud_n = 0;
static const int64_t BUS_HALF_FS = 5000000;                 // 100 MHz
static int64_t aud_t(uint64_t n) { return (int64_t)((long double)n * 1e15L / 49152000.0L); } // 24.576 MHz edges
static const int64_t MS = 1000000000000LL;                  // fs per ms
static const int64_t TRACE_END = 2 * MS;
static std::mt19937 rng(getenv("SEED") ? atoi(getenv("SEED")) : 12345);
static double urand() { return std::uniform_real_distribution<double>(0, 1)(rng); }
static int irand(int a, int b) { return std::uniform_int_distribution<int>(a, b)(rng); }
static int64_t last_ps = -1;
static void dump() {   // VCD in ps; skip sub-ps duplicates
    int64_t ps = now_fs / 1000;
    if (now_fs <= TRACE_END && ps != last_ps) { tfp->dump((uint64_t)ps); last_ps = ps; }
}

// ---------------- DDR model ----------------
static const uint32_t BASE = 0x20000008, SIZE = 4000;      // bytes; 500 words, not a multiple of 8-beat bursts
static const uint32_t BASE_W = BASE >> 3, SIZE_W = SIZE >> 3;
static std::vector<uint64_t> mem(SIZE_W, 0);
struct Job { uint32_t addr; int beats; int lat; };
static std::deque<Job> jobs;
static long n_bursts = 0, n_wrapbursts = 0, n_waits = 0, ddr_errors = 0, max_bc = 0, stable_err = 0;
static uint32_t prev_req_addr = 0, prev_req_bc = 0; static bool prev_req_waited = false;

static void bus_rise() {
    bool req = top->avm_read, wr = top->avm_waitrequest, rdv = top->avm_readdatavalid;
    uint32_t addr = top->avm_address, bc = top->avm_burstcount;
    // Avalon rule: command must be held stable while waitrequest is high
    if (prev_req_waited && req && (addr != prev_req_addr || bc != prev_req_bc)) stable_err++;
    prev_req_waited = req && wr; prev_req_addr = addr; prev_req_bc = bc;
    if (req && wr) n_waits++;

    top->clk_bus = 1; top->eval(); dump();

    if (rdv) { Job& j = jobs.front(); j.addr++; if (--j.beats == 0) jobs.pop_front(); }
    if (req && !wr) {
        if (!jobs.empty()) ddr_errors++;                    // design keeps one burst in flight
        if (bc == 0 || bc > 8 || addr < BASE_W || addr + bc > BASE_W + SIZE_W) ddr_errors++;
        if (addr + bc == BASE_W + SIZE_W) n_wrapbursts++;
        max_bc = std::max<long>(max_bc, bc);
        jobs.push_back({addr, (int)bc, irand(4, 24)});
        n_bursts++;
    }
    top->avm_waitrequest = urand() < 0.3;
    bool v = false;
    if (!jobs.empty()) {
        Job& j = jobs.front();
        if (j.lat > 0) j.lat--;
        else if (urand() < 0.75) {
            v = true;
            uint32_t w = j.addr - BASE_W;   // out-of-ring reads already counted as errors
            top->avm_readdata = (w < SIZE_W) ? mem[w] : 0xDEADBEEFDEADBEEFull;
        }
    }
    top->avm_readdatavalid = v;
    top->eval();
}

// ---------------- I2S receiver / pin checker ----------------
struct Frame { int16_t l, r; int64_t t; };
static std::vector<Frame> rx;
static int prev_sclk = 0, prev_lr = 0, prev_sd = 0, rx_lr = -1, bitpos = 0;
static uint32_t shiftr = 0; static int16_t rxl = 0; static bool have_l = false;
static long edge_violations = 0, pad_violations = 0;
static int64_t lr_first = -1, lr_last = 0, lr_min = INT64_MAX, lr_max = 0; static long lr_cnt = 0;
static int64_t sc_first = -1, sc_last = 0, sc_min = INT64_MAX, sc_max = 0; static long sc_cnt = 0;
static void period(int64_t& first, int64_t& last, int64_t& mn, int64_t& mx, long& cnt) {
    if (first < 0) first = now_fs; else { int64_t p = now_fs - last; mn = std::min(mn, p); mx = std::max(mx, p); }
    last = now_fs; cnt++;
}
static void aud_rise() {
    top->clk_audio = 1; top->eval(); dump();
    int sclk = top->hdmi_sclk, lr = top->hdmi_lrclk, sd = top->hdmi_i2s;
    bool sclk_fall = prev_sclk == 1 && sclk == 0;
    if ((sd != prev_sd || lr != prev_lr) && !sclk_fall) edge_violations++;   // must only move on SCLK fall
    if (!prev_lr && lr) period(lr_first, lr_last, lr_min, lr_max, lr_cnt);
    if (!prev_sclk && sclk) {
        period(sc_first, sc_last, sc_min, sc_max, sc_cnt);
        if (lr != rx_lr) { rx_lr = lr; bitpos = 0; shiftr = 0; } else bitpos++;
        if (bitpos >= 1 && bitpos <= 16) shiftr = (shiftr << 1) | sd;
        if (bitpos > 16 && sd) pad_violations++;
        if (bitpos == 16) {
            if (lr == 0) { rxl = (int16_t)shiftr; have_l = true; }
            else if (have_l) { rx.push_back({rxl, (int16_t)shiftr, now_fs}); have_l = false; }
        }
    }
    prev_sclk = sclk; prev_lr = lr; prev_sd = sd;
}

// advance until one bus rising edge has been processed
static void bus_cycle() {
    for (;;) {
        int64_t tb = (int64_t)(bus_n + 1) * BUS_HALF_FS, ta = aud_t(aud_n + 1);
        if (ta < tb) {
            now_fs = ta; aud_n++;
            if (aud_n & 1) aud_rise(); else { top->clk_audio = 0; top->eval(); dump(); }
        } else {
            now_fs = tb; bus_n++;
            if (bus_n & 1) { bus_rise(); return; }
            top->clk_bus = 0; top->eval(); dump();
        }
    }
}
static void csr_write(int a, uint32_t d) {
    top->avs_address = a; top->avs_writedata = d; top->avs_write = 1; top->eval();
    bus_cycle(); top->avs_write = 0; top->eval();
}
static uint32_t csr_read(int a) {
    top->avs_address = a; top->avs_read = 1; top->eval();
    bus_cycle(); top->avs_read = 0; top->eval();
    return top->avs_readdata;            // read latency 1: registered at that edge
}

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Verilated::traceEverOn(true);
    top = new Vhdmi_audio_top;
    tfp = new VerilatedVcdC; top->trace(tfp, 99); tfp->open("out/wave.vcd");

    // input audio
    std::vector<uint32_t> in;
    { FILE* f = fopen("out/input.raw", "rb"); int16_t s[2];
      while (fread(s, 2, 2, f) == 2)
        in.push_back((uint16_t)s[0] | ((uint32_t)(uint16_t)s[1] << 16));
      fclose(f); }
    const size_t N = in.size() & ~(size_t)1;

    top->rst_bus = 1; top->rst_audio = 1; top->eval();
    for (int i = 0; i < 40; i++) bus_cycle();
    top->rst_bus = 0; top->rst_audio = 0;
    for (int i = 0; i < 10; i++) bus_cycle();

    if (csr_read(7) != 0xA0D10001) { printf("FAIL: ID register\n"); return 1; }
    csr_write(1, BASE); csr_write(2, SIZE); csr_write(3, 0); csr_write(0, 1);
    int64_t t_enable = now_fs;

    const int64_t STALL0 = 250 * MS, STALL1 = 290 * MS, T_CHECK = 420 * MS, T_END = 600 * MS;
    uint32_t wptr = 0; size_t written = 0; int64_t next_service = now_fs + 1 * MS, t_first_wptr = -1;
    uint32_t ur_check = 0; size_t rx_at_check = 0; long services = 0, wptr_wraps = 0; bool checked = false;
    while (now_fs < T_END) {
        if (!checked && now_fs >= T_CHECK) { ur_check = csr_read(5); rx_at_check = rx.size(); checked = true; }
        if (now_fs >= next_service) {
            services++;
            bool stalled = now_fs >= STALL0 && now_fs < STALL1;
            uint32_t rptr = csr_read(4);
            uint32_t used = (wptr + SIZE - rptr) % SIZE, freeb = SIZE - 8 - used;
            if (!stalled && written < N && freeb >= 8) {
                uint32_t chunk = (uint32_t)(freeb * (0.25 + 0.75 * urand())) & ~7u;
                chunk = std::min<uint32_t>(chunk, (uint32_t)((N - written) * 4));
                for (uint32_t b = 0; b < chunk; b += 8) {          // CPU stores into the coherent ring
                    mem[wptr >> 3] = in[written] | ((uint64_t)in[written + 1] << 32);
                    written += 2; wptr += 8; if (wptr == SIZE) { wptr = 0; wptr_wraps++; }
                }
                if (chunk) { csr_write(3, wptr); if (t_first_wptr < 0) t_first_wptr = now_fs; }
            }
            next_service = now_fs + (int64_t)((0.5 + 1.5 * urand()) * MS);
        } else bus_cycle();
    }
    uint32_t ur_end = csr_read(5);
    tfp->close();

    // ---------------- checks ----------------
    FILE* f = fopen("out/recovered.raw", "wb");
    for (auto& fr : rx) fwrite(&fr, 2, 2, f);
    fclose(f);
    f = fopen("out/rx_times_fs.txt", "w");
    for (auto& fr : rx) fprintf(f, "%lld\n", (long long)fr.t);
    fclose(f);

    size_t s0 = 0; while (s0 < rx.size() && rx[s0].l == 0 && rx[s0].r == 0) s0++;
    size_t i = 0, mismatch = 0, first_mm = 0, sil_mid = 0, sil_mid_runs = 0, sil_tail = 0, sil_mid_before_check = 0;
    bool in_run = false;
    for (size_t j = s0; j < rx.size(); j++) {
        uint32_t v = (uint16_t)rx[j].l | ((uint32_t)(uint16_t)rx[j].r << 16);
        if (i < N && v == in[i]) { i++; in_run = false; }
        else if (v == 0) {
            if (i < N) { sil_mid++; if (j < rx_at_check) sil_mid_before_check++; if (!in_run) sil_mid_runs++; in_run = true; }
            else sil_tail++;
        } else { if (!mismatch) first_mm = j; mismatch++; }
    }
    double lr_hz = 1e15 * (lr_cnt - 1) / (double)(lr_last - lr_first);
    double sc_hz = 1e15 * (sc_cnt - 1) / (double)(sc_last - sc_first);
    auto P = [](bool ok) { return ok ? "PASS" : "FAIL"; };
    int fails = 0; auto chk = [&](bool ok) { fails += !ok; return P(ok); };

    printf("sim: %.1f ms, bus cycles %llu, audio cycles %llu, CPU services %ld, ring wraps (writer) %ld\n",
           now_fs / 1e12, (unsigned long long)bus_n / 2, (unsigned long long)aud_n / 2, services, wptr_wraps);
    printf("DDR: bursts %ld (max burstcount %ld), bursts ending at ring end %ld, waitrequest stalls %ld\n",
           n_bursts, max_bc, n_wrapbursts, n_waits);
    printf("[%s] DDR accesses inside ring / one burst in flight / burstcount 1..8: errors=%ld\n", chk(ddr_errors == 0), ddr_errors);
    printf("[%s] Avalon command stable during waitrequest: errors=%ld\n", chk(stable_err == 0), stable_err);
    printf("[%s] LRCLK = %.4f Hz (period min/max %.3f/%.3f us)\n", chk(std::abs(lr_hz - 48000) < 0.01),
           lr_hz, lr_min / 1e9, lr_max / 1e9);
    printf("[%s] SCLK  = %.2f Hz = %.3f fs (period min/max %.3f/%.3f ns)\n", chk(std::abs(sc_hz - 3072000) < 1),
           sc_hz, sc_hz / 48000, sc_min / 1e6, sc_max / 1e6);
    printf("[%s] SDATA/LRCLK change only on SCLK falling edge: violations=%ld; padding bits 17..31 zero: violations=%ld\n",
           chk(edge_violations == 0 && pad_violations == 0), edge_violations, pad_violations);
    printf("[%s] bit-exact: %zu/%zu input frames received in order, %zu mismatching frames%s\n",
           chk(mismatch == 0 && i == N), i, N, mismatch, mismatch ? " (see first_mm)" : "");
    if (mismatch) printf("      first mismatch at rx frame %zu\n", first_mm);
    printf("[%s] underrun: %zu silent frames in %zu run(s) mid-stream (expected 1 run); DUT counter at %.0f ms = %u (TB counted %zu)\n",
           chk(sil_mid_runs == 1 && ur_check == sil_mid_before_check && sil_mid == sil_mid_before_check),
           sil_mid, sil_mid_runs, T_CHECK / 1e12, ur_check, sil_mid_before_check);
    printf("[info] end-of-stream: %zu trailing silent frames, DUT counter at end %u (=> %u after stream end)\n",
           sil_tail, ur_end, ur_end - ur_check);
    printf("[info] startup: %zu leading silent frames (not counted), first audio %.3f ms after first WPTR write\n",
           s0, (rx[s0].t - t_first_wptr) / 1e12);
    (void)t_enable;
    printf("RESULT: %s (%d failing checks)\n", fails ? "FAIL" : "PASS", fails);
    delete top;
    return fails ? 1 : 0;
}
