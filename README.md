# doom-de10nano

Crispy Doom com Freedoom2 e uma trilha funk no Terasic DE10-Nano. O Cortex-A9
do Cyclone V SoC roda o jogo. A FPGA gera o vídeo HDMI (640×480 a 60 Hz) e o
áudio I2S de 48 kHz. O sistema é um Debian 13 com kernel 6.12.

![MAP01 em hires, 60 fps, capturado do framebuffer da FPGA](docs/img/doom_hdmi_hires60_map01.png)

Em jogo, o HDMI fica em 60 fps com a imagem em 640×400. O timedemo `demo1`
roda a 92,5 fps.

## O que você precisa

Hardware:

- DE10-Nano e cartão microSD de 8 GB ou mais.
- Monitor com entrada HDMI.
- Cabo mini-USB para o console serial (UART, 115200 8N1).
- Opcional: cabo de rede RJ45 para SSH.
- Opcional: adaptador OTG micro-USB e um DualShock 3 ou 4 ([como ligar](docs/controle-ps3.md)).

No computador:

- Podman ou Docker, com cerca de 10 GB livres. O container roda com `--privileged`
  porque o build monta um chroot ARM com `qemu-user`. No Docker, use root ou
  um usuário do grupo `docker`.
- `yt-dlp` e `ffmpeg`, só para baixar a trilha.
- `xz` e `sudo`, para gravar o cartão.

O bitstream da FPGA (`artifacts/soc_system.rbf`) já vem no repositório. Você só
precisa do Quartus se mudar o RTL ([fpga/README.md](fpga/README.md)).

## 1. Clone o repositório e baixe a trilha

A trilha não fica no git por causa dos direitos autorais. Sem ela, o jogo sobe
sem música. Faça este passo antes do build, porque a imagem leva a faixa dentro.

```
git clone https://github.com/igormenato/doom-de10nano.git
cd doom-de10nano
yt-dlp -x --audio-format vorbis -o 'funk.%(ext)s' 'https://www.youtube.com/watch?v=HTZoERS0cqE'
ffmpeg -i funk.ogg -ar 48000 -ac 2 -c:a libvorbis -q:a 5 artifacts/mandelao.ogg
rm funk.ogg
```

Para usar outra faixa, veja [doom/music/README.md](doom/music/README.md).

## 2. Gere a imagem SD

```
./build.sh
```

A primeira execução leva de 20 a 40 minutos. O resultado é
`artifacts/de10-nano-trixie.img.xz`. O que o script faz e como ajustá-lo está em
[sdimage/README.md](sdimage/README.md).

## 3. Grave o cartão

Descubra qual é o dispositivo do cartão. Se você escolher o disco errado, o
`dd` apaga os dados dele.

```
lsblk
xzcat artifacts/de10-nano-trixie.img.xz | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress
```

Troque `/dev/sdX` pelo dispositivo do cartão inteiro, sem número de partição.
Desmonte as partições antes de gravar.

## 4. Primeiro boot

1. Coloque o cartão, ligue o HDMI e o cabo mini-USB do console, e ligue a energia (5 V).
2. Espere cerca de 40 segundos. O doom abre sozinho no HDMI e toca a trilha.
3. Para entrar no sistema, abra o console serial, por exemplo
   `picocom -b 115200 /dev/ttyUSB0`. Se o cabo de rede estiver ligado, veja o IP
   no roteador e use `ssh root@<ip>`. A interface de rede se chama `end0`.

Usuários e senhas de fábrica: `root` e `igor`, ambos com a senha `doom`. O
usuário `igor` tem `sudo`.

> **Troque as senhas no primeiro acesso.** Rode `passwd` e `passwd igor`. O
> SSH aceita login de root por senha. Para impedir, rode como root:
>
> ```
> sed -i 's/^PermitRootLogin yes/PermitRootLogin no/' /etc/ssh/sshd_config.d/10-de10.conf
> systemctl reload ssh
> ```

Para voltar o login no HDMI em vez do jogo, rode como root:

```
systemctl disable --now doom-funk
systemctl start getty@tty1
```

Para jogar com o teclado ou com o DualShock 3, use o micro-USB OTG. O mapeamento
de botões está em [docs/controle-ps3.md](docs/controle-ps3.md).

Para desligar, rode `poweroff` e espere a placa parar antes de tirar a energia.

## Documentação

| Assunto | Onde |
|---|---|
| Escopo do projeto | [docs/escopo.md](docs/escopo.md) |
| Registradores e mapa de memória da FPGA | [docs/fpga-video.md](docs/fpga-video.md) |
| RTL, Quartus e simulação | [fpga/README.md](fpga/README.md) |
| Driver ALSA, ferramentas e atualização de uma placa | [linux/README.md](linux/README.md) |
| Imagem SD: U-Boot, kernel e rootfs | [sdimage/README.md](sdimage/README.md) |
| Jogo, shim de vídeo e launcher | [doom/README.md](doom/README.md) |
| Trilha | [doom/music/README.md](doom/music/README.md) |
| DualShock 3 ou 4 | [docs/controle-ps3.md](docs/controle-ps3.md) |
| Binários locais | [artifacts/README.md](artifacts/README.md) |

## Como funciona

```
 HPS (Linux, Cortex-A9 x2)                         FPGA
 ┌─────────────────────────────────────┐           ┌──────────────────────────────┐
 │ crispy-doom (CPU1)                  │    DDR    │ scanout 640×480@60           │──► HDMI
 │   shim: paleta + escala (CPU0)      │ ────────► │ troca de buffer no vblank    │
 │ ALSA → snd-de10-hdmi                │           │ ring → I2S 48 kHz            │──► áudio
 │ simpledrm (console em /dev/fb0)     │  ponte LW │ init do ADV7513              │
 └─────────────────────────────────────┘ ────────► └──────────────────────────────┘
```

O Linux escreve os quadros e o áudio PCM na DDR. A FPGA lê esses dados pela
porta f2sdram e entrega ao conversor HDMI ADV7513.

## Licença

GPL-3.0-or-later. As exceções estão em [LICENSE](LICENSE).
