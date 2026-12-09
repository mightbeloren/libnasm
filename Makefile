.PHONY: all clean

all: libmemory.a libmemory.so

libmemory.o: libmemory.asm
	nasm -f elf64 $< -o $@

libmemory.a: libmemory.o
	ar rcs $@ $<

libmemory.so: libmemory.o
	ld -shared -o $@ $<

clean:
	rm -f libmemory.o libmemory.a libmemory.so
