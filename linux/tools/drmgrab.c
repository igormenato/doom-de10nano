/* drmgrab: dump the framebuffer currently scanned out on a DRM CRTC as PPM.
 * Retries until it reads a non-blank frame (double-buffered clients flip under us).
 * Uses only DRM ioctls (GETCRTC/GETFB2/MAP_DUMB), no /dev/mem. Needs root. */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <drm/drm.h>
#include <drm/drm_mode.h>
static int grab(int fd, const char *out, int allow_blank);
int main(int argc, char **argv) {
    const char *dev = argc > 2 ? argv[2] : "/dev/dri/card0";
    if (argc < 2) { fprintf(stderr, "usage: drmgrab out.ppm [/dev/dri/cardN]\n"); return 1; }
    int fd = open(dev, O_RDWR | O_CLOEXEC);
    if (fd < 0) { perror("open"); return 1; }
    for (int i = 0; i < 200; i++) { int r = grab(fd, argv[1], i == 199); if (r != 2) return r; usleep(5000); }
    return 1;
}
static int grab(int fd, const char *out, int allow_blank) {
    struct drm_mode_card_res res = {0};
    if (ioctl(fd, DRM_IOCTL_MODE_GETRESOURCES, &res)) { perror("getres"); return 1; }
    uint32_t *crtcs = calloc(res.count_crtcs, 4);
    struct drm_mode_card_res res2 = {0};
    res2.crtc_id_ptr = (uintptr_t)crtcs; res2.count_crtcs = res.count_crtcs;
    if (ioctl(fd, DRM_IOCTL_MODE_GETRESOURCES, &res2)) { perror("getres2"); return 1; }
    for (unsigned i = 0; i < res.count_crtcs; i++) {
        struct drm_mode_crtc c = {0}; c.crtc_id = crtcs[i];
        if (ioctl(fd, DRM_IOCTL_MODE_GETCRTC, &c) || !c.fb_id) continue;
        struct drm_mode_fb_cmd2 fb = {0}; fb.fb_id = c.fb_id;
        if (ioctl(fd, DRM_IOCTL_MODE_GETFB2, &fb)) { perror("getfb2 (need root)"); return 1; }
        if (allow_blank) fprintf(stderr, "crtc %u fb %u %ux%u fmt %.4s pitch %u handle %u\n", c.crtc_id, fb.fb_id,
                fb.width, fb.height, (char *)&fb.pixel_format, fb.pitches[0], fb.handles[0]);
        if (!fb.handles[0]) { fprintf(stderr, "no handle\n"); return 1; }
        struct drm_mode_map_dumb md = {0}; md.handle = fb.handles[0];
        if (ioctl(fd, DRM_IOCTL_MODE_MAP_DUMB, &md)) { perror("map_dumb"); return 1; }
        size_t sz = (size_t)fb.pitches[0] * fb.height;
        uint8_t *p = mmap(0, sz, PROT_READ, MAP_SHARED, fd, md.offset);
        if (p == MAP_FAILED) { perror("mmap"); return 1; }
        size_t nz = 0; for (size_t k = 0; k < sz; k += 4) nz += (p[k] | p[k+1] | p[k+2]) != 0;
        if (!nz && !allow_blank) { munmap(p, sz); struct drm_gem_close gc = { .handle = fb.handles[0] }; ioctl(fd, DRM_IOCTL_GEM_CLOSE, &gc); return 2; }
        fprintf(stderr, "non-black pixels: %zu\n", nz / 1);
        FILE *o = fopen(out, "wb");
        fprintf(o, "P6\n%u %u\n255\n", fb.width, fb.height);
        for (unsigned y = 0; y < fb.height; y++)
            for (unsigned x = 0; x < fb.width; x++) {
                uint8_t *px = p + y * fb.pitches[0] + x * 4; /* XRGB8888 little endian: B G R X */
                fputc(px[2], o); fputc(px[1], o); fputc(px[0], o);
            }
        fclose(o);
        return 0;
    }
    fprintf(stderr, "no active crtc\n");
    return 1;
}
