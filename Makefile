NASM = nasm
NASMFLAGS = -f elf64 -w+all -w-reloc-rel-dword -Werror -g -F dwarf

.PHONY: all clean test

all: libmemory.a libmemory.so libstring.a libstring.so libvector.a libvector.so libfs.a libfs.so libio.a libio.so libconvert.a libconvert.so

%.o: %.asm
	$(NASM) $(NASMFLAGS) $< -o $@

libmemory.a: libmemory.o
	ar rcs $@ $<

libmemory.so: libmemory.o
	ld -shared -o $@ $<

libstring.a: libstring.o
	ar rcs $@ $<

libstring.so: libstring.o libmemory.so
	ld -shared -o $@ libstring.o -L. -lmemory

libvector.a: libvector.o
	ar rcs $@ $<

libvector.so: libvector.o libmemory.so
	ld -shared -o $@ libvector.o -L. -lmemory

libfs.a: libfs.o
	ar rcs $@ $<

libfs.so: libfs.o
	ld -shared -o $@ $<

libio.a: libio.o
	ar rcs $@ $<

libio.so: libio.o
	ld -shared -o $@ $<

libconvert.a: libconvert.o
	ar rcs $@ $<

libconvert.so: libconvert.o
	ld -shared -o $@ $<

CC = gcc
CFLAGS = -Wall -Wextra -O2

test: tests/bin/libmemory tests/bin/libmemory_threads tests/bin/libstring tests/bin/libvector tests/bin/libfs tests/bin/libio tests/bin/libconvert
	./tests/bin/libmemory
	./tests/bin/libmemory_threads
	./tests/bin/libstring
	./tests/bin/libvector
	./tests/bin/libfs
	./tests/bin/libio
	./tests/bin/libconvert

tests/bin:
	mkdir -p tests/bin

tests/bin/libmemory: tests/libmemory.c libmemory.a | tests/bin
	$(CC) $(CFLAGS) $< libmemory.a -o $@

tests/bin/libmemory_threads: tests/libmemory_threads.c libmemory.a | tests/bin
	$(CC) $(CFLAGS) -pthread $< libmemory.a -o $@

tests/bin/libstring: tests/libstring.c libstring.a libmemory.a | tests/bin
	$(CC) $(CFLAGS) $< libstring.a libmemory.a -o $@

tests/bin/libvector: tests/libvector.c libvector.a libmemory.a | tests/bin
	$(CC) $(CFLAGS) $< libvector.a libmemory.a -o $@

tests/bin/libfs: tests/libfs.c libfs.a | tests/bin
	$(CC) $(CFLAGS) $< libfs.a -o $@

tests/bin/libio: tests/libio.c libio.a libfs.a | tests/bin
	$(CC) $(CFLAGS) $< libio.a libfs.a -o $@

tests/bin/libconvert: tests/libconvert.c libconvert.a | tests/bin
	$(CC) $(CFLAGS) $< libconvert.a -o $@

clean:
	rm -f *.o *.a *.so
	rm -rf tests/bin
