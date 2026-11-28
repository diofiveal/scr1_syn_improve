.DEFAULT_GOAL := default

src_dir := $(dir $(lastword $(MAKEFILE_LIST)))

asm_src :=
ld_script := $(inc_dir)/link.ld
ADD_ASM_MACRO := -DIPIC=$(IPIC)
LDFLAGS := -nostartfiles -nostdlib -Wl,--build-id=none -march=rv32$(ARCH)_zicsr_zifencei -mabi=$(ABI)
test_elf := $(addprefix $(bld_dir)/,write_error.elf write_error_sync.elf)

include $(inc_dir)/common.mk

$(test_elf): $(bld_dir)/%.elf: $(ld_script) $(bld_dir)/%.o
	$(RISCV_GCC) -o $@ -T $^ $(LDFLAGS)

.PHONY: default
default: $(test_elf:.elf=.hex)
	echo write_error.hex>> $(bld_dir)/test_info
	echo write_error_sync.hex>> $(bld_dir)/test_info
