/* doomfb.so — LD_PRELOAD display shim for crispy-doom on the DE10-Nano.
 *
 * crispy renders into an 8-bit "screenbuffer", converts it to XRGB with
 * SDL_LowerBlit(screenbuffer -> argbbuffer), uploads it with SDL_UpdateTexture
 * and presents through an SDL renderer. On this board SDL can't present fast
 * (no GPU), so we take over:
 *
 *  FPGA mode (default): the palette conversion and the 320x200/640x400 -> 640x480
 *    scale are done in one pass straight into one of three frame buffers in the
 *    reserved DDR window (0x3F400000/0x3F600000/0x3F800000, mmap'd via /dev/mem).
 *    The frame is shown by writing the fpga-video FB_BASE register (0xFF200008),
 *    which the scanout latches at vblank_start -> tear-free page flipping.
 *    DOOMFB_VSYNC=1 (default) waits for the flip to latch (FRAMES @0xFF200010),
 *    i.e. real 60 Hz vsync; DOOMFB_VSYNC=0 = mailbox (never blocks, newest frame wins).
 *    On exit FB_BASE goes back to 0x3F000000 (the simpledrm console).
 *  DRM mode (fallback, DOOMFB_MODE=drm or FPGA not ready): scale into a DRM dumb
 *    buffer + DIRTYFB, simpledrm copies it to the scanout memory.
 *
 *  DOOMFB_AFFINITY=1 (default): game thread on CPU1, every other thread (SDL audio,
 *    music decode) on CPU0.  DOOMFB_STATS=1: timing every 5 s on stderr.
 *  DOOMFB_ASPECT=stretch (default, 4:3 like the original) | letterbox (640x400 1:1, hires only)
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sched.h>
#include <dirent.h>
#include <pthread.h>
#include <time.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <unistd.h>
#include <drm/drm.h>
#include <drm/drm_mode.h>
#include "de10.h"

/* minimal SDL2 ABI (stable since 2.0) */
typedef struct { uint8_t r, g, b, a; } SDL_Color;
typedef struct { int ncolors; SDL_Color *colors; uint32_t version; int refcount; } SDL_Palette;
typedef struct { uint32_t format; SDL_Palette *palette; uint8_t BitsPerPixel, BytesPerPixel; } SDL_PixelFormat;
typedef struct { uint32_t flags; SDL_PixelFormat *format; int w, h, pitch; void *pixels; } SDL_Surface;
typedef struct SDL_Texture SDL_Texture;
typedef struct SDL_Renderer SDL_Renderer;
typedef struct { int x, y, w, h; } SDL_Rect;

#define OUT_W 640
#define OUT_H 480
static uint32_t regs_phys = DE10_LW_FALLBACK;
static uint32_t fb_console = DE10_FB_FALLBACK;
static uint32_t fb_phys[3] = {
	DE10_FB_FALLBACK + DE10_DOOMFB0_OFF,
	DE10_FB_FALLBACK + DE10_DOOMFB0_OFF + DE10_DOOMFB_STRIDE,
	DE10_FB_FALLBACK + DE10_DOOMFB0_OFF + 2 * DE10_DOOMFB_STRIDE,
};

static int mode;                 /* 0 = not initialised, 1 = fpga, 2 = drm, -1 = failed */
static int vsync = 1, stats, letterbox, threaded = 1;
static volatile uint32_t *regs;  /* fpga-video registers */
static uint32_t *fbuf[3];
static int disp = 0, pend = -1;  /* buffer indices: displayed, pending flip */
static uint32_t pend_frames;
/* drm fallback */
static int dfd = -1, dpitch; static uint32_t *dmem, dfb_id;

static SDL_Surface *pending_src; /* 8/32-bit screenbuffer captured from SDL_LowerBlit */
static uint32_t lut[256], glut[256], lut_version = 0xffffffff; static SDL_Palette *lut_pal;
static uint32_t rowbuf[OUT_W] __attribute__((aligned(64)));

