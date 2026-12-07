XRUN     ?= xrun
RTL_DIR  ?= ../1_rtl
WRAP_DIR := rtl
TB_DIR   := tb
BUILD    := build
RTL_SRCS := \
	$(RTL_DIR)/uart_fifo.v \
	$(RTL_DIR)/uart_tx_fifo.v \
	$(RTL_DIR)/uart_rx_fifo.v \
	$(RTL_DIR)/uart_baud_gen.v \
	$(RTL_DIR)/uart_tx.v \
	$(RTL_DIR)/uart_rx.v \
	$(RTL_DIR)/uart_core.v \
	$(RTL_DIR)/uart_irq.v \
	$(RTL_DIR)/uart_apb.v

.PHONY: all run-xrun check clean
all: run-xrun

check:
	@for f in $(RTL_SRCS); do [ -f $$f ] && echo "OK      $$f" || echo "MISSING $$f"; done

run-xrun:
	mkdir -p $(BUILD)
	$(XRUN) -64bit -clean -access +r -timescale 1ns/1ps \
		-top tb_cmsdk_uart_v3_wrapper \
		$(RTL_SRCS) \
		$(WRAP_DIR)/cmsdk_uart_v3_wrapper.v \
		$(TB_DIR)/tb_cmsdk_uart_v3_wrapper.v \
		-l $(BUILD)/g1_wrapper_xrun.log

clean:
	rm -rf $(BUILD) xcelium.d xrun.history xrun.log
