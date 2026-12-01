/* Physical addresses for the DE10 FPGA video/audio window.
 * Prefer the device tree (compatible / reserved-memory); else the layout below. */
#ifndef DE10_H
#define DE10_H
#include <dirent.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#define DE10_LW_FALLBACK   0xFF200000u
#define DE10_FB_FALLBACK   0x3F000000u
#define DE10_RING_OFF      0x00200000u
#define DE10_DOOMFB0_OFF   0x00400000u
#define DE10_DOOMFB_STRIDE 0x00200000u

static inline uint32_t de10_be32(const unsigned char *p)
{
	return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | p[3];
}

static inline int de10_read(const char *path, unsigned char *b, size_t n)
{
	int fd = open(path, O_RDONLY);
	ssize_t r;

	if (fd < 0)
		return -1;
	r = read(fd, b, n);
	close(fd);
	return (int)r;
}

static inline uint32_t de10_reg_in_dir(const char *dir, uint32_t fallback)
{
	char path[296];
	unsigned char b[8];

	snprintf(path, sizeof path, "%s/reg", dir);
	if (de10_read(path, b, 8) < 4)
		return fallback;
	return de10_be32(b);
}

/* First child of parent whose name starts with prefix and, if compat != NULL,
 * whose compatible list contains that string. */
static inline uint32_t de10_scan(const char *parent, const char *prefix,
				 const char *compat, uint32_t fallback)
{
	DIR *d = opendir(parent);
	struct dirent *e;
	size_t plen = prefix ? strlen(prefix) : 0;

	if (!d)
		return fallback;
	while ((e = readdir(d))) {
		char dir[256], cpath[280];
		unsigned char c[128];
		int n, i, hit = 0;

		if (e->d_name[0] == '.')
			continue;
		if (prefix && strncmp(e->d_name, prefix, plen) != 0)
			continue;
		n = snprintf(dir, sizeof dir, "%s/%s", parent, e->d_name);
		if (n < 0 || n >= (int)sizeof dir)
			continue;
		if (compat) {
			snprintf(cpath, sizeof cpath, "%s/compatible", dir);
			n = de10_read(cpath, c, sizeof c - 1);
			if (n < 0)
				continue;
			c[n] = 0;
			for (i = 0; i < n; ) {
				if (strcmp((char *)c + i, compat) == 0) {
					hit = 1;
					break;
				}
				i += (int)strlen((char *)c + i) + 1;
			}
			if (!hit)
				continue;
		}
		closedir(d);
		return de10_reg_in_dir(dir, fallback);
	}
	closedir(d);
	return fallback;
}

static inline uint32_t de10_lw_base(void)
{
	return de10_scan("/proc/device-tree/soc", "fpga-video@",
			 "de10,fpga-video", DE10_LW_FALLBACK);
}

static inline uint32_t de10_fb_base(void)
{
	return de10_scan("/proc/device-tree/reserved-memory", "framebuffer@",
			 NULL, DE10_FB_FALLBACK);
}

#endif
