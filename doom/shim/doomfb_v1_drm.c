/* doomfb.so — LD_PRELOAD shim for crispy-doom on the DE10-Nano.
 *
 * Problem: on this board the only display is simpledrm (no GPU). SDL2's kmsdrm
 * backend can only present through EGL, i.e. Mesa llvmpipe, which manages ~12 fps
 * on the Cortex-A9; its "software" renderer path presents nothing (black screen).
 *
 * Fix (no fork of crispy-doom): crispy hands every finished frame to SDL with
 * SDL_UpdateTexture(texture, NULL, argb_pixels, pitch). We grab that 320x200
 * (or 640x400 hires) ARGB8888 frame, scale it (2x horizontally, 2.4x vertically =
 * 4:3 aspect correct) straight into a DRM dumb buffer shown on the CRTC, and tell
 * simpledrm it is dirty. The SDL render calls become no-ops. SDL itself runs with
 * SDL_VIDEODRIVER=evdev (dummy video + evdev keyboard/mouse input).
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>
#include <drm/drm.h>
#include <drm/drm_mode.h>

typedef struct SDL_Texture SDL_Texture;
typedef struct SDL_Renderer SDL_Renderer;
typedef struct { int x, y, w, h; } SDL_Rect;

static int fd = -1, ok = 0, W, H, pitch;
static uint32_t *fbmem, fb_id;
static uint16_t ymap[2048];
static int fbmode_w, fbmode_h, src_w, src_h;

static int init_drm(void)
{
    const char *dev = getenv("DOOMFB_DEVICE") ? getenv("DOOMFB_DEVICE") : "/dev/dri/card0";
    fd = open(dev, O_RDWR | O_CLOEXEC);
    if (fd < 0) { perror("doomfb: open"); return 0; }
    struct drm_mode_card_res r = {0};
    if (ioctl(fd, DRM_IOCTL_MODE_GETRESOURCES, &r)) return 0;
    uint32_t crtcs[8], conns[8], encs[8];
    if (r.count_crtcs > 8 || r.count_connectors > 8 || r.count_encoders > 8) return 0;
    r.crtc_id_ptr = (uintptr_t)crtcs; r.connector_id_ptr = (uintptr_t)conns;
    r.encoder_id_ptr = (uintptr_t)encs; r.fb_id_ptr = 0; r.count_fbs = 0;
    if (ioctl(fd, DRM_IOCTL_MODE_GETRESOURCES, &r)) return 0;
    struct drm_mode_modeinfo modes[8];
    struct drm_mode_get_connector c = {0};
    c.connector_id = conns[0];
    if (ioctl(fd, DRM_IOCTL_MODE_GETCONNECTOR, &c)) return 0;
    if (c.count_modes < 1) return 0;
    if (c.count_modes > 8) c.count_modes = 8;
    c.modes_ptr = (uintptr_t)modes; c.count_props = 0; c.count_encoders = 0;
    if (ioctl(fd, DRM_IOCTL_MODE_GETCONNECTOR, &c)) return 0;
    W = modes[0].hdisplay; H = modes[0].vdisplay;
    struct drm_mode_create_dumb cd = { .height = H, .width = W, .bpp = 32 };
    if (ioctl(fd, DRM_IOCTL_MODE_CREATE_DUMB, &cd)) { perror("doomfb: create_dumb"); return 0; }
    pitch = cd.pitch;
    struct drm_mode_fb_cmd2 f = { .width = W, .height = H, .pixel_format = 0x34325258 /* XR24 */ };
    f.handles[0] = cd.handle; f.pitches[0] = cd.pitch;
    if (ioctl(fd, DRM_IOCTL_MODE_ADDFB2, &f)) { perror("doomfb: addfb2"); return 0; }
    fb_id = f.fb_id;
    struct drm_mode_map_dumb md = { .handle = cd.handle };
    if (ioctl(fd, DRM_IOCTL_MODE_MAP_DUMB, &md)) return 0;
    fbmem = mmap(0, cd.size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, md.offset);
    if (fbmem == MAP_FAILED) return 0;
    memset(fbmem, 0, cd.size);
    struct drm_mode_crtc sc = {0};
    sc.crtc_id = crtcs[0]; sc.fb_id = fb_id; sc.set_connectors_ptr = (uintptr_t)&conns[0];
    sc.count_connectors = 1; sc.mode = modes[0]; sc.mode_valid = 1;
    if (ioctl(fd, DRM_IOCTL_MODE_SETCRTC, &sc)) { perror("doomfb: setcrtc (is another DRM client running?)"); return 0; }
    fprintf(stderr, "doomfb: scanning out %dx%d via fb %u on crtc %u\n", W, H, fb_id, crtcs[0]);
    return 1;
}

