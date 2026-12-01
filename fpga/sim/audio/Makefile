PROD := ../../rtl
RTL := $(PROD)/async_fifo.sv $(PROD)/audio_ring_reader.sv $(PROD)/i2s_tx.sv hdmi_audio_top.sv
obj_dir/Vhdmi_audio_top: $(RTL) tb/tb.cpp
	verilator -Wall -Wno-UNUSEDSIGNAL --cc --exe --build -O3 --trace --timescale 1ps/1ps \
	  --top-module hdmi_audio_top $(RTL) tb/tb.cpp -CFLAGS -O2 -j 8
run: obj_dir/Vhdmi_audio_top out/input.raw
	./obj_dir/Vhdmi_audio_top | tee out/results.txt
out/input.raw:
	python3 tb/make_input.py 24000
