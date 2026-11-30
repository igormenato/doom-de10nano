// fbtest: draw a test image into /dev/fb0 (640x480 XRGB8888).
//  fbtest            static pattern: 8 colour bars on top, RGB gradients,
//                    64-px white grid, red/green/blue corner markers
//  fbtest anim N     also bounce a yellow square for N seconds
//  fbtest fill RRGGBB  solid colour
#include <fcntl.h>
#include <linux/fb.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

static uint32_t *fb; static int W, H, S;
static void px(int x, int y, uint32_t c) { if (x >= 0 && y >= 0 && x < W && y < H) fb[y * S + x] = c; }
static void rect(int x0, int y0, int w, int h, uint32_t c) { for (int y = y0; y < y0 + h; y++) for (int x = x0; x < x0 + w; x++) px(x, y, c); }

static void pattern(void) {
  static const uint32_t bars[8] = {0xFFFFFF, 0xFFFF00, 0x00FFFF, 0x00FF00, 0xFF00FF, 0xFF0000, 0x0000FF, 0x000000};
  for (int y = 0; y < H; y++)
    for (int x = 0; x < W; x++) {
      uint32_t c;
      if (y < H / 3) c = bars[x * 8 / W];
      else if (y < 2 * H / 3) { int v = x * 255 / (W - 1); c = (y < H / 3 + H / 9) ? v << 16 : (y < H / 3 + 2 * H / 9) ? v << 8 : v; }
      else { int v = x * 255 / (W - 1); c = (v << 16) | (v << 8) | v; }
      if (x % 64 == 0 || y % 64 == 0) c = 0x808080;
      fb[y * S + x] = c;
    }
  rect(0, 0, 32, 32, 0xFF0000);          // top-left red
  rect(W - 32, 0, 32, 32, 0x00FF00);     // top-right green
  rect(0, H - 32, 32, 32, 0x0000FF);     // bottom-left blue
  rect(W - 32, H - 32, 32, 32, 0xFFFFFF);// bottom-right white
  for (int i = 0; i < W; i++) { px(i, 0, 0xFFFFFF); px(i, H - 1, 0xFFFFFF); }
  for (int i = 0; i < H; i++) { px(0, i, 0xFFFFFF); px(W - 1, i, 0xFFFFFF); }
}

int main(int argc, char **argv) {
  int fd = open("/dev/fb0", O_RDWR);
  if (fd < 0) { perror("/dev/fb0"); return 1; }
  struct fb_var_screeninfo v; struct fb_fix_screeninfo f;
  ioctl(fd, FBIOGET_VSCREENINFO, &v); ioctl(fd, FBIOGET_FSCREENINFO, &f);
  W = v.xres; H = v.yres; S = f.line_length / 4;
  printf("fb0: %s %dx%d bpp=%d stride=%d smem_start=0x%lx len=%u\n", f.id, W, H, v.bits_per_pixel, f.line_length, f.smem_start, f.smem_len);
  fb = mmap(NULL, f.line_length * H, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
  if (fb == MAP_FAILED) { perror("mmap"); return 1; }
  if (argc > 2 && !strcmp(argv[1], "fill")) { uint32_t c = strtoul(argv[2], 0, 16); for (int i = 0; i < S * H; i++) fb[i] = c; }
  else pattern();
  msync(fb, f.line_length * H, MS_SYNC);
  if (argc > 2 && !strcmp(argv[1], "anim")) {
    int secs = atoi(argv[2]); int x = 100, y = 100, dx = 4, dy = 3;
    time_t end = time(0) + secs;
    while (time(0) < end) {
      rect(x, y, 48, 48, 0x202020);
      x += dx; y += dy; if (x < 0 || x > W - 48) dx = -dx; if (y < 0 || y > H - 48) dy = -dy;
      rect(x, y, 48, 48, 0xFFFF00);
      msync(fb, f.line_length * H, MS_SYNC);
      usleep(16000);
    }
  }
  return 0;
}