static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec * 1e-9; }
static double st_t0, st_conv, st_wait, st_last; static int st_n, st_shown; static uint32_t st_f0;

static void *map_phys(int fd, uint32_t phys, size_t len)
{
    void *p = mmap(0, len, PROT_READ | PROT_WRITE, MAP_SHARED, fd, phys);
    return p == MAP_FAILED ? NULL : p;
}

static void restore_console(void)
{
    if (regs) { regs[2] = fb_console; }
}
static void on_signal(int sig) { restore_console(); signal(sig, SIG_DFL); raise(sig); }

static void set_affinity(void)
{
    if (getenv("DOOMFB_AFFINITY") && !atoi(getenv("DOOMFB_AFFINITY"))) return;
    cpu_set_t game, other; CPU_ZERO(&game); CPU_ZERO(&other); CPU_SET(1, &game); CPU_SET(0, &other);
    pid_t me = syscall(SYS_gettid);
    sched_setaffinity(me, sizeof game, &game);
    DIR *d = opendir("/proc/self/task"); struct dirent *e;
    while (d && (e = readdir(d))) {
        pid_t t = atoi(e->d_name);
        if (t > 0 && t != me) sched_setaffinity(t, sizeof other, &other);
    }
    if (d) closedir(d);
}

static int init_fpga(void)
{
    if (getenv("DOOMFB_MODE") && !strcmp(getenv("DOOMFB_MODE"), "drm")) return 0;
    int fd = open("/dev/mem", O_RDWR | O_SYNC | O_CLOEXEC);
    if (fd < 0) { perror("doomfb: /dev/mem"); return 0; }
    /* only touch the lightweight bridge if the FPGA is configured and the bridge is out of reset,
     * otherwise the read would hang the bus (same check as verify-board.sh) */
    volatile uint32_t *fpgamgr = map_phys(fd, 0xFF706000u, 4096);
    volatile uint32_t *rstmgr = map_phys(fd, 0xFFD05000u, 4096);
    if (!fpgamgr || !rstmgr) return 0;
    uint32_t stat = fpgamgr[0], brg = rstmgr[0x1c / 4];
    munmap((void *)fpgamgr, 4096); munmap((void *)rstmgr, 4096);
    if ((stat & 7) != 4 || (brg & 2)) { fprintf(stderr, "doomfb: FPGA not in user mode / lw bridge in reset (stat %x brg %x) -> drm mode\n", stat, brg); return 0; }
    regs_phys = de10_lw_base();
    fb_console = de10_fb_base();
    fb_phys[0] = fb_console + DE10_DOOMFB0_OFF;
    fb_phys[1] = fb_phys[0] + DE10_DOOMFB_STRIDE;
    fb_phys[2] = fb_phys[1] + DE10_DOOMFB_STRIDE;
    regs = map_phys(fd, regs_phys, 4096);
    if (!regs) return 0;
    if (regs[2] != fb_console && (regs[2] < fb_phys[0] || regs[2] > fb_phys[2])) {
        fprintf(stderr, "doomfb: unexpected FB_BASE %08x -> drm mode\n", regs[2]); regs = NULL; return 0;
    }
    for (int i = 0; i < 3; i++) {
        fbuf[i] = map_phys(fd, fb_phys[i], OUT_W * OUT_H * 4);
        if (!fbuf[i]) { perror("doomfb: mmap fb"); regs = NULL; return 0; }
        memset(fbuf[i], 0, OUT_W * OUT_H * 4);
    }
    disp = 0; pend = -1;
    regs[2] = fb_phys[0];
    atexit(restore_console);
    int sigs[] = { SIGTERM, SIGINT, SIGHUP, SIGSEGV, SIGABRT, SIGBUS, SIGQUIT };
    for (unsigned i = 0; i < sizeof sigs / sizeof *sigs; i++) signal(sigs[i], on_signal);
    fprintf(stderr, "doomfb: FPGA mode, triple buffer @%08x/%08x/%08x, vsync=%d\n", fb_phys[0], fb_phys[1], fb_phys[2], vsync);
    return 1;
}

