# Single entry point for the RV32IM SoC + int8 accelerator.
ROOT      := $(abspath .)
BUILD     := $(ROOT)/build
CROSS     ?= riscv64-unknown-elf-
CC        := $(CROSS)gcc
OBJCOPY   := $(CROSS)objcopy
ARCH      := -march=rv32im_zicsr -mabi=ilp32
CFLAGS    := $(ARCH) -nostdlib -ffreestanding -O2 -g -Wall -Wextra \
             -I$(ROOT)/sw/runtime -I$(ROOT)/sw/lib -I$(ROOT)/sw/generated
LDFLAGS   := -T$(ROOT)/sw/runtime/link.ld -lgcc
PY        ?= python3
VENV_PY   := $(if $(wildcard /tmp/venv/bin/python),/tmp/venv/bin/python,$(PY))

RTL := \
  rtl/core/regfile.sv rtl/core/alu.sv rtl/core/muldiv.sv rtl/core/csr_file.sv rtl/core/rv32im_core.sv \
  rtl/soc/sram.sv rtl/soc/uart.sv rtl/soc/timer.sv rtl/soc/tohost.sv \
  rtl/soc/axil_interconnect.sv rtl/soc/axil_cpu_adapter.sv rtl/soc/axil_periph_slave.sv \
  rtl/accel/nna_top.sv rtl/soc/soc_top.sv

RUNTIME := sw/runtime/crt0.S sw/runtime/uart.c sw/runtime/mem.c

.PHONY: all sim isa nna hello dhry mnist mnist-train synth synth-fpga test clean

all: sim

$(BUILD)/obj_dir/Vsoc_top: $(RTL) tb/sim_main.cpp
	mkdir -p $(BUILD)
	verilator --cc --exe --build -O2 -Wno-fatal --top-module soc_top \
	  -Irtl/include $(RTL) $(ROOT)/tb/sim_main.cpp -Mdir $(BUILD)/obj_dir

sim: $(BUILD)/obj_dir/Vsoc_top

$(BUILD)/%.elf: $(RUNTIME) $(BUILD)/obj_dir/Vsoc_top
	@mkdir -p $(BUILD)

$(BUILD)/hello.elf: $(RUNTIME) sw/apps/hello.c
	$(CC) $(CFLAGS) $(RUNTIME) sw/apps/hello.c $(LDFLAGS) -o $@

$(BUILD)/isa.elf: $(RUNTIME) sw/tests/isa/isa_tests.c
	$(CC) $(CFLAGS) $(RUNTIME) sw/tests/isa/isa_tests.c $(LDFLAGS) -o $@

$(BUILD)/nna.elf: $(RUNTIME) sw/lib/nna.c sw/lib/nn_ops.c sw/apps/nna_smoke.c
	$(CC) $(CFLAGS) $(RUNTIME) sw/lib/nna.c sw/lib/nn_ops.c sw/apps/nna_smoke.c $(LDFLAGS) -o $@

$(BUILD)/dhry.elf: $(RUNTIME) sw/lib/nn_ops.c sw/apps/dhry_lite.c
	$(CC) $(CFLAGS) $(RUNTIME) sw/lib/nn_ops.c sw/apps/dhry_lite.c $(LDFLAGS) -o $@

$(BUILD)/mnist_nna.elf: $(RUNTIME) sw/lib/nna.c sw/lib/nn_ops.c sw/apps/mnist_infer.c sw/generated/mnist_model.h
	$(CC) $(CFLAGS) -DUSE_NNA=1 -DUSE_CUSTOM=1 $(RUNTIME) sw/lib/nna.c sw/lib/nn_ops.c sw/apps/mnist_infer.c $(LDFLAGS) -o $@

$(BUILD)/mnist_sw.elf: $(RUNTIME) sw/lib/nna.c sw/lib/nn_ops.c sw/apps/mnist_infer.c sw/generated/mnist_model.h
	$(CC) $(CFLAGS) -DUSE_NNA=0 $(RUNTIME) sw/lib/nna.c sw/lib/nn_ops.c sw/apps/mnist_infer.c $(LDFLAGS) -o $@

$(BUILD)/%.hex: $(BUILD)/%.elf
	$(OBJCOPY) -O binary $< $(BUILD)/$*.bin
	$(PY) scripts/bin2hex.py $(BUILD)/$*.bin $@

define RUN_SIM
	$(BUILD)/obj_dir/Vsoc_top +HEX=$(BUILD)/$(1).hex +MAX_CYCLES=$(2)
endef

hello: sim $(BUILD)/hello.hex
	$(call RUN_SIM,hello,200000)

isa: sim $(BUILD)/isa.hex
	$(call RUN_SIM,isa,2000000)

nna: sim $(BUILD)/nna.hex
	$(call RUN_SIM,nna,2000000)

dhry: sim $(BUILD)/dhry.hex
	$(call RUN_SIM,dhry,5000000)

mnist-data:
	bash scripts/download_mnist.sh

mnist-train: mnist-data
	PYTHONPATH=python $(VENV_PY) python/train_mnist.py --data data/mnist --out sw/generated --epochs 4 --rtl-images 20

mnist: sim $(BUILD)/mnist_nna.hex $(BUILD)/mnist_sw.hex
	@echo "=== accelerator ==="
	$(call RUN_SIM,mnist_nna,50000000)
	@echo "=== software ==="
	$(call RUN_SIM,mnist_sw,200000000)

synth:
	bash scripts/synth_yosys.sh results/yosys_generic.txt

synth-fpga:
	bash scripts/synth_fpga.sh ecp5
	bash scripts/synth_fpga.sh ice40

test: isa nna hello
	$(PY) python/iss.py $(BUILD)/hello.bin

clean:
	rm -rf $(BUILD)
