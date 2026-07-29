# Copyright (c) 2026 OST - Ostschweizer Fachhochschule (Rapperswil).
# Licensed under the Apache License, Version 2.0.
# SPDX-License-Identifier: Apache-2.0
#
# cocotb unit benches for the TDC building blocks (course "Option B" track).
# The container ships cocotb 2.0 - note the 2.0 variable names
# (COCOTB_TOPLEVEL / COCOTB_TEST_MODULES; the 1.x TOPLEVEL/MODULE are gone).
#
# Usage (inside the container, from this directory):
#   make DUT=tdc_counter        # one DUT
#   make regression             # all five DUTs
#   make clean
#
# Simulator: Icarus Verilog (event-driven; handles the behavioral transport
# delays of tdc_delay_line natively). SIM=verilator also works for the
# purely synchronous DUTs.

SIM           ?= icarus
TOPLEVEL_LANG ?= verilog

DUT ?= tdc_counter

# CURDIR, not PWD: with `make -C` (as CI calls us), PWD is the caller's dir
VERILOG_SOURCES = $(CURDIR)/../$(DUT).sv
COCOTB_TOPLEVEL     = $(DUT)
COCOTB_TEST_MODULES = test_$(DUT)

# One build dir PER DUT: cocotb caches the compiled simulator in SIM_BUILD,
# and without this, switching DUT reuses the previous DUT's binary
# ("Can not find root handle ...").
SIM_BUILD = sim_build_$(DUT)

# SystemVerilog-2012 subset for Icarus
ifeq ($(SIM),icarus)
COMPILE_ARGS += -g2012
endif

# Small widths where exhaustive/wrap testing needs them
ifeq ($(DUT),tdc_counter)
ifeq ($(SIM),icarus)
COMPILE_ARGS += -Ptdc_counter.Width=8
endif
endif

include $(shell cocotb-config --makefiles)/Makefile.sim

DUTS = tdc_counter tdc_sync_edge tdc_fifo tdc_coinc_check tdc_delay_line

.PHONY: regression
regression:
	@for d in $(DUTS); do \
	  $(MAKE) --no-print-directory DUT=$$d || exit 1; \
	done
	@echo "cocotb regression: all DUTs passed"