static int init_drm(void)
{
    const char *dev = getenv("DOOMFB_DEVICE") ? getenv("DOOMFB_DEVICE") : "/dev/dri/card0";
    dfd = open(dev, O_RDWR | O_CLOEXEC);
    if (dfd < 0) { perror("doomfb: open"); return 0; }
    struct drm_mode_card_res r = {0};
    if (ioctl(dfd, DRM_IOCTL_MODE_GETRESOURCES, &r)) return 0;
    uint32_t crtcs[8], conns[8], encs[8];
    if (r.count_crtcs > 8 || r.count_connectors > 8 || r.count_encoders > 8) return 0;
    r.crtc_id_ptr = (uintptr_t)crtcs; r.connector_id_ptr = (uintptr_t)conns;
    r.encoder_id_ptr = (uintptr_t)encs; r.fb_id_ptr = 0; r.count_fbs = 0;
    if (ioctl(dfd, DRM_IOCTL_MODE_GETRESOURCES, &r)) return 0;
    struct drm_mode_modeinfo modes[8];
    struct drm_mode_get_connector c = {0};
    c.connector_id = conns[0];
    if (ioctl(dfd, DRM_IOCTL_MODE_GETCONNECTOR, &c) || c.count_modes < 1) return 0;
    if (c.count_modes > 8) c.count_modes = 8;
    c.modes_ptr = (uintptr_t)modes; c.count_props = 0; c.count_encoders = 0;
    if (ioctl(dfd, DRM_IOCTL_MODE_GETCONNECTOR, &c)) return 0;
    if (modes[0].hdisplay != OUT_W || modes[0].vdisplay != OUT_H) { fprintf(stderr, "doomfb: mode %dx%d unsupported\n", modes[0].hdisplay, modes[0].vdisplay); return 0; }
    struct drm_mode_create_dumb cd = { .height = OUT_H, .width = OUT_W, .bpp = 32 };
    if (ioctl(dfd, DRM_IOCTL_MODE_CREATE_DUMB, &cd)) return 0;
    dpitch = cd.pitch;
    struct drm_mode_fb_cmd2 f = { .width = OUT_W, .height = OUT_H, .pixel_format = 0x34325258 };
    f.handles[0] = cd.handle; f.pitches[0] = cd.pitch;
    if (ioctl(dfd, DRM_IOCTL_MODE_ADDFB2, &f)) return 0;
    dfb_id = f.fb_id;
    struct drm_mode_map_dumb md = { .handle = cd.handle };
    if (ioctl(dfd, DRM_IOCTL_MODE_MAP_DUMB, &md)) return 0;
    dmem = mmap(0, cd.size, PROT_READ | PROT_WRITE, MAP_SHARED, dfd, md.offset);
    if (dmem == MAP_FAILED) return 0;
    memset(dmem, 0, cd.size);
    struct drm_mode_crtc sc = {0};
    sc.crtc_id = crtcs[0]; sc.fb_id = dfb_id; sc.set_connectors_ptr = (uintptr_t)&conns[0];
    sc.count_connectors = 1; sc.mode = modes[0]; sc.mode_valid = 1;
    if (ioctl(dfd, DRM_IOCTL_MODE_SETCRTC, &sc)) { perror("doomfb: setcrtc"); return 0; }
    fprintf(stderr, "doomfb: DRM mode (simpledrm dumb buffer + DIRTYFB)\n");
    return 1;
}

static void init(void)
{
    if (getenv("DOOMFB_VSYNC")) vsync = atoi(getenv("DOOMFB_VSYNC"));
    stats = getenv("DOOMFB_STATS") && atoi(getenv("DOOMFB_STATS"));
    if (getenv("DOOMFB_THREAD")) threaded = atoi(getenv("DOOMFB_THREAD"));
    letterbox = getenv("DOOMFB_ASPECT") && !strcmp(getenv("DOOMFB_ASPECT"), "letterbox");
    mode = init_fpga() ? 1 : init_drm() ? 2 : -1;
    set_affinity();
}

