// SPDX-License-Identifier: GPL-2.0
/*
 * snd-de10-hdmi: ALSA playback for the DE10-Nano fpga-video design.
 *
 * The PCM buffer *is* the FPGA audio ring: a slice of the reserved DDR region
 * (no-map, default 0x3F200000) mapped write-combined. ALSA copies the
 * application's S16_LE stereo 48 kHz frames straight into it; the driver
 * publishes the write offset to the FPGA (A_WPTR) and reports the FPGA fetch
 * offset (A_RPTR) as the hardware pointer. A 2 ms hrtimer drives
 * period-elapsed notifications (no FPGA IRQ needed).
 *
 * FPGA CSR (lightweight bridge 0xFF200000 + 0x100):
 *   00 CTRL [0] EN  04 BASE  08 SIZE  0C WPTR  10 RPTR  14 UNDERRUN  18 LEVEL  1C ID
 * The ring is empty when RPTR == WPTR, so we never publish a completely full
 * ring (hold back 2 frames until space opens up).
 */
#include <linux/module.h>
#include <linux/platform_device.h>
#include <linux/hrtimer.h>
#include <linux/io.h>
#include <linux/delay.h>
#include <linux/of.h>
#include <linux/of_address.h>
#include <linux/of_platform.h>
#include <sound/core.h>
#include <sound/pcm.h>
#include <sound/initval.h>

#define LW_BASE		0xff200000
#define A_OFF		0x100
#define A_CTRL		(A_OFF + 0x00)
#define A_BASE		(A_OFF + 0x04)
#define A_SIZE		(A_OFF + 0x08)
#define A_WPTR		(A_OFF + 0x0c)
#define A_RPTR		(A_OFF + 0x10)
#define A_UNDERRUN	(A_OFF + 0x14)
#define A_ID		(A_OFF + 0x1c)
#define A_PLAYED	0x30
#define A_ID_VAL	0xa0d10001

#define FPGAMGR_STAT	0xff706000
#define RSTMGR_BRGMODRST 0xffd0501c

static unsigned long ring_phys = 0x3f200000;
module_param(ring_phys, ulong, 0444);
MODULE_PARM_DESC(ring_phys, "physical address of the audio ring (inside reserved no-map DDR)");
static unsigned int ring_max = 128 * 1024;
module_param(ring_max, uint, 0444);
MODULE_PARM_DESC(ring_max, "max ring/buffer bytes");

struct de10 {
	struct snd_card *card;
	struct snd_pcm *pcm;
	void __iomem *regs;
	void __iomem *ring;
	struct snd_pcm_substream *ss;
	struct hrtimer timer;
	ktime_t tick;
	snd_pcm_uframes_t last_hw;	/* last RPTR in frames */
	snd_pcm_uframes_t acc;		/* frames since last period_elapsed */
	bool running;
};

static inline u32 rd(struct de10 *d, u32 off) { return readl(d->regs + off); }
static inline void wr(struct de10 *d, u32 off, u32 v) { writel(v, d->regs + off); }

static const struct snd_pcm_hardware de10_hw = {
	.info = SNDRV_PCM_INFO_INTERLEAVED | SNDRV_PCM_INFO_BLOCK_TRANSFER,
	.formats = SNDRV_PCM_FMTBIT_S16_LE,
	.rates = SNDRV_PCM_RATE_48000,
	.rate_min = 48000,
	.rate_max = 48000,
	.channels_min = 2,
	.channels_max = 2,
	.buffer_bytes_max = 128 * 1024,
	.period_bytes_min = 256,
	.period_bytes_max = 32 * 1024,
	.periods_min = 2,
	.periods_max = 128,
};

