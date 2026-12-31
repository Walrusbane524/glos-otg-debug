# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Guilherme de Menezes Furtado

PYTHON ?= python3
ZIP = dist/glos-otg-debug.zip
UPDATE_ZIP = dist/update.zip

INSTALLER_SRC ?=

all: test

test:
	$(PYTHON) tests/test_otg_debug.py

test-zip: package
	$(PYTHON) tests/app_zip_test.py $(ZIP)
	$(PYTHON) tests/app_zip_test.py $(UPDATE_ZIP)
	$(PYTHON) tests/update_zip_test.py
	$(PYTHON) tests/app_installer_real_test.py $(if $(INSTALLER_SRC),--source "$(INSTALLER_SRC)",) $(ZIP)
	$(PYTHON) tests/app_installer_real_test.py $(if $(INSTALLER_SRC),--source "$(INSTALLER_SRC)",) $(UPDATE_ZIP)

check-syntax:
	@for f in app/glos-otg-debug/*.sh; do \
		dash -n "$$f" || exit 1; \
		busybox sh -n "$$f" || exit 1; \
	done
	@echo "ok    sintaxe dash + BusyBox"

check-version:
	$(PYTHON) tests/check_version.py

package:
	sh scripts/package.sh

verify-all: check-syntax check-version test test-zip

clean:
	rm -rf dist

.PHONY: all test test-zip check-syntax check-version package verify-all clean
