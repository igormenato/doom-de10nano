// audiotool: helpers for the DE10 HDMI audio ring.
//  audiotool mkwav FILE SECONDS   48 kHz S16LE stereo ramp: L = n & 0xffff, R = ~L
//  audiotool mksine FILE SECONDS  1 kHz sine (L) / 1.5 kHz sine (R), -6 dBFS
//  audiotool check [PHYS] [BYTES] mmap the ring (default 0x3F200000, A_SIZE bytes)
//                                 and check the ramp: R == ~L and L(j) - j constant
#include <fcntl.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
#include "../de10.h"

static void wav_header(FILE *f, uint32_t frames) {
  uint32_t data = frames * 4, riff = 36 + data, fmt = 16, rate = 48000, br = rate * 4;
  uint16_t pcm = 1, ch = 2, ba = 4, bits = 16;
  fwrite("RIFF", 1, 4, f); fwrite(&riff, 4, 1, f); fwrite("WAVEfmt ", 1, 8, f);
  fwrite(&fmt, 4, 1, f); fwrite(&pcm, 2, 1, f); fwrite(&ch, 2, 1, f); fwrite(&rate, 4, 1, f);
  fwrite(&br, 4, 1, f); fwrite(&ba, 2, 1, f); fwrite(&bits, 2, 1, f);
  fwrite("data", 1, 4, f); fwrite(&data, 4, 1, f);
}

static volatile uint32_t *map(uint32_t phys, uint32_t len) {
  int fd = open("/dev/mem", O_RDWR | O_SYNC);
  if (fd < 0) { perror("/dev/mem"); exit(1); }
  void *p = mmap(NULL, len, PROT_READ | PROT_WRITE, MAP_SHARED, fd, phys);
  if (p == MAP_FAILED) { perror("mmap"); exit(1); }
  return p;
}

int main(int argc, char **argv) {
  if (argc >= 4 && (!strcmp(argv[1], "mkwav") || !strcmp(argv[1], "mksine"))) {
    uint32_t n = (uint32_t)(atof(argv[3]) * 48000);
    FILE *f = fopen(argv[2], "wb"); if (!f) { perror(argv[2]); return 1; }
    wav_header(f, n);
    for (uint32_t i = 0; i < n; i++) {
      int16_t s[2];
      if (argv[1][2] == 'w') { s[0] = (int16_t)(i & 0xffff); s[1] = (int16_t)~s[0]; }
      else { s[0] = (int16_t)(16383 * sin(2 * M_PI * 1000 * i / 48000.0)); s[1] = (int16_t)(16383 * sin(2 * M_PI * 1500 * i / 48000.0)); }
      fwrite(s, 2, 2, f);
    }
    fclose(f); return 0;
  }
  if (argc >= 2 && !strcmp(argv[1], "check")) {
    volatile uint32_t *regs = map(de10_lw_base(), 4096);
    uint32_t phys = argc > 2 ? strtoul(argv[2], 0, 0) : regs[0x104 / 4];
    uint32_t bytes = argc > 3 ? strtoul(argv[3], 0, 0) : regs[0x108 / 4];
    if (!phys)
      phys = de10_fb_base() + DE10_RING_OFF;
    printf("A_CTRL=%u A_BASE=0x%08x A_SIZE=%u A_WPTR=%u A_RPTR=%u A_UNDERRUN=%u A_PLAYED=%u\n",
           regs[0x100 / 4], regs[0x104 / 4], regs[0x108 / 4], regs[0x10c / 4], regs[0x110 / 4], regs[0x114 / 4], regs[0x30 / 4]);
    if (bytes == 0 || bytes > (1 << 20)) { printf("bad size\n"); return 1; }
    volatile uint32_t *r = map(phys, bytes);
    uint32_t frames = bytes / 4, rmatch = 0, zero = 0, best = 0;
    // histogram of (L - j) mod 65536 to find the dominant offset
    static uint32_t hist[65536];
    for (uint32_t j = 0; j < frames; j++) {
      uint32_t v = r[j]; uint16_t L = v & 0xffff, R = v >> 16;
      if (v == 0) { zero++; continue; }
      if (R == (uint16_t)~L) rmatch++;
      hist[(uint16_t)(L - j)]++;
    }
    for (uint32_t k = 0; k < 65536; k++) if (hist[k] > hist[best]) best = k;
    printf("ring %u frames @0x%08x: %u nonzero, %u with R==~L, %u share offset L-j=%u (%.1f%%)\n",
           frames, phys, frames - zero, rmatch, hist[best], best, 100.0 * hist[best] / (frames ? frames : 1));
    printf("first frames:"); for (int j = 0; j < 4; j++) printf(" %08x", r[j]); printf("\n");
    return 0;
  }
  fprintf(stderr, "usage: audiotool mkwav|mksine FILE SECONDS | check [PHYS] [BYTES]\n");
  return 1;
}