static void blit(const uint32_t *src, int sw, int sh, int spitch)
{
    if (sw != src_w || sh != src_h) {
        src_w = sw; src_h = sh;
        /* 4:3 output: source fills the full screen height, width = H*4/3 centered */
        fbmode_w = H * 4 / 3; if (fbmode_w > W) fbmode_w = W;
        fbmode_h = H;
        for (int y = 0; y < fbmode_h && y < 2048; y++) ymap[y] = (uint16_t)((y * sh) / fbmode_h);
        fprintf(stderr, "doomfb: source %dx%d -> %dx%d\n", sw, sh, fbmode_w, fbmode_h);
    }
    int x0 = (W - fbmode_w) / 2;
    int sp = spitch / 4, dp = pitch / 4;
    int prev = -1;
    uint32_t *prevrow = NULL;
    for (int y = 0; y < fbmode_h; y++) {
        uint32_t *d = fbmem + y * dp + x0;
        int sy = ymap[y];
        if (sy == prev) { memcpy(d, prevrow, fbmode_w * 4); continue; }
        const uint32_t *s = src + sy * sp;
        if (fbmode_w == 2 * sw) {
            for (int x = 0; x < sw; x++) { uint32_t p = s[x]; d[2 * x] = p; d[2 * x + 1] = p; }
        } else if (fbmode_w == sw) {
            memcpy(d, s, sw * 4);
        } else {
            for (int x = 0; x < fbmode_w; x++) d[x] = s[(x * sw) / fbmode_w];
        }
        prev = sy; prevrow = d;
    }
    struct drm_mode_fb_dirty_cmd dc = { .fb_id = fb_id };
    ioctl(fd, DRM_IOCTL_MODE_DIRTYFB, &dc);
}

int SDL_UpdateTexture(SDL_Texture *t, const SDL_Rect *rect, const void *pixels, int p)
{
    static int (*real)(SDL_Texture *, const SDL_Rect *, const void *, int);
    static int (*query)(SDL_Texture *, uint32_t *, int *, int *, int *);
    if (!real) { real = dlsym(RTLD_NEXT, "SDL_UpdateTexture"); query = dlsym(RTLD_NEXT, "SDL_QueryTexture"); }
    uint32_t fmt = 0; int acc, w = 0, h = 0;
    static int logged;
    if (!rect && query && query(t, &fmt, &acc, &w, &h) == 0 && (fmt == 0x16362004 /* ARGB8888 */ || fmt == 0x16161804 /* XRGB8888 */)
        && w >= 320 && h >= 200) {
        if (!logged++) fprintf(stderr, "doomfb: hooked texture %dx%d fmt 0x%08x\n", w, h, fmt);
        if (!ok && fd < 0) ok = init_drm();
        if (ok) { blit(pixels, w, h, p); return 0; }
    }
    if (getenv("DOOMFB_DEBUG") && logged < 5) { logged++; fprintf(stderr, "doomfb: pass-through texture %dx%d fmt 0x%08x\n", w, h, fmt); }
    return real(t, rect, pixels, p);
}

/* While we own the screen, SDL's own drawing is wasted work. */
int SDL_RenderCopy(SDL_Renderer *r, SDL_Texture *t, const SDL_Rect *s, const SDL_Rect *d)
{
    static int (*real)(SDL_Renderer *, SDL_Texture *, const SDL_Rect *, const SDL_Rect *);
    if (ok) return 0;
    if (!real) real = dlsym(RTLD_NEXT, "SDL_RenderCopy");
    return real(r, t, s, d);
}

int SDL_RenderClear(SDL_Renderer *r)
{
    static int (*real)(SDL_Renderer *);
    if (ok) return 0;
    if (!real) real = dlsym(RTLD_NEXT, "SDL_RenderClear");
    return real(r);
}

void SDL_RenderPresent(SDL_Renderer *r)
{
    static void (*real)(SDL_Renderer *);
    if (ok) return;
    if (!real) real = dlsym(RTLD_NEXT, "SDL_RenderPresent");
    real(r);
}
