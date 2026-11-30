import numpy as np,sys
rate=int(sys.argv[2]) if len(sys.argv)>2 else 48000
a=np.fromfile(sys.argv[1],dtype='<i2').reshape(-1,2)[:,0].astype(float)
a=a[len(a)//4:]
print("samples",len(a),"(%.1fs @%d)"%(len(a)/rate,rate),"rms",round(np.sqrt((a**2).mean()),1))
f=np.abs(np.fft.rfft(a*np.hanning(len(a))));fr=np.fft.rfftfreq(len(a),1/rate)
print("peak Hz",round(fr[f.argmax()],1))