/* publish the write offset; caller holds the stream lock */
static void de10_update_wptr(struct de10 *d, struct snd_pcm_runtime *rt)
{
	snd_pcm_uframes_t buf = rt->buffer_size;
	snd_pcm_uframes_t appl = rt->control->appl_ptr % buf;
	snd_pcm_sframes_t queued = snd_pcm_playback_hw_avail(rt);
	u32 bytes;

	if (queued >= (snd_pcm_sframes_t)buf)	/* full: hold back 2 frames */
		appl = (appl + buf - 2) % buf;
	bytes = frames_to_bytes(rt, appl);
	if (rt->state == SNDRV_PCM_STATE_DRAINING)
		bytes = ALIGN(bytes, 8) % frames_to_bytes(rt, buf);
	else
		bytes &= ~7u;
	wmb();		/* ring data (WC mapping, PL310) reaches DDR before WPTR */
	wr(d, A_WPTR, bytes);
}

static enum hrtimer_restart de10_timer_fn(struct hrtimer *t)
{
	struct de10 *d = container_of(t, struct de10, timer);
	struct snd_pcm_substream *ss = d->ss;
	struct snd_pcm_runtime *rt;
	snd_pcm_uframes_t hw, delta;
	unsigned long flags;
	bool elapsed = false;

	if (!d->running || !ss)
		return HRTIMER_NORESTART;
	rt = ss->runtime;

	snd_pcm_stream_lock_irqsave(ss, flags);
	hw = bytes_to_frames(rt, rd(d, A_RPTR));
	delta = (hw + rt->buffer_size - d->last_hw) % rt->buffer_size;
	d->last_hw = hw;
	d->acc += delta;
	if (d->acc >= rt->period_size) {
		d->acc %= rt->period_size;
		elapsed = true;
	}
	de10_update_wptr(d, rt);
	snd_pcm_stream_unlock_irqrestore(ss, flags);

	if (elapsed)
		snd_pcm_period_elapsed(ss);
	hrtimer_forward_now(t, d->tick);
	return HRTIMER_RESTART;
}

static int de10_open(struct snd_pcm_substream *ss)
{
	struct de10 *d = snd_pcm_substream_chip(ss);
	struct snd_pcm_runtime *rt = ss->runtime;
	int err;

	rt->hw = de10_hw;
	rt->hw.buffer_bytes_max = ring_max;
	err = snd_pcm_hw_constraint_step(rt, 0, SNDRV_PCM_HW_PARAM_PERIOD_SIZE, 2);
	if (err < 0)
		return err;
	err = snd_pcm_hw_constraint_step(rt, 0, SNDRV_PCM_HW_PARAM_BUFFER_SIZE, 2);
	if (err < 0)
		return err;
	err = snd_pcm_hw_constraint_integer(rt, SNDRV_PCM_HW_PARAM_PERIODS);
	if (err < 0)
		return err;
	d->ss = ss;
	return 0;
}

static int de10_close(struct snd_pcm_substream *ss)
{
	struct de10 *d = snd_pcm_substream_chip(ss);

	wr(d, A_CTRL, 0);
	d->ss = NULL;
	return 0;
}

static int de10_hw_params(struct snd_pcm_substream *ss, struct snd_pcm_hw_params *p)
{
	struct de10 *d = snd_pcm_substream_chip(ss);
	struct snd_pcm_runtime *rt = ss->runtime;

	if (params_buffer_bytes(p) > ring_max)
		return -EINVAL;
	rt->dma_area = (unsigned char __force *)d->ring;
	rt->dma_addr = ring_phys;
	rt->dma_bytes = params_buffer_bytes(p);
	return 0;
}

static int de10_hw_free(struct snd_pcm_substream *ss)
{
	ss->runtime->dma_area = NULL;
	ss->runtime->dma_bytes = 0;
	return 0;
}

