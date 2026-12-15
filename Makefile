CC ?= clang
CFLAGS ?= -O2 -Wall -Wextra
OBJCFLAGS ?= -O2 -Wall -Wextra -fobjc-arc
LDFLAGS ?= -framework IOKit -framework CoreFoundation -framework IOUSBHost -framework Foundation

C_SRC = main.c keyrox_hid.c keyrox_proto.c
OBJC_SRC = keyrox_reset.m keyrox_service.m
OBJ = $(C_SRC:.c=.o) $(OBJC_SRC:.m=.o)
TARGET = keyrox-ctl

INSTALL_DIR ?= $(HOME)/.local/bin

all: $(TARGET) daemon

daemon:
	$(MAKE) -C daemon

gui:
	$(MAKE) -C gui

test:
	@mkdir -p tests
	$(CC) $(CFLAGS) -I. tests/test_proto.c keyrox_proto.c -o tests/test_proto
	@./tests/test_proto
	$(CC) $(CFLAGS) -I. tests/test_parse.c -o tests/test_parse
	@./tests/test_parse
	$(CC) $(CFLAGS) -I. tests/test_recovery.c -o tests/test_recovery
	@./tests/test_recovery
	$(CC) $(CFLAGS) -I. tests/test_boot_session.c -o tests/test_boot_session
	@./tests/test_boot_session
	$(CC) $(OBJCFLAGS) -I. tests/test_service.m -framework Foundation -o tests/test_service
	@./tests/test_service
	$(CC) $(OBJCFLAGS) -I. tests/test_gui_validation.m -framework Foundation -framework CoreFoundation -o tests/test_gui_validation
	@./tests/test_gui_validation
	$(CC) $(OBJCFLAGS) -I. tests/test_bridge_policy.m -framework Foundation -o tests/test_bridge_policy
	@./tests/test_bridge_policy
	$(CC) $(CFLAGS) -I. tests/test_hid_transactions.c keyrox_proto.c -framework IOKit -framework CoreFoundation -o tests/test_hid_transactions
	@./tests/test_hid_transactions
	$(CC) $(OBJCFLAGS) -I. tests/test_watchdog.m keyrox_reset.m keyrox_hid.c keyrox_proto.c $(LDFLAGS) -framework AppKit -framework CoreGraphics -o tests/test_watchdog
	@./tests/test_watchdog

test-webkit: gui
	$(CC) $(OBJCFLAGS) -I. tests/test_webkit_smoke.m -framework Cocoa -framework WebKit -o tests/test_webkit_smoke
	@./tests/test_webkit_smoke gui/build/Keyrox.app/Contents/Resources/ui/index.html

$(TARGET): $(OBJ)
	$(CC) $(OBJ) $(LDFLAGS) -o $@

$(OBJ): keyrox_proto.h keyrox_hid.h keyrox_keys.h keyrox_reset.h keyrox_parse.h keyrox_transport_internal.h keyrox_recovery.h keyrox_target_policy.h keyrox_boot_session.h keyrox_service.h

%.o: %.c
	$(CC) $(CFLAGS) -c $< -o $@

%.o: %.m
	$(CC) $(OBJCFLAGS) -c $< -o $@

universal:
	$(CC) -arch arm64 -arch x86_64 $(CFLAGS) $(OBJCFLAGS) $(LDFLAGS) $(C_SRC) $(OBJC_SRC) -o $(TARGET)
	$(MAKE) -C daemon universal

clean:
	rm -f $(OBJ) $(TARGET) tests/test_proto tests/test_watchdog tests/test_hid_transactions tests/test_parse tests/test_gui_validation tests/test_recovery tests/test_service tests/test_bridge_policy tests/test_webkit_smoke tests/test_boot_session
	$(MAKE) -C daemon clean
	$(MAKE) -C gui clean

install: $(TARGET)
	$(MAKE) -C daemon universal
	mkdir -p $(INSTALL_DIR)
	cp $(TARGET) $(INSTALL_DIR)/$(TARGET)
	chmod +x $(INSTALL_DIR)/$(TARGET)
	cp daemon/keyrox-watchdog $(INSTALL_DIR)/keyrox-watchdog
	chmod +x $(INSTALL_DIR)/keyrox-watchdog
	@echo "Installed $(TARGET) and keyrox-watchdog to $(INSTALL_DIR)"

.PHONY: all clean install universal daemon gui test test-webkit
