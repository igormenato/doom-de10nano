# artifacts

Os binários do projeto ficam aqui. Só o `soc_system.rbf` e este README vão para o
git. O resto é gerado ou copiado localmente e está no `.gitignore`.

A imagem SD (`de10-nano-trixie.img.xz`) sai do `./build.sh` da raiz. Os outros
arquivos vêm da placa pelo comando abaixo, que copia o que está instalado nela e
não apaga nada:

```
BOARD=root@<ip> ./fetch-artifacts.sh
```

Se a senha do root não for a padrão (`doom`), defina `DOOM_PASS`. O script também
grava um `SHA256SUMS` com a soma de todos os arquivos.

| Arquivo | Copiado da placa de | Como reconstruir |
|---|---|---|
| `soc_system.rbf` | `/boot` | [fpga/README.md](../fpga/README.md) |
| `de10-nano-trixie.img.xz` | Não vem da placa | `./build.sh`, veja [sdimage/README.md](../sdimage/README.md) |
| `crispy-doom-opt` | `/usr/local/games` | [doom/crispy/README.md](../doom/crispy/README.md) |
| `doomfb-fpga.so`, `doomfb.so` | `/usr/local/lib` | `doom/shim/build.sh` |
| `snd-de10-hdmi.ko` | O caminho que o `modinfo -n snd-de10-hdmi` informa | [linux/README.md](../linux/README.md#driver-snd-de10-hdmi) |
| `drmgrab`, `fpgagrab`, `fbtest`, `audiotool` | `/usr/local/bin` | [linux/README.md](../linux/README.md#ferramentas) |
| `mandelao.{ogg,mp3,flac}` | `/usr/local/share/doom-funk/pack` | [doom/music/README.md](../doom/music/README.md) |
