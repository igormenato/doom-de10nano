CC ?= arm-linux-gnueabihf-gcc
CFLAGS ?= -O2 -Wall
PREFIX ?= /usr/local
BINS = fbtest fpgagrab audiotool drmgrab

all: $(BINS)

fbtest: fbtest.c
	$(CC) $(CFLAGS) -o $@ $<
fpgagrab: fpgagrab.c ../de10.h
	$(CC) $(CFLAGS) -o $@ fpgagrab.c
audiotool: audiotool.c ../de10.h
	$(CC) $(CFLAGS) -o $@ audiotool.c -lm
drmgrab: drmgrab.c
	$(CC) $(CFLAGS) -o $@ $<

install: all
	install -m755 $(BINS) vidregs $(DESTDIR)$(PREFIX)/bin/

clean:
	rm -f $(BINS)