/* convert one source row (8-bit palettized or XRGB) to 640 XRGB pixels in rowbuf */
static inline void conv_row(const void *srow, int bpp, int sw)
{
    if (bpp == 8) {
        const uint8_t *s = srow;
        if (sw == OUT_W) {
            for (int x = 0; x < OUT_W; x += 4) {
                uint32_t q = *(const uint32_t *)(s + x);
                rowbuf[x] = lut[q & 255]; rowbuf[x + 1] = lut[(q >> 8) & 255];
                rowbuf[x + 2] = lut[(q >> 16) & 255]; rowbuf[x + 3] = lut[q >> 24];
            }
        } else if (2 * sw == OUT_W) {
            for (int x = 0; x < sw; x++) { uint32_t p = lut[s[x]]; rowbuf[2 * x] = p; rowbuf[2 * x + 1] = p; }
        } else {
            for (int x = 0; x < OUT_W; x++) rowbuf[x] = lut[s[(x * sw) / OUT_W]];
        }
    } else {
        const uint32_t *s = srow;
        if (sw == OUT_W) memcpy(rowbuf, s, OUT_W * 4);
        else if (2 * sw == OUT_W) for (int x = 0; x < sw; x++) { rowbuf[2 * x] = s[x]; rowbuf[2 * x + 1] = s[x]; }
        else for (int x = 0; x < OUT_W; x++) rowbuf[x] = s[(x * sw) / OUT_W];
    }
}

/* draw the frame into dst (pitch in pixels). Output rows are produced in cached rowbuf and
 * copied out with memcpy (bursts), because dst may be uncached /dev/mem memory. */
static void draw(uint32_t *dst, int dp, const void *src, int bpp, int sw, int sh, int spitch)
{
    int y0 = 0, oh = OUT_H;
    if (letterbox && sh <= OUT_H && sw == OUT_W) { oh = sh; y0 = (OUT_H - sh) / 2; }
    int prev = -1;
    for (int y = 0; y < oh; y++) {
        int sy = (y * sh) / oh;
        if (sy != prev) { conv_row((const uint8_t *)src + sy * spitch, bpp, sw); prev = sy; }
        memcpy(dst + (y0 + y) * dp, rowbuf, OUT_W * 4);
    }
}

static void present_now(const void *src, int bpp, int sw, int sh, int spitch);
/* threaded mode: the game thread only snapshots the 8-bit frame (cached memcpy, ~0.2 ms) and
 * hands it to a worker on the other core, which converts/scales into the FPGA buffer and flips. */
