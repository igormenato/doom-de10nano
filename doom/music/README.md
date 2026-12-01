# trilha (fora do git, direitos autorais)

"mega funk xhakinha pagando de máquina" (mc luana sp, mc mn, mc j9, xhakinha; dj mattos sc, petroski), 2:40.

```
yt-dlp -x --audio-format vorbis -o 'funk.%(ext)s' 'https://www.youtube.com/watch?v=HTZoERS0cqE'
ffmpeg -i funk.ogg -ar 48000 -ac 2 -c:a libvorbis -q:a 5 mandelao.ogg
# na placa (serial ou ssh pela RJ45):
doom-funk-track /caminho/mandelao.ogg
# ou deixe mandelao.ogg em artifacts/ na hora de montar a imagem
```

`mandelao.cfg` mapeia os 35 hashes SHA1 das músicas do freedoom2 para `mandelao.{ext}`. Instala em `/usr/local/share/doom-funk/pack/`.
