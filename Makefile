.PHONY: all clean

all: libmemory.a libmemory.so libstring.a libstring.so

%.o: %.asm
	nasm -f elf64 $< -o $@

libmemory.a: libmemory.o
	ar rcs $@ $<

libmemory.so: libmemory.o
	ld -shared -o $@ $<

libstring.a: libstring.o
	ar rcs $@ $<

libstring.so: libstring.o libmemory.so
	ld -shared -o $@ libstring.o -L. -lmemory

clean:
	rm -f *.o *.a *.so
