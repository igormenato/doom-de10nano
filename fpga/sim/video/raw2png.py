import sys, struct, zlib
d=open(sys.argv[1],'rb').read(); n=len(d)//4; W=640; H=n//W
rows=b''
for y in range(H):
    row=bytearray([0])
    for x in range(W):
        v=struct.unpack_from('<I',d,(y*W+x)*4)[0]; row+=bytes([(v>>16)&255,(v>>8)&255,v&255])
    rows+=bytes(row)
def chunk(t,b): return struct.pack('>I',len(b))+t+b+struct.pack('>I',zlib.crc32(t+b))
open(sys.argv[2],'wb').write(b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',W,H,8,2,0,0,0))+chunk(b'IDAT',zlib.compress(rows))+chunk(b'IEND',b''))
print("wrote",sys.argv[2],W,H)
