#!/bin/bash
# mutation tests: each mutant must make the testbench FAIL
# copies production RTL from fpga/rtl/ plus the sim wrapper
set -u
PROD=../../rtl
run_mut() { name=$1; file=$2; from=$3; to=$4
  d=mut/$name; rm -rf $d; mkdir -p $d/rtl
  cp $PROD/async_fifo.sv $PROD/audio_ring_reader.sv $PROD/i2s_tx.sv hdmi_audio_top.sv $d/rtl/
  python3 -c "import sys;p='$d/rtl/$file';s=open(p).read();assert sys.argv[1] in s;open(p,'w').write(s.replace(sys.argv[1],sys.argv[2],1))" "$from" "$to" || { echo "$name: pattern not found"; return; }
  verilator -Wno-fatal -Wno-UNUSEDSIGNAL --cc --exe --build -O3 --trace --timescale 1ps/1ps --Mdir $d/obj --top-module hdmi_audio_top \
    $d/rtl/async_fifo.sv $d/rtl/audio_ring_reader.sv $d/rtl/i2s_tx.sv $d/rtl/hdmi_audio_top.sv tb/tb.cpp -CFLAGS -O2 -j 8 >/dev/null 2>&1
  mkdir -p $d/out && cp out/input.raw $d/out/
  (cd $d && ./obj/Vhdmi_audio_top > result.txt 2>/dev/null); rc=$?
  echo "== $name (exit $rc): $(grep -c FAIL $d/result.txt) failing check(s)"; grep FAIL $d/result.txt | grep -v RESULT | head -3
}
run_mut left_justified i2s_tx.sv "(k >= 5'd1 && k <= 5'd16) ? word[bidx]" "(k <= 5'd15) ? word[4'(5'd15 - k)]"
run_mut wrap_off_by_one audio_ring_reader.sv "(rptr_w + 29'd1 == size_w)" "(rptr_w + 29'd1 > size_w)"
run_mut half_swap i2s_tx.sv "next_frame <= fifo_rdata[31:0];" "next_frame <= fifo_rdata[63:32];"
run_mut no_space_check audio_ring_reader.sv "29'(space) >= want" "1'b1"
run_mut no_primed i2s_tx.sv "if (primed && en) underrun_toggle" "if (en) underrun_toggle"
