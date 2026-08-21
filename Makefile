#=====================================================================
# Traffic junction FSM controller
# Verilator + GTKWave workflow
#
#   make            lint, then run both testbenches
#   make lint       strict RTL lint only
#   make sim        run the controller testbench
#   make sim-top    run the board-level smoke test
#   make wave       open the controller waveform in GTKWave
#   make wave-top   open the board waveform in GTKWave
#   make clean      remove build and simulation artefacts
#   make help       list every target
#=====================================================================

SHELL := /bin/bash

VERILATOR ?= verilator
GTKWAVE   ?= gtkwave

BUILD_DIR := build
SIM_DIR   := sim

#---------------------------------------------------------------------
# Sources, in elaboration order. The package must come first.
#---------------------------------------------------------------------
RTL_PKG  := rtl/traffic_pkg.sv
RTL_CORE := rtl/tick_gen.sv \
            rtl/debouncer.sv \
            rtl/seven_seg.sv \
            rtl/traffic_controller.sv
RTL_TOP  := rtl/traffic_top_basys3.sv
RTL_SRCS := $(RTL_PKG) $(RTL_CORE) $(RTL_TOP)

TB_CTRL  := tb/tb_traffic_controller.sv
TB_TOP   := tb/tb_traffic_top.sv

#---------------------------------------------------------------------
# Flags
#
# Lint runs with -Wall and no waivers: the RTL is expected to be clean.
#
# Simulation adds waivers for four warnings that only ever fire in
# testbench code and are idiomatic there: blocking assignments in an
# always block that models a clock, non-blocking assignments inside
# initial, scoreboard signals that are written but not read, and a
# missing timescale on the RTL (supplied on the command line instead).
# Waiving them at the simulation step keeps `make lint` strict.
#---------------------------------------------------------------------
LINT_FLAGS := --lint-only -Wall

SIM_WAIVERS := -Wno-BLKSEQ -Wno-INITIALDLY -Wno-UNUSEDSIGNAL -Wno-TIMESCALEMOD
SIM_FLAGS   := --binary --timing --assert --trace \
               --timescale 1ns/1ps \
               -Wall $(SIM_WAIVERS) \
               -j 0

#---------------------------------------------------------------------
.PHONY: all help lint sim sim-top wave wave-top dirs clean distclean
#---------------------------------------------------------------------

all: lint sim sim-top
	@echo ""
	@echo "  ✓ lint clean, both testbenches passed"

help:
	@echo "Targets:"
	@echo "  lint       strict RTL lint (-Wall, no waivers)"
	@echo "  sim        build and run tb_traffic_controller"
	@echo "  sim-top    build and run tb_traffic_top (board smoke test)"
	@echo "  wave       open $(SIM_DIR)/traffic.vcd in GTKWave"
	@echo "  wave-top   open $(SIM_DIR)/traffic_top.vcd in GTKWave"
	@echo "  all        lint + both testbenches (default)"
	@echo "  clean      remove build and simulation artefacts"

dirs:
	@mkdir -p $(BUILD_DIR) $(SIM_DIR)

#---------------------------------------------------------------------
# Lint
#---------------------------------------------------------------------
lint:
	@echo "==> Linting RTL"
	@$(VERILATOR) $(LINT_FLAGS) --top-module traffic_top_basys3 $(RTL_SRCS)
	@$(VERILATOR) $(LINT_FLAGS) --top-module traffic_controller $(RTL_PKG) $(RTL_CORE)
	@echo "    RTL lint clean"

#---------------------------------------------------------------------
# Controller testbench
#---------------------------------------------------------------------
$(BUILD_DIR)/tb_ctrl: $(RTL_PKG) $(RTL_CORE) $(TB_CTRL) | dirs
	@echo "==> Building tb_traffic_controller"
	@$(VERILATOR) $(SIM_FLAGS) \
		--top-module tb_traffic_controller \
		--Mdir $(BUILD_DIR)/obj_ctrl \
		-o $(abspath $(BUILD_DIR))/tb_ctrl \
		$(RTL_PKG) $(RTL_CORE) $(TB_CTRL)

sim: $(BUILD_DIR)/tb_ctrl
	@echo "==> Running tb_traffic_controller"
	@$(BUILD_DIR)/tb_ctrl

#---------------------------------------------------------------------
# Board smoke test
#---------------------------------------------------------------------
$(BUILD_DIR)/tb_top: $(RTL_SRCS) $(TB_TOP) | dirs
	@echo "==> Building tb_traffic_top"
	@$(VERILATOR) $(SIM_FLAGS) \
		--top-module tb_traffic_top \
		--Mdir $(BUILD_DIR)/obj_top \
		-o $(abspath $(BUILD_DIR))/tb_top \
		$(RTL_SRCS) $(TB_TOP)

sim-top: $(BUILD_DIR)/tb_top
	@echo "==> Running tb_traffic_top"
	@$(BUILD_DIR)/tb_top

#---------------------------------------------------------------------
# Waveforms
#---------------------------------------------------------------------
wave: $(SIM_DIR)/traffic.vcd
	@if [ -f $(SIM_DIR)/traffic.gtkw ]; then \
		$(GTKWAVE) $(SIM_DIR)/traffic.gtkw & \
	else \
		$(GTKWAVE) $(SIM_DIR)/traffic.vcd & \
	fi

wave-top: $(SIM_DIR)/traffic_top.vcd
	@$(GTKWAVE) $(SIM_DIR)/traffic_top.vcd &

$(SIM_DIR)/traffic.vcd: sim
$(SIM_DIR)/traffic_top.vcd: sim-top

#---------------------------------------------------------------------
# Cleaning
#---------------------------------------------------------------------
clean:
	@rm -rf $(BUILD_DIR) obj_dir obj_dir_top
	@rm -f $(SIM_DIR)/*.vcd
	@echo "    cleaned"

distclean: clean
	@rm -rf $(SIM_DIR) .Xil vivado*.jou vivado*.log usage_statistics_webtalk.*
	@echo "    distcleaned"
