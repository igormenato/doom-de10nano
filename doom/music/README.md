# trilha (fora do git, direitos autorais)

A trilha é "mega funk xhakinha pagando de máquina" (mc luana sp, mc mn, mc j9, xhakinha; dj mattos sc, petroski), com 2:40.
```
yt-dlp -x --audio-format vorbis -o 'funk.%(ext)s' 'https://www.youtube.com/watch?v=HTZoERS0cqE'
ffmpeg -i funk.ogg -ar 48000 -ac 2 -c:a libvorbis -q:a 5 mandelao.ogg
scp mandelao.ogg root@10.42.0.77:/tmp/ && ssh root@10.42.0.77 doom-funk-track /tmp/mandelao.ogg
```
`mandelao.cfg` mapeia os 35 hashes SHA1 das músicas do freedoom2 para `mandelao.{ext}`. Fica em `/usr/local/share/doom-funk/pack/`.
