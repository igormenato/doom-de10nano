# doom-de10nano

Doom no **DE10-Nano**. O ARM Cortex-A9 roda crispy-doom + freedoom2; a FPGA gera o HDMI — 640×480@60 e áudio 48 kHz. Debian 13, kernel 6.12.

![MAP01 em hires 60 fps, capturado do framebuffer da FPGA](docs/img/doom_hdmi_hires60_map01.png)

Em jogo: **60 fps** estáveis no HDMI (hires 640×400). Timedemo `demo1`: **92.5 fps**.

## como funciona

```
 HPS (Linux, Cortex-A9 ×2)                                  FPGA
 ┌──────────────────────────────────────┐                   ┌─────────────────────────────────┐
 │ crispy-doom-opt (CPU1)               │      DDR          │ fb_reader → 640×480@60          │──► HDMI
 │   shim: paleta + escala (CPU0)       │ ───────────────►  │   troca de buffer no vblank     │
 │ ALSA → snd-de10-hdmi                 │                   │ ring → I2S 48 kHz               │──► áudio
 │ simpledrm (console)                  │   LW 0xFF200000   │ init do ADV7513                 │
 └──────────────────────────────────────┘ ───────────────►  └─────────────────────────────────┘
```

O Linux escreve quadros e áudio na DDR. A FPGA lê pela f2sdram e envia ao ADV7513. RTL, memória e registradores: [docs/fpga-video.md](docs/fpga-video.md).

## na placa

```
xzcat artifacts/de10-nano-trixie.img.xz | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress
```

Copie `soc_system.rbf` para `/boot`. O U-Boot carrega a FPGA. No serial, `setenv nofpga 1; boot` sobe só o Linux.

SSH pela USB: `root@10.42.0.77`, senha `doom`. Instale driver e ferramentas ([linux/README.md](linux/README.md)) e rode `doom/install-doom-funk.sh`.

```
doom-funk                  # opcional: -warp 1
doom-funk -timedemo demo1
```

- Trilha (fora do git): [doom/music/README.md](doom/music/README.md)
- Controle PS3: [docs/controle-ps3.md](docs/controle-ps3.md). A porta OTG é a rede USB ou o controle.
- Autostart no HDMI: `systemctl enable --now doom-funk`

Se o `reboot` travar no U-Boot, instale o `fpga-quiesce` e desligue/ligue na tomada.

## código

| pasta | |
|---|---|
| [`fpga/`](fpga/) | RTL, Quartus, simulação. Build: `fpga/build.sh` |
| [`linux/`](linux/README.md) | driver ALSA, ferramentas, DualShock 3 |
| [`sdimage/`](sdimage/README.md) | imagem SD (U-Boot, kernel, rootfs) |
| [`doom/`](doom/) | [shim](doom/shim/NOTES.md), [crispy](doom/crispy/README.md), launcher |
