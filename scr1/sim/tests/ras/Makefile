.DEFAULT_GOAL := default

src_dir := $(dir $(lastword $(MAKEFILE_LIST)))

asm_src :=
ld_script := $(inc_dir)/link.ld
LDFLAGS := -nostartfiles -nostdlib -Wl,--build-id=none -march=rv32$(ARCH)_zicsr_zifencei -mabi=$(ABI)

include $(inc_dir)/common.mk

$(bld_dir)/ras.elf: $(ld_script) $(bld_dir)/ras.o
	$(RISCV_GCC) -o $@ -T $^ $(LDFLAGS)

.PHONY: default
default: $(bld_dir)/ras.hex
	echo ras.hex>> $(bld_dir)/test_info
