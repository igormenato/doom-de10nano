# simulação do áudio HDMI (Verilator)

Ring na DDR → ADV7513 I2S. Usa o RTL de produção em `fpga/rtl/` mais o wrapper `hdmi_audio_top.sv`. `make run` e, para os mutantes, `./mutate.sh`.

| arquivo | função |
|---|---|
| `hdmi_audio_top.sv` | wrapper de sim: `clk_bus` 100 MHz + `clk_audio` 24.576 MHz |
| `fpga/rtl/audio_ring_reader.sv` | CSR (LW) + master Avalon-MM 64-bit |
| `fpga/rtl/async_fifo.sv` | FIFO dual-clock, ponteiros Gray, 32 × 64 bit |
| `fpga/rtl/i2s_tx.sv` | 48 kHz, Philips I2S, SCLK 64 fs, 16 bit; underrun → silêncio |
| `tb/tb.cpp` | modelo de DDR, escritor estilo ALSA, receptor I2S |
| `tb/make_input.py` | L = seno 1 kHz, R = trilha em 48 kHz |
| `tb/plots.py` | PNGs do VCD, recovered vs input, `recovered.wav` |
| `mutate.sh` | 5 mutantes no RTL; cada um tem que falhar o TB (`mutation_results.txt`) |

`SEED=n ./obj_dir/Vhdmi_audio_top` varia a semente. Registradores ADV7513 do áudio: `0x0A=0x00 0x0B=0x0E 0x0C=0x04 0x14=0x02 0x15=0x20`, N=6144 (`0x01..03 = 00 18 00`).
