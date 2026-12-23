SHELL := /bin/bash
SCRIPTS := $(wildcard tests/*.sh labs/*/scripts/*.sh labs/*/tests/*.sh)
SUDO := $(shell [ "$$(id -u)" -eq 0 ] || echo sudo)

.DEFAULT_GOAL := help
.PHONY: help lint test test-samba test-dmz test-backups test-raid

help: ## Muestra esta ayuda
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  make %-14s %s\n", $$1, $$2}'

lint: ## Analiza los scripts, su formato y los enlaces de las guías
	shellcheck -x $(SCRIPTS)
	shfmt -i 4 -ci -sr -d $(SCRIPTS)
	tests/check-links.sh

test: test-samba test-dmz test-backups test-raid ## Ejecuta los cuatro laboratorios

test-samba: ## Dominio con servidor y cliente (necesita Docker)
	@labs/01-samba-active-directory/tests/test-domain.sh

test-dmz: ## Cortafuegos en espacios de red aislados (necesita root)
	@$(SUDO) labs/02-nftables-dmz/tests/test-dmz.sh

test-backups: ## Copia, desastre y restauración por SFTP
	@labs/03-duplicity-encrypted-backups/tests/test-backups.sh

test-raid: ## Avería y sustitución de un disco virtual (necesita root)
	@$(SUDO) labs/04-raid1-lvm-recovery/tests/test-raid.sh