static pthread_mutex_t tm = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t tc = PTHREAD_COND_INITIALIZER;
static int t_busy, t_started; static pthread_t t_thr;
static uint8_t *snap; static size_t snap_sz; static uint32_t snap_lut[256];
static int s_bpp, s_w, s_h, s_pitch;
static void *worker(void *a)
{
    (void)a;
    cpu_set_t c; CPU_ZERO(&c); CPU_SET(0, &c); sched_setaffinity(0, sizeof c, &c);
    pthread_mutex_lock(&tm);
    for (;;) {
        while (!t_busy) pthread_cond_wait(&tc, &tm);
        pthread_mutex_unlock(&tm);
        memcpy(lut, snap_lut, sizeof lut);
        present_now(snap, s_bpp, s_w, s_h, s_pitch);
        pthread_mutex_lock(&tm);
        t_busy = 0; pthread_cond_broadcast(&tc);
    }
    return NULL;
}
static void present(const void *src, int bpp, int sw, int sh, int spitch)
{
    { /* DOOMFB_DUMP=N: write the Nth 8-bit frame (raw sw x sh) to /tmp/doomfb_dump.raw, for A/B checks */
      static long n, want = -2; if (want == -2) want = getenv("DOOMFB_DUMP") ? atol(getenv("DOOMFB_DUMP")) : -1;
      if (++n == want && bpp == 8) { FILE *f = fopen("/tmp/doomfb_dump.raw", "wb");
        if (f) { for (int y = 0; y < sh; y++) fwrite((const uint8_t *)src + (size_t)y * spitch, 1, sw, f); fclose(f); } } }
    if (!threaded || mode != 1 || bpp != 8) { memcpy(lut, glut, sizeof lut); present_now(src, bpp, sw, sh, spitch); return; }
    if (!t_started) { t_started = 1; pthread_create(&t_thr, NULL, worker, NULL); }
    double t0 = stats ? now() : 0;
    pthread_mutex_lock(&tm);
    while (t_busy) pthread_cond_wait(&tc, &tm);          /* previous frame still being drawn / waiting vsync */
    pthread_mutex_unlock(&tm);
    double t1 = stats ? now() : 0;
    size_t need = (size_t)sw * sh;
    if (need > snap_sz) { free(snap); snap = malloc(need); snap_sz = need; }
    for (int y = 0; y < sh; y++) memcpy(snap + (size_t)y * sw, (const uint8_t *)src + (size_t)y * spitch, sw);
    memcpy(snap_lut, glut, sizeof glut);
    s_bpp = bpp; s_w = sw; s_h = sh; s_pitch = sw;
    if (stats) { static double gw, gs, gt0; static int gn; double t2 = now(); if (!gn) gt0 = t0; gw += t1 - t0; gs += t2 - t1; gn++;
        if (t2 - gt0 > 5) { fprintf(stderr, "doomfb[game]: %.1f fps | blocked %.2f ms | snapshot %.2f ms\n", gn / (t2 - gt0), gw / gn * 1e3, gs / gn * 1e3); gn = 0; gw = gs = 0; } }
    pthread_mutex_lock(&tm);
    t_busy = 1; pthread_cond_signal(&tc);
    pthread_mutex_unlock(&tm);
}
static void present_now(const void *src, int bpp, int sw, int sh, int spitch)
{
    double t0 = stats ? now() : 0, t1, t2;
    if (mode == 1) {
        uint32_t f = regs[4];
        if (pend >= 0 && f != pend_frames) { disp = pend; pend = -1; st_shown++; }    /* pending flip latched */
        int b = 0; while (b == disp || b == pend) b++;
        draw(fbuf[b], OUT_W, src, bpp, sw, sh, spitch);
        t1 = stats ? now() : 0;
        __sync_synchronize();
        regs[2] = fb_phys[b];                                             /* latched at next vblank */
        pend = b; pend_frames = regs[4];
        if (vsync) {
            while (regs[4] == pend_frames) usleep(300);
            disp = pend; pend = -1; st_shown++;
        }
    } else {
        draw(dmem, dpitch / 4, src, bpp, sw, sh, spitch);
        t1 = stats ? now() : 0;
        struct drm_mode_fb_dirty_cmd dc = { .fb_id = dfb_id };
        ioctl(dfd, DRM_IOCTL_MODE_DIRTYFB, &dc);
    }
    if (stats) {
        t2 = now();
        if (!st_n) { st_t0 = t0; st_shown = 0; if (mode == 1) st_f0 = regs[4]; }
        st_conv += t1 - t0; st_wait += t2 - t1; st_n++;
        if (t2 - st_t0 > 5) {
            if (mode == 1) { uint32_t vb = regs[4] - st_f0; fprintf(stderr, "doomfb: shown %.1f fps on HDMI (%u new frames / %u vblanks, %u repeats)\n", st_shown / (t2 - st_t0), st_shown, vb, vb > (uint32_t)st_shown ? vb - st_shown : 0); }
            fprintf(stderr, "doomfb: %.1f fps | draw %.2f ms | %s %.2f ms | src %dx%d@%d\n", st_n / (t2 - st_t0),
                    st_conv / st_n * 1e3, mode == 1 ? (vsync ? "vsync-wait" : "flip") : "dirtyfb", st_wait / st_n * 1e3, sw, sh, bpp);
            st_n = 0; st_conv = st_wait = 0;
        }
        st_last = t2;
    }
}

