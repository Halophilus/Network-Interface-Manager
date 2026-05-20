###############################################################################
# Interface Manager Platform (Erlang Mini Project)
###############################################################################

usage:
	@echo "make all			Build all Erlang source files"
	@echo "make compile		Compile Erlang sources into ebin"
	@echo "make app			Place network_manager.app into ebin from .app.src"
	@echo "make build   	Run both compile and app packaging"
	@echo "make clean		Remove generated *.beam files and generated .app"
	@echo "make shell		Start erl with ebin on the code path"
	@echo "make run			Start the shell and optionally boot the application"
	@echo "make test		Run Lux test suite"

###############################################################################
include vsn.mk
PKG_NAME := network_manager_application
RELEASE_NAME := $(PKG_NAME)-$(NET_INT_VSN)
APP_FILE := ${PKG_NAME}.app
APP_SRC := ${APP_FILE}.src
EBIN_DIR := ebin
EBIN_EXISTS := $(wildcard $(EBIN_DIR)/.)
SRC_DIR := src
LUX_DIR := lux
LUX_LOGS_DIR := $(LUX_DIR)/lux_logs
SRC_FILES := \
	$(SRC_DIR)/alarm_handler.erl \
	$(SRC_DIR)/interface_supervisor.erl \
	$(SRC_DIR)/network_interface_manager.erl \
	$(SRC_DIR)/$(PKG_NAME)_app.erl \
	$(SRC_DIR)/table_handler.erl \
	$(SRC_DIR)/rpc_receiver.erl
TEST_FILES := \
	network-manager-jsonrpc.lux \
	network-manager-direct.lux 

.PHONY: all compile app build clean shell run test
all: clean build run

compile:
ifeq ($(EBIN_EXISTS),)
	@mkdir $(EBIN_DIR)
endif
	@erlc $(SRC_FILES) && mv *.beam $(EBIN_DIR)
	@if [ $$? -ne 0 ]; then \
		$(MAKE) clean; \
		exit 1; \
	fi

app: 	
	@cp $(SRC_DIR)/$(APP_SRC) $(EBIN_DIR)/$(APP_FILE)

build: compile app

clean:
	@rm -rf $(EBIN_DIR)/*

shell:
	@erl -pa $(EBIN_DIR)

run: build
	@erl -pa $(EBIN_DIR) -eval "application:start(network_manager_application), \
								logger:set_primary_config(level, info)." || \
	 $(MAKE) clean

test:
	@cd $(LUX_DIR) && lux $(TEST_FILES)
###############################################################################