static int de10_prepare(struct snd_pcm_substream *ss)
{
	struct de10 *d = snd_pcm_substream_chip(ss);
	struct snd_pcm_runtime *rt = ss->runtime;
	int i;

	wr(d, A_CTRL, 0);
	for (i = 0; i < 100 && rd(d, A_RPTR) != 0; i++)
		udelay(10);	/* reader finishes its burst, then RPTR -> 0 */
	if (rd(d, A_RPTR) != 0)
		return -EIO;
	memset_io(d->ring, 0, rt->dma_bytes);
	wr(d, A_BASE, ring_phys);
	wr(d, A_SIZE, frames_to_bytes(rt, rt->buffer_size));
	wr(d, A_WPTR, 0);
	wr(d, A_UNDERRUN, 0);
	d->last_hw = 0;
	d->acc = 0;
	/* tick: 2 ms, or half a period if periods are shorter */
	d->tick = ns_to_ktime(min_t(u64, 2000000ULL,
			div_u64((u64)rt->period_size * 1000000000ULL, rt->rate) / 2));
	return 0;
}

static int de10_trigger(struct snd_pcm_substream *ss, int cmd)
{
	struct de10 *d = snd_pcm_substream_chip(ss);

	switch (cmd) {
	case SNDRV_PCM_TRIGGER_START:
		de10_update_wptr(d, ss->runtime);
		wr(d, A_CTRL, 1);
		d->running = true;
		hrtimer_start(&d->timer, d->tick, HRTIMER_MODE_REL_SOFT);
		return 0;
	case SNDRV_PCM_TRIGGER_STOP:
		wr(d, A_CTRL, 0);
		d->running = false;
		hrtimer_try_to_cancel(&d->timer);
		return 0;
	}
	return -EINVAL;
}

static int de10_sync_stop(struct snd_pcm_substream *ss)
{
	struct de10 *d = snd_pcm_substream_chip(ss);

	hrtimer_cancel(&d->timer);
	return 0;
}

static snd_pcm_uframes_t de10_pointer(struct snd_pcm_substream *ss)
{
	struct de10 *d = snd_pcm_substream_chip(ss);

	return bytes_to_frames(ss->runtime, rd(d, A_RPTR));
}

static int de10_ack(struct snd_pcm_substream *ss)
{
	struct de10 *d = snd_pcm_substream_chip(ss);

	if (d->running)
		de10_update_wptr(d, ss->runtime);
	return 0;
}

static const struct snd_pcm_ops de10_ops = {
	.open = de10_open,
	.close = de10_close,
	.hw_params = de10_hw_params,
	.hw_free = de10_hw_free,
	.prepare = de10_prepare,
	.trigger = de10_trigger,
	.sync_stop = de10_sync_stop,
	.pointer = de10_pointer,
	.ack = de10_ack,
};

static bool fpga_ready(void)
{
	void __iomem *mgr = ioremap(FPGAMGR_STAT, 4);
	void __iomem *rst = ioremap(RSTMGR_BRGMODRST, 4);
	bool ok = false;

	if (mgr && rst)
		ok = ((readl(mgr) & 7) == 4) && !(readl(rst) & 2);	/* user mode, lw bridge out of reset */
	if (mgr)
		iounmap(mgr);
	if (rst)
		iounmap(rst);
	return ok;
}

