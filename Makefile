NASM = nasm
NASMFLAGS = -f elf64 -w+all -w-reloc-rel-dword -Werror -g -F dwarf

.PHONY: all clean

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

clean:
	rm -f *.o *.a *.so
