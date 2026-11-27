src_dir := $(dir $(lastword $(MAKEFILE_LIST)))

asm_src := fence.S
ld_script := $(inc_dir)/link.ld
LDFLAGS := -nostartfiles -nostdlib -Wl,--build-id=none -march=rv32$(ARCH)_zicsr_zifencei -mabi=$(ABI)

include $(inc_dir)/common.mk

.PHONY: default
default: $(bld_dir)/fence.hex
	echo fence.hex >> $(bld_dir)/test_info
