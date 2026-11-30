cd /root/build/o3p
CFLAGS="-O3 -g -mcpu=cortex-a9 -mtune=cortex-a9 -mfpu=neon -mfloat-abi=hard -ftree-vectorize -flto=2 -fno-plt" LDFLAGS="-flto=2" ../src-opt/configure > configure.log 2>&1 && ( make -j2 -C textscreen && make -j2 -C opl && make -j2 -C pcsound && make -j2 -C src crispy-doom ) > make.log 2>&1; echo "o3p rc=$?"; echo BUILD_DONE
