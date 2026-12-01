# Builds tb input: left = 1 kHz sine (phase-offset so no frame is all-zero),
# right = funkpack ogg if present, else 1.5 kHz sine.
import os, numpy as np, subprocess, sys
N = int(sys.argv[1]) if len(sys.argv) > 1 else 24000
k = np.arange(N)
left = np.round(12000*np.sin(2*np.pi*1000*k/48000 + 0.3)).astype("<i2")
assert np.all(left != 0)
ogg = "../funkpack/mandelao_map01.ogg"
if os.path.isfile(ogg):
    r = subprocess.run(["ffmpeg","-loglevel","error","-i",ogg,
                        "-ac","1","-ar","48000","-f","s16le","-"], capture_output=True, check=True).stdout
    right = np.frombuffer(r, dtype="<i2")[:N]
else:
    right = np.round(8000*np.sin(2*np.pi*1500*k/48000)).astype("<i2")
st = np.empty((N,2), dtype="<i2"); st[:,0]=left; st[:,1]=right
os.makedirs("out", exist_ok=True)
st.tofile("out/input.raw"); print("frames", N, "right rms", np.sqrt((right.astype(float)**2).mean()))
