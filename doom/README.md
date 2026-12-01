# Doom

crispy-doom 7.0 + Freedoom2, shim de vídeo na FPGA, launcher `doom-funk`.

Na placa, como root (já na imagem, ou copiado por `provision-board.sh`):

```
doom-funk                  # opcional: -warp 1
doom-funk -timedemo demo1
```

`install-doom-funk.sh` (nesta pasta, shim e launcher ao lado) instala o shim,
o crispy otimizado se existir, o unit systemd sem habilitar autostart, e o
mapeamento do DualShock 3.

| | |
|---|---|
| [shim/NOTES.md](shim/NOTES.md) | `doomfb` (LD_PRELOAD), `DOOMFB_*` |
| [crispy/README.md](crispy/README.md) | build na placa, timedemo 45.5 → 92.5 |
| [music/README.md](music/README.md) | trilha (fora do git) |
| `launcher/` | `doom-funk`, `doom-funk-track`, `doom-funk.service` |
| `config/` | `crispy-doom.cfg` / `default.cfg` semeados na placa |

Fallbacks do launcher: `DOOMFB_LEGACY=1` (shim v1 + crispy Debian),
`DOOMFB=0` (kmsdrm), `DOOM_BIN=/usr/games/crispy-doom`.
