# audio-sim: HPS DDR ring -> ADV7513 I2S (DE10-Nano), Verilator spike
rtl/hdmi_audio_top.sv     top: clk_bus (100 MHz) + clk_audio (24.576 MHz = MCLK = 512fs)
rtl/audio_ring_reader.sv  CSR slave (LW bridge) + Avalon-MM burst read master (f2sdram, 64-bit, word addr)
rtl/async_fifo.sv         gray-pointer dual-clock FIFO, 32 x 64 bit (64 frames)
rtl/i2s_tx.sv             48 kHz timing, Philips I2S, SCLK 64fs, 16-bit, underrun -> silence
tb/tb.cpp                 DDR model, ALSA-like CPU writer, I2S receiver, checks
tb/make_input.py          input: L = 1 kHz sine, R = funkpack ogg decoded to 48 kHz
tb/plots.py               waveform PNGs from VCD, recovered vs input, recovered.wav
mutate.sh                 5 RTL mutants, each must make the TB fail (mutation_results.txt)
make run && python3 tb/plots.py ; SEED=n ./obj_dir/Vhdmi_audio_top for other random seeds
ADV7513 regs to match: 0x0A=0x00 0x0B=0x0E 0x0C=0x04 0x14=0x02 0x15=0x20, N=6144 (0x01..0x03 = 00 18 00)
