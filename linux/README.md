# Linux no HPS

Driver ALSA, ferramentas de diagnóstico e scripts de sistema para a placa. A
imagem SD já traz tudo isso, e o doom entra quando existe `artifacts/doomfb-fpga.so`
([sdimage/README.md](../sdimage/README.md)).

O `/dev/fb0` é o console simpledrm. Para salvar o quadro que a FPGA varre, rode
`fpgagrab out.ppm`. Os endereços de memória e os registradores estão em
[docs/fpga-video.md](../docs/fpga-video.md).

## Driver `snd-de10-hdmi`

O driver cria a placa de som `DE10HDMI`, com playback estéreo de 48 kHz em
S16_LE. O PCM é um ring na DDR, mapeado com `ioremap_wc`. O driver não tem mmap.
O `/etc/asound.conf` define `default` como `plug:hw:DE10HDMI,0`. Um `aplay` de
44,1 kHz direto no `hw` falha, e pelo `default` funciona.

O probe devolve `-ENODEV` quando a FPGA não está em user mode ou quando o ID de
áudio não confere. O módulo carrega no boot por `conf/modules-load.d/de10-hdmi.conf`.

Para compilar fora do build da imagem, use a árvore do kernel 6.12.120 já
configurada com `sdimage/kernel/kernel.config`:

```
make -C linux/snd-de10-hdmi KDIR=/caminho/linux-6.12.120 CROSS_COMPILE=arm-linux-gnueabihf-
```

Instale o `.ko` em `/lib/modules/$(uname -r)/updates/` e rode `depmod`.

## Ferramentas

O `make -C linux/tools` compila para o computador onde você roda. Para a placa,
use o compilador cruzado:

```
make -C linux/tools CC=arm-linux-gnueabihf-gcc
```

| Comando | Uso |
|---|---|
| `vidregs` | Despeja os registradores da ponte LW. `vidregs i2c 42` lê um registrador do ADV7513. |
| `fbtest` | Desenha um padrão no console: `fbtest`, `fbtest anim 10` ou `fbtest fill ff0000`. |
| `fpgagrab out.ppm` | Salva o quadro que a FPGA está varrendo. |
| `drmgrab out.ppm` | Salva o quadro do CRTC simpledrm, usado pelo shim v1. |
| `audiotool` | Gera WAVs de teste (`mkwav`, `mksine`) e confere o ring (`check`). Precisa de `-lm`. |

## Scripts do sistema

| Script | Função |
|---|---|
| `verify-board.sh` | Testa o vídeo (60 fps), o I2C do ADV7513 e o áudio ALSA. Rode como root. |
| `fpga-quiesce` | Roda no shutdown: desliga o DMA, o áudio e a FPGA, para o reboot a quente funcionar. |
| `de10-usb-mode` | `status` lista os dispositivos USB e os controles. `host` carrega `hid-sony` e `joydev`. O pino ID do adaptador OTG decide o modo da porta. |
| `devmem2` | Atalho para `busybox devmem`. |

Na imagem, o módulo fica em `updates/`, o `asound.conf` em `/etc`, as ferramentas
em `/usr/local/bin` e o `fpga-quiesce` em `/usr/lib/systemd/system-shutdown/`.

O reboot a quente (`reboot`) pode travar no U-Boot. Se isso acontecer, corte a
energia e ligue de novo.

## Atualizar uma placa na rede

O `provision-board.sh` copia o driver, as ferramentas e o doom para uma placa
que já está rodando, sem regravar o cartão. A placa precisa estar na rede
(RJ45). Rode no computador:

```
BOARD=root@<ip> ./provision-board.sh
```

| Variável | Efeito |
|---|---|
| `BOARD` | Obrigatória. Destino do SSH, por exemplo `root@192.168.0.50`. |
| `DOOM_PASS` | Senha do SSH. O padrão é `doom`. |
| `UPDATE_RBF=1` | Troca `/boot/soc_system.rbf` pelo `artifacts/soc_system.rbf`. O script mostra o hash dos dois e guarda a cópia antiga em `/boot/soc_system.rbf.bak`. Vale no próximo reboot. |
| `DROP_GADGET=1` | Remove o `g_ether` e o `usb0` de uma imagem antiga. Se o SSH passa pelo `usb0`, a conexão cai. |
| `MUSIC_TRACK` | Caminho de uma faixa de música. Veja [doom/music/README.md](../doom/music/README.md). |

Sem `UPDATE_RBF=1`, o script só avisa quando o bitstream do repositório é
diferente do da placa.

Para copiar os binários da placa de volta para `artifacts/`, rode
`BOARD=root@<ip> ./fetch-artifacts.sh`.

## DualShock 3

O fragmento do kernel liga `HID_SONY`, `SONY_FF`, `INPUT_JOYDEV` e
`INPUT_UINPUT`. O `install-doom-funk.sh` grava o mapeamento de botões. Os
detalhes estão em [docs/controle-ps3.md](../docs/controle-ps3.md).
