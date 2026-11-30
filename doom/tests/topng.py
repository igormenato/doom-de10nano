import sys,numpy as np
from PIL import Image
# usage: topng.py in.ppm|in_fb0.raw out.png   (fb0 raw = 640x480 XRGB8888 LE)
src,dst=sys.argv[1:3]
if src.endswith('.ppm'): Image.open(src).save(dst)
else:
    a=np.fromfile(src,dtype=np.uint8)[:640*480*4].reshape(480,640,4)
    Image.fromarray(a[:,:,[2,1,0]]).save(dst)
