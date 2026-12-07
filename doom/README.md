# Doom

O jogo é o crispy-doom 7.0 com os dados do Freedoom2. Um shim de vídeo
(`doomfb`) leva o quadro direto para a FPGA, e o launcher `doom-funk` junta as
peças. Uma trilha funk substitui a música original.

## Rodar o jogo

O serviço `doom-funk` abre o jogo no HDMI a cada boot e o reabre 3 segundos
depois de você sair pelo menu. Para rodar o jogo à mão, pare o serviço primeiro,
porque o jogo usa o HDMI e a placa de som sozinho. Na placa, como root:

```
systemctl stop doom-funk
doom-funk -warp 1
doom-funk -timedemo demo1
systemctl start doom-funk
```

O launcher repassa os argumentos extras ao crispy-doom. O `-warp 1` pula direto
para a fase 1. O `-timedemo demo1` roda a demo gravada e imprime os fps no fim.

Para desligar o autostart e voltar o login no HDMI, rode `systemctl disable --now doom-funk`
e depois `systemctl start getty@tty1`.

## Instalar na placa

A imagem SD já inclui o jogo. O `install-doom-funk.sh` instala (ou atualiza) o
jogo em uma placa que já está rodando. Ele é idempotente e roda na placa, como
root. O `provision-board.sh` copia os arquivos e roda o script
([linux/README.md](../linux/README.md#atualizar-uma-placa-na-rede)).

O script espera estes arquivos na mesma pasta:

| Arquivo | Origem | Obrigatório |
|---|---|---|
| `doom-funk`, `doom-funk-track`, `doom-funk.service` | `launcher/` | Sim |
| `doomfb-fpga.so` | `shim/build.sh` | Sim |
| `doomfb.so` | `shim/build.sh` | Não. É o shim antigo, usado em `DOOMFB_LEGACY`. |
| `crispy-doom-opt` | [crispy/README.md](crispy/README.md) | Não. Sem ele, o launcher usa o crispy do Debian. |
| `mandelao.ogg` ou `funk_xhakinha.ogg` | [music/README.md](music/README.md) | Não, mas sem a faixa o jogo fica mudo. |
| `pick-track.sh` | `music/` | Não. Sem ele, só vale um `mandelao.*` na pasta. |
| `drmgrab`, `fpgagrab` | `linux/tools/` | Não. Ferramentas de captura de tela. |

O script instala o `crispy-doom` e o `freedoom` do Debian, cria a configuração em
`/var/lib/doom-funk/` (sem sobrescrever uma que já exista), reaplica o mapeamento
do DualShock 3 e a escolha de música, habilita o serviço e o reinicia no fim.
Para trocar a trilha depois, use `doom-funk-track arquivo.ogg`.

## Variáveis do launcher

Defina a variável antes do comando, por exemplo `DOOMFB_STATS=1 doom-funk`.

| Variável | Efeito |
|---|---|
| `DOOM_BIN` | Troca o binário do jogo. Exemplo: `/usr/games/crispy-doom`. |
| `DOOM_IWAD` | Troca o arquivo de dados. O padrão é `/usr/share/games/doom/freedoom2.wad`. |
| `DOOMFB_LEGACY=1` | Usa o shim antigo (dumb buffer do simpledrm) e o crispy do Debian. |
| `DOOMFB_MODE=drm` | Usa o shim novo sem escrever na FPGA, só pelo simpledrm. Não precisa de `/dev/mem`. |
| `DOOMFB=0` | Não usa shim. O SDL usa kmsdrm com GLES, que é lento. |
| `DOOMFB_VSYNC=0` | Não espera o vblank (modo mailbox). O jogo deixa de ficar preso aos 60 fps. |
| `DOOMFB_STATS=1` | Imprime os fps a cada 5 segundos no stderr. No serviço, veja com `journalctl -u doom-funk`. |

O shim tem outras variáveis, descritas em [shim/NOTES.md](shim/NOTES.md).

## Conteúdo da pasta

| Pasta | Conteúdo |
|---|---|
| [`shim/`](shim/NOTES.md) | O shim de vídeo `doomfb`, carregado com `LD_PRELOAD`. |
| [`crispy/`](crispy/README.md) | Build otimizado do crispy-doom e os resultados de desempenho. |
| [`music/`](music/README.md) | A trilha e o mapeamento do music pack. |
| `launcher/` | `doom-funk`, `doom-funk-track` e a unit `doom-funk.service`. |
| `config/` | `crispy-doom.cfg` e `default.cfg`, copiados para a placa na primeira instalação. |
| `tests/` | `bench.sh` roda timedemos com combinações de vídeo. `fft2.py` acha a frequência de pico de um áudio capturado. `topng.py` converte um quadro capturado em PNG. |

Para compilar o shim, rode `doom/shim/build.sh`. Ele precisa de
`arm-linux-gnueabihf-gcc` (o container do `./build.sh` tem) e grava
`artifacts/doomfb-fpga.so` e `artifacts/doomfb.so`.
