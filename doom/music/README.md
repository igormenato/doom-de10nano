# Trilha

A trilha não fica no git por causa dos direitos autorais. O jogo usa uma faixa
só, "mega funk xhakinha pagando de máquina" (mc luana sp, mc mn, mc j9, xhakinha,
dj mattos sc, petroski), de 2 min 40 s, no lugar de todas as músicas do Freedoom2.
Sem faixa, o jogo sobe mudo.

## Preparar a faixa

O passo a passo para o build da imagem está em [README.md](../../README.md#1-clone-o-repositório-e-baixe-a-trilha).
A conversão usa `yt-dlp` e `ffmpeg` no computador.

O formato pode ser `ogg`, `mp3` ou `flac`. Na imagem e na placa, a faixa vira
`/usr/local/share/doom-funk/pack/mandelao.{ext}`.

## Como o `pick-track.sh` escolhe a faixa

O script procura nesta ordem:

1. O arquivo apontado por `$MUSIC_TRACK`.
2. `mandelao.ogg`, `mandelao.mp3` ou `mandelao.flac`.
3. `funk_xhakinha.ogg`, `funk_xhakinha.mp3` ou `funk_xhakinha.flac`.
4. Um único arquivo `*.ogg`, `*.mp3` ou `*.flac`.

Se achar mais de um candidato, ou nenhum, o script avisa e o jogo sobe mudo.

O `./build.sh` procura a faixa em `artifacts/`. Ele não repassa `MUSIC_TRACK` ao
container, então use um dos nomes acima. A variável vale para o
`provision-board.sh`, que roda o `pick-track.sh` no computador e copia a faixa
escolhida para a placa:

```
MUSIC_TRACK=/caminho/minha_faixa.mp3 BOARD=<ip> ./provision-board.sh
```

## Trocar a faixa na placa

Na placa, como root:

```
doom-funk-track /caminho/mandelao.ogg
```

O comando aceita `ogg`, `mp3` e `flac`, e vale para todas as fases na próxima vez
que o jogo abrir. Para copiar a faixa de uma placa para o computador, use
`BOARD=<ip> ./fetch-artifacts.sh`, que grava `artifacts/mandelao.{ext}`.

## O arquivo `mandelao.cfg`

O `mandelao.cfg` mapeia os 35 hashes SHA1 das músicas do Freedoom2 para
`mandelao.{ext}`. O `install-doom-funk.sh` gera uma cópia com a extensão certa em
`/usr/local/share/doom-funk/pack/`. Para usar outra faixa numa fase, troque o nome
do arquivo na linha dela nessa cópia.
