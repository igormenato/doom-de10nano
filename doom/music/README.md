# Trilha (fora do git, direitos autorais)

"mega funk xhakinha pagando de máquina" (mc luana sp, mc mn, mc j9, xhakinha; dj mattos sc, petroski), 2:40.

```
yt-dlp -x --audio-format vorbis -o 'funk.%(ext)s' 'https://www.youtube.com/watch?v=HTZoERS0cqE'
ffmpeg -i funk.ogg -ar 48000 -ac 2 -c:a libvorbis -q:a 5 mandelao.ogg
# na placa (serial ou ssh pela RJ45):
doom-funk-track /caminho/mandelao.ogg
# na hora de montar a imagem, deixe a faixa em artifacts/:
cp mandelao.ogg artifacts/          # nome canônico
# também vale artifacts/funk_xhakinha.ogg, um único *.ogg, ou MUSIC_TRACK=arquivo.ogg
```

Na imagem e na placa a faixa vira `/usr/local/share/doom-funk/pack/mandelao.{ext}`.
`doom/music/pick-track.sh` escolhe, nesta ordem: `$MUSIC_TRACK`, `mandelao.*`,
`funk_xhakinha.*`, ou um único `*.{ogg,mp3,flac}`. Sem faixa, o script avisa
alto e o jogo sobe mudo. `BOARD=root@<ip> ./fetch-artifacts.sh` copia a faixa
da placa como `artifacts/mandelao.{ext}`.

`mandelao.cfg` mapeia os 35 hashes SHA1 das músicas do freedoom2 para `mandelao.{ext}`.