int SDL_LowerBlit(SDL_Surface *src, SDL_Rect *sr, SDL_Surface *dst, SDL_Rect *dr)
{
    static int (*real)(SDL_Surface *, SDL_Rect *, SDL_Surface *, SDL_Rect *);
    if (!real) real = dlsym(RTLD_NEXT, "SDL_LowerBlit");
    if (!mode && src && dst && dst->format->BitsPerPixel == 32 && src->w >= 320) init();
    if (mode > 0 && src && dst && dst->format->BitsPerPixel == 32 &&
        (src->format->BitsPerPixel == 8 || src->format->BitsPerPixel == 32) &&
        src->w == dst->w && src->h == dst->h && src->w >= 320 && src->h >= 200) {
        pending_src = src;             /* convert later, in one pass, straight into the output */
        return 0;
    }
    return real(src, sr, dst, dr);
}

int SDL_UpdateTexture(SDL_Texture *t, const SDL_Rect *rect, const void *pixels, int p)
{
    static int (*real)(SDL_Texture *, const SDL_Rect *, const void *, int);
    static int (*query)(SDL_Texture *, uint32_t *, int *, int *, int *);
    static int logged;
    if (!real) { real = dlsym(RTLD_NEXT, "SDL_UpdateTexture"); query = dlsym(RTLD_NEXT, "SDL_QueryTexture"); }
    uint32_t fmt = 0; int acc, w = 0, h = 0;
    if (!rect && query && query(t, &fmt, &acc, &w, &h) == 0 &&
        (fmt == 0x16362004 || fmt == 0x16161804) && w >= 320 && h >= 200) {
        if (!mode) init();
        if (mode > 0) {
            if (!logged++) fprintf(stderr, "doomfb: hooked texture %dx%d, source %s\n", w, h, pending_src ? "8-bit screenbuffer" : "argb");
            SDL_Surface *s = pending_src; pending_src = NULL;
            if (s && s->w == w && s->h == h) {
                if (s->format->BitsPerPixel == 8) {
                    SDL_Palette *pal = s->format->palette;
                    if (pal != lut_pal || pal->version != lut_version) {
                        for (int i = 0; i < 256 && i < pal->ncolors; i++)
                            glut[i] = (pal->colors[i].r << 16) | (pal->colors[i].g << 8) | pal->colors[i].b;
                        lut_pal = pal; lut_version = pal->version;
                    }
                }
                present(s->pixels, s->format->BitsPerPixel, s->w, s->h, s->pitch);
            } else {
                present(pixels, 32, w, h, p);
            }
            return 0;
        }
    }
    return real(t, rect, pixels, p);
}

int SDL_RenderCopy(SDL_Renderer *r, SDL_Texture *t, const SDL_Rect *s, const SDL_Rect *d)
{
    static int (*real)(SDL_Renderer *, SDL_Texture *, const SDL_Rect *, const SDL_Rect *);
    if (mode > 0) return 0;
    if (!real) real = dlsym(RTLD_NEXT, "SDL_RenderCopy");
    return real(r, t, s, d);
}

int SDL_RenderClear(SDL_Renderer *r)
{
    static int (*real)(SDL_Renderer *);
    if (mode > 0) return 0;
    if (!real) real = dlsym(RTLD_NEXT, "SDL_RenderClear");
    return real(r);
}

void SDL_RenderPresent(SDL_Renderer *r)
{
    static void (*real)(SDL_Renderer *);
    if (mode > 0) return;
    if (!real) real = dlsym(RTLD_NEXT, "SDL_RenderPresent");
    real(r);
}
