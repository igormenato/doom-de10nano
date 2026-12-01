/* fpgagrab: dump the frame the FPGA is scanning out right now (FB_BASE @0xFF200008) as PPM.
 * Checks FPGA user mode + lw bridge out of reset first (same as verify-board.sh). */
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/mman.h>
#include "../de10.h"
int main(int argc, char **argv)
{
    uint32_t lw = de10_lw_base(), fb0 = de10_fb_base();
    if (argc < 2) { fprintf(stderr, "usage: fpgagrab out.ppm\n"); return 1; }
    int fd = open("/dev/mem", O_RDWR | O_SYNC);
    if (fd < 0) { perror("/dev/mem"); return 1; }
    volatile uint32_t *fm = mmap(0, 4096, PROT_READ, MAP_SHARED, fd, 0xFF706000);
    volatile uint32_t *rm = mmap(0, 4096, PROT_READ, MAP_SHARED, fd, 0xFFD05000);
    if ((fm[0] & 7) != 4 || (rm[0x1c / 4] & 2)) { fprintf(stderr, "FPGA not ready\n"); return 1; }
    volatile uint32_t *regs = mmap(0, 4096, PROT_READ, MAP_SHARED, fd, lw);
    uint32_t base = regs[2];
    if (base < fb0 || base > fb0 + 0x00E00000) { fprintf(stderr, "odd FB_BASE %08x\n", base); return 1; }
    const uint32_t *p = mmap(0, 640 * 480 * 4, PROT_READ, MAP_SHARED, fd, base);
    uint32_t *copy = malloc(640 * 480 * 4); memcpy(copy, p, 640 * 480 * 4);
    FILE *o = fopen(argv[1], "wb"); fprintf(o, "P6\n640 480\n255\n");
    size_t nz = 0;
    for (int i = 0; i < 640 * 480; i++) { uint32_t v = copy[i]; nz += (v & 0xffffff) != 0; fputc(v >> 16, o); fputc(v >> 8, o); fputc(v, o); }
    fclose(o);
    fprintf(stderr, "FB_BASE %08x FRAMES %u non-black %zu\n", base, regs[4], nz);
    return 0;
}
