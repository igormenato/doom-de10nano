# Simulação do áudio HDMI

Este testbench Verilator liga o ring de áudio na DDR à saída I2S do ADV7513. Ele
usa o RTL de produção de `fpga/rtl/` e o wrapper `hdmi_audio_top.sv`.

## Rodar

Você precisa de Verilator 5, `make`, um compilador C++ e Python com numpy.

```
make run
```

O comando gera um sinal de teste, simula 600 ms e confere o resultado. Ele checa
os limites dos acessos à DDR, as frequências de LRCLK e SCLK, o alinhamento dos
bits do I2S, a recepção bit a bit de todos os quadros e um underrun forçado. No fim
imprime `RESULT: PASS`. Os arquivos da simulação ficam em `out/`.

Se o numpy do sistema não funcionar, use um ambiente virtual:

```
python3 -m venv .venv && . .venv/bin/activate && pip install -r requirements.txt
```

## Testes de mutação

Rode `make run` antes, para gerar `out/input.raw`. Depois rode:

```
./mutate.sh
```

O script troca uma linha do RTL por vez, em cinco mutantes. Cada mutante precisa
fazer o testbench falhar. O resultado de referência está em `mutation_results.txt`.

## Variações

- `SEED=n ./obj_dir/Vhdmi_audio_top` muda a semente do testbench.
- O canal esquerdo do sinal de teste é um seno de 1 kHz. O direito é um seno de
  1,5 kHz, ou a trilha se existir o arquivo `fpga/sim/funkpack/mandelao_map01.ogg`
  (precisa de `ffmpeg`).
- `python3 tb/plots.py` gera PNGs da forma de onda e da comparação entre entrada e
  saída, e o `recovered.wav`, tudo em `out/`. Ele usa o matplotlib, que está no
  `requirements.txt`.
