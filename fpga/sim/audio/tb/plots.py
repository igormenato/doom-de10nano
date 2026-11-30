# Renders: waveform PNG from the VCD, recovered-vs-input plots, recovered .wav
import numpy as np, wave, matplotlib
matplotlib.use("Agg"); import matplotlib.pyplot as plt

def read_vcd(path, want, t_max_ps):
    ids, data, t = {}, {}, 0
    with open(path) as f:
        for line in f:
            if line.lstrip().startswith("$var"):
                p = line.split(); name = p[4]
                if name in want and p[3] not in ids: ids[p[3]] = name; data[name] = [(0, 0)]
            elif line.startswith("#"):
                t = int(line[1:]);
                if t > t_max_ps: break
            elif ids and line[0] in "01" and line[1:].strip() in ids:
                data[ids[line[1:].strip()]].append((t, int(line[0])))
            elif ids and line[0] == "b":
                v, i = line[1:].split()
                if i in ids: data[ids[i]].append((t, int(v, 2)))
    return data

sigs = ["hdmi_sclk", "hdmi_lrclk", "hdmi_i2s", "avm_read", "avm_readdatavalid", "fifo_level"]
d = read_vcd("out/wave.vcd", sigs, 2_000_000_000)
# start the window on an LRCLK falling edge ~2 frames before a DDR burst
rd = [t for t, v in d["avm_read"] if v == 1 and t > 1_300_000_000][0]
t0 = max(t for t, v in d["hdmi_lrclk"] if v == 0 and t < rd - 2 * 20_833_333)
t1 = t0 + 3 * 20_833_333   # 3 LRCLK frames, ps
fig, ax = plt.subplots(len(sigs), 1, figsize=(16, 9), sharex=True)
for a, s in zip(ax, sigs):
    ev = d[s]; ts = np.array([e[0] for e in ev]); vs = np.array([e[1] for e in ev])
    m = (ts >= t0) & (ts <= t1); idx = np.where(m)[0]
    i0 = max(idx[0] - 1, 0) if len(idx) else np.searchsorted(ts, t0) - 1
    tt = np.concatenate([[t0], ts[idx], [t1]]); vv = np.concatenate([[vs[i0]], vs[idx], [vs[idx[-1]] if len(idx) else vs[i0]]])
    a.step((tt - t0) / 1e6, vv, where="post", lw=0.8); a.set_ylabel(s, rotation=0, ha="right", fontsize=9)
    a.set_yticks([0, 1] if s != "fifo_level" else [0, 16, 32])
ax[-1].set_xlabel(f"time from {t0/1e9:.4f} ms (us)")
fig.suptitle("hdmi_audio_top: 3 LRCLK frames (I2S at 48 kHz, SCLK 64fs) + bus-side DDR bursts into the async FIFO")
fig.tight_layout(); fig.savefig("out/waveform_3frames.png", dpi=110)

# zoom: one frame with bit annotations
t1z = t0 + 20_833_333
fig, ax = plt.subplots(3, 1, figsize=(16, 5), sharex=True)
for a, s in zip(ax, sigs[:3]):
    ev = d[s]; ts = np.array([e[0] for e in ev]); vs = np.array([e[1] for e in ev])
    i0 = np.searchsorted(ts, t0) - 1; idx = np.where((ts >= t0) & (ts <= t1z))[0]
    tt = np.concatenate([[t0], ts[idx], [t1z]]); vv = np.concatenate([[vs[i0]], vs[idx], [vs[idx[-1]]]])
    a.step((tt - t0) / 1e6, vv, where="post", lw=1); a.set_ylabel(s, rotation=0, ha="right")
ax[-1].set_xlabel("us (one 48 kHz frame: left slot = LRCLK low, MSB one SCLK after the LRCLK edge)")
fig.tight_layout(); fig.savefig("out/waveform_1frame_zoom.png", dpi=110)

# recovered vs input
inp = np.fromfile("out/input.raw", dtype="<i2").reshape(-1, 2)
rec = np.fromfile("out/recovered.raw", dtype="<i2").reshape(-1, 2)
s0 = np.argmax(np.any(rec != 0, axis=1))
with wave.open("out/recovered.wav", "wb") as w:
    w.setnchannels(2); w.setsampwidth(2); w.setframerate(48000); w.writeframes(rec.tobytes())
sil = np.all(rec == 0, axis=1)
fig, ax = plt.subplots(3, 1, figsize=(14, 9))
n = 240
for c, name in ((0, "left (1 kHz sine)"), (1, "right (funkpack ogg, 440 Hz)")):
    ax[c].plot(np.arange(n), inp[:n, c], "o", ms=5, mfc="none", label="input (written to DDR ring)")
    ax[c].plot(np.arange(n), rec[s0:s0 + n, c], ".", ms=3, color="r", label="recovered from I2S")
    ax[c].set_title(f"{name}: first {n} frames, aligned (latency removed)"); ax[c].legend(loc="upper right")
# underrun region
u = np.where(sil[s0:])[0] + s0; u0 = u[0]
win = slice(u0 - 300, u0 + 1300)
tms = np.arange(len(rec))[win] / 48.0
ax[2].plot(tms, rec[win, 0], lw=0.6, label="left"); ax[2].plot(tms, rec[win, 1], lw=0.6, label="right")
ax[2].set_title("recovered around the 40 ms writer stall: ring drains, silence (underrun), clean resume")
ax[2].set_xlabel("ms since start of recording"); ax[2].legend(loc="upper right")
fig.tight_layout(); fig.savefig("out/recovered_vs_input.png", dpi=110)
print("lead silence", s0, "first underrun frame", u0, "wav frames", len(rec))
