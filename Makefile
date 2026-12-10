NASM = nasm
NASMFLAGS = -f elf64 -w+all -w-reloc-rel-dword -Werror -g -F dwarf

.PHONY: all clean test

all: libmemory.a libmemory.so libstring.a libstring.so libvector.a libvector.so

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

CC = gcc
CFLAGS = -Wall -Wextra -O2

test: tests/bin/libmemory tests/bin/libstring tests/bin/libvector
	./tests/bin/libmemory
	./tests/bin/libstring
	./tests/bin/libvector

tests/bin:
	mkdir -p tests/bin

tests/bin/libmemory: tests/libmemory.c libmemory.a | tests/bin
	$(CC) $(CFLAGS) $< libmemory.a -o $@

tests/bin/libstring: tests/libstring.c libstring.a libmemory.a | tests/bin
	$(CC) $(CFLAGS) $< libstring.a libmemory.a -o $@

tests/bin/libvector: tests/libvector.c libvector.a libmemory.a | tests/bin
	$(CC) $(CFLAGS) $< libvector.a libmemory.a -o $@

clean:
	rm -f *.o *.a *.so
	rm -rf tests/bin
