# doom-de10nano

Crispy Doom + Freedoom2 no Terasic DE10-Nano. O Cortex-A9 do Cyclone V SoC
roda o jogo; a FPGA gera HDMI 640×480@60 e áudio I2S 48 kHz. Debian 13,
kernel 6.12.

![MAP01 em hires 60 fps, capturado do framebuffer da FPGA](docs/img/doom_hdmi_hires60_map01.png)

Em jogo o HDMI fica em **60 fps** (hires 640×400). Timedemo `demo1`: **92.5 fps**.

## O que você precisa

- DE10-Nano, cartão microSD, monitor HDMI
- Console: mini-USB UART, 115200 8N1
- Opcional: RJ45 (`eth0` DHCP, SSH) e DualShock 3 no micro-USB OTG

## Como funciona

```
 HPS (Linux, Cortex-A9 ×2)                         FPGA
 ┌─────────────────────────────────────┐           ┌──────────────────────────────┐
 │ crispy-doom (CPU1)                  │    DDR    │ scanout 640×480@60           │──► HDMI
 │   shim: paleta + escala (CPU0)      │ ────────► │ troca de buffer no vblank    │
 │ ALSA → snd-de10-hdmi                │           │ ring → I2S 48 kHz            │──► áudio
 │ simpledrm (console em /dev/fb0)     │  ponte LW │ init do ADV7513              │
 └─────────────────────────────────────┘ ────────► └──────────────────────────────┘
```

O Linux escreve quadros e PCM na DDR. A FPGA lê pela f2sdram e manda ao ADV7513.
Mapa de memória e registradores: [docs/fpga-video.md](docs/fpga-video.md).

## Do clone ao cartão

Podman ou Docker. Primeira vez ~20–40 min. O bitstream (`artifacts/soc_system.rbf`)
vai no git; Quartus só se o RTL mudar.

```
./build.sh
xzcat artifacts/de10-nano-trixie.img.xz | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress
```

O U-Boot carrega `soc_system.rbf` de `/boot`. No prompt serial, `setenv nofpga 1; boot`
sobe só o Linux.

Login: `root` / `doom` (também `igor` / `doom`).

```
doom-funk                  # opcional: -warp 1
doom-funk -timedemo demo1
```

| | |
|---|---|
| Trilha (fora do git) | [doom/music/README.md](doom/music/README.md) |
| DualShock 3 | [docs/controle-ps3.md](docs/controle-ps3.md) |
| Autostart no HDMI | ligado; `systemctl disable --now doom-funk` volta o login |
| Atualizar uma placa na LAN | `BOARD=root@<ip> ./provision-board.sh` (RBF e g_ether só com `UPDATE_RBF=1` / `DROP_GADGET=1`) |

A imagem desconfigura a FPGA no shutdown (`fpga-quiesce`). Se um `reboot` travar
no U-Boot, corte a alimentação.

## Repositório

| pasta | |
|---|---|
| [`fpga/`](fpga/README.md) | RTL, Quartus, simulação |
| [`linux/`](linux/README.md) | driver ALSA, ferramentas, DualShock 3 |
| [`sdimage/`](sdimage/README.md) | imagem SD (U-Boot, kernel, rootfs) |
| [`doom/`](doom/README.md) | shim, crispy, launcher, trilha |
| [`docs/`](docs/) | escopo, FPGA, DualShock 3 |
| [`artifacts/`](artifacts/README.md) | binários (fora do git) |

GPL-3.0-or-later. Exceções no [LICENSE](LICENSE).
