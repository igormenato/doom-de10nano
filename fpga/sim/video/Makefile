RTL := ../rtl/video_timing.sv ../rtl/fwft_fifo.sv ../rtl/fb_reader.sv ../rtl/adv7513_i2c.sv ../rtl/async_fifo.sv ../rtl/audio_ring_reader.sv ../rtl/i2s_tx.sv ../rtl/video_core.sv
obj_dir/Vvideo_core: $(RTL) tb.cpp
	verilator -Wall -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-MULTIDRIVEN -Wno-SYNCASYNCNET --cc --exe --build -O2 --trace \
	  -GI2C_QDIV=4 -GREINIT_CYCLES=2000000 --top-module video_core $(RTL) tb.cpp -CFLAGS -O2 -j 8
run: obj_dir/Vvideo_core
	./obj_dir/Vvideo_core | tee results.txt
	python3 raw2png.py frame.raw frame_sim.png
