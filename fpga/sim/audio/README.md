# Simulação do áudio HDMI (Verilator)

Ring na DDR → I2S do ADV7513. RTL de produção em `fpga/rtl/` + wrapper
`hdmi_audio_top.sv`.

```
make run          # bit-exact, 48 kHz, underrun forçado
./mutate.sh       # 5 mutantes; cada um tem que falhar o TB
```

`tb/make_input.py` e `tb/plots.py` precisam de numpy (`requirements.txt`).
Se o `numpy` do sistema for um stub quebrado:

```
python3 -m venv .venv && . .venv/bin/activate && pip install -r requirements.txt
```

`SEED=n ./obj_dir/Vhdmi_audio_top` varia a semente. Sem a trilha em
`funkpack/`, `tb/make_input.py` gera um seno.

`tb/plots.py` tira PNGs do VCD e `recovered.wav`. Resultado dos mutantes:
`mutation_results.txt`.