static int de10_probe(struct platform_device *pdev)
{
	struct snd_card *card;
	struct de10 *d;
	struct resource *res, rmem;
	struct device_node *mr;
	unsigned long lw_base;
	u32 id;
	int err;

	if (!fpga_ready()) {
		dev_err(&pdev->dev, "FPGA not configured / lw bridge in reset\n");
		return -ENODEV;
	}

	lw_base = LW_BASE;
	res = platform_get_resource(pdev, IORESOURCE_MEM, 0);
	if (res)
		lw_base = (unsigned long)res->start;
	if (pdev->dev.of_node) {
		mr = of_parse_phandle(pdev->dev.of_node, "memory-region", 0);
		if (mr) {
			if (!of_address_to_resource(mr, 0, &rmem) && ring_phys == 0x3f200000)
				ring_phys = (unsigned long)rmem.start + 0x200000;
			of_node_put(mr);
		}
	}

	err = snd_devm_card_new(&pdev->dev, SNDRV_DEFAULT_IDX1, "DE10HDMI", THIS_MODULE,
				sizeof(*d), &card);
	if (err < 0)
		return err;
	d = card->private_data;
	d->card = card;
	d->regs = devm_ioremap(&pdev->dev, lw_base, 0x1000);
	d->ring = devm_ioremap_wc(&pdev->dev, ring_phys, ring_max);
	if (!d->regs || !d->ring)
		return -ENOMEM;
	id = rd(d, A_ID);
	if (id != A_ID_VAL) {
		dev_err(&pdev->dev, "audio ID 0x%08x != 0x%08x (wrong bitstream?)\n", id, A_ID_VAL);
		return -ENODEV;
	}
	wr(d, A_CTRL, 0);
	hrtimer_init(&d->timer, CLOCK_MONOTONIC, HRTIMER_MODE_REL_SOFT);
	d->timer.function = de10_timer_fn;

	err = snd_pcm_new(card, "DE10 HDMI", 0, 1, 0, &d->pcm);
	if (err < 0)
		return err;
	d->pcm->private_data = d;
	strscpy(d->pcm->name, "DE10-Nano HDMI (ADV7513 I2S)", sizeof(d->pcm->name));
	snd_pcm_set_ops(d->pcm, SNDRV_PCM_STREAM_PLAYBACK, &de10_ops);

	strscpy(card->driver, "de10hdmi", sizeof(card->driver));
	strscpy(card->shortname, "DE10 HDMI", sizeof(card->shortname));
	snprintf(card->longname, sizeof(card->longname),
		 "DE10-Nano HDMI audio, ring @0x%lx (%u KiB)", ring_phys, ring_max / 1024);
	err = snd_card_register(card);
	if (err < 0)
		return err;
	platform_set_drvdata(pdev, d);
	dev_info(&pdev->dev, "ALSA card registered, ring 0x%lx/%u, played=%u\n",
		 ring_phys, ring_max, rd(d, A_PLAYED));
	return 0;
}

static void de10_remove(struct platform_device *pdev)
{
	struct de10 *d = platform_get_drvdata(pdev);

	if (d) {
		wr(d, A_CTRL, 0);
		hrtimer_cancel(&d->timer);
	}
}

static const struct of_device_id de10_of_match[] = {
	{ .compatible = "de10,fpga-video" },
	{ }
};
MODULE_DEVICE_TABLE(of, de10_of_match);

static struct platform_driver de10_driver = {
	.probe = de10_probe,
	.remove_new = de10_remove,
	.driver = {
		.name = "snd-de10-hdmi",
		.of_match_table = de10_of_match,
	},
};

static struct platform_device *de10_pdev;

static int __init de10_init(void)
{
	struct device_node *np;
	struct platform_device *pdev;
	int err = platform_driver_register(&de10_driver);

	if (err)
		return err;
	np = of_find_compatible_node(NULL, NULL, "de10,fpga-video");
	if (np) {
		int avail = of_device_is_available(np);

		pdev = of_find_device_by_node(np);
		of_node_put(np);
		if (avail) {
			int ok = pdev && platform_get_drvdata(pdev);

			if (pdev)
				put_device(&pdev->dev);
			if (!ok) {
				platform_driver_unregister(&de10_driver);
				return -ENODEV;
			}
			return 0;
		}
		if (pdev)
			put_device(&pdev->dev);
	}
	de10_pdev = platform_device_register_simple("snd-de10-hdmi", -1, NULL, 0);
	if (IS_ERR(de10_pdev)) {
		platform_driver_unregister(&de10_driver);
		return PTR_ERR(de10_pdev);
	}
	if (!platform_get_drvdata(de10_pdev)) {	/* probe failed */
		platform_device_unregister(de10_pdev);
		platform_driver_unregister(&de10_driver);
		return -ENODEV;
	}
	return 0;
}

static void __exit de10_exit(void)
{
	if (de10_pdev)
		platform_device_unregister(de10_pdev);
	platform_driver_unregister(&de10_driver);
}

module_init(de10_init);
module_exit(de10_exit);
MODULE_DESCRIPTION("DE10-Nano fpga-video HDMI audio (ALSA playback)");
MODULE_LICENSE("GPL");
