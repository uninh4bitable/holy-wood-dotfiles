# Shortcuts for contributors. Installing is ./install.sh, not make.
.PHONY: help test validate validate-fast shaders package hw-report

help:
	@echo "make test           tests/run.sh (hardware fixtures, deploy engine, mocked installer)"
	@echo "make validate       tools/validate.sh (lint, parse, privacy, qmllint, shaders, Hyprland, Rust)"
	@echo "make validate-fast  the quick part of validate"
	@echo "make shaders        recompile shell/**/*.frag.qsb"
	@echo "make package        build the holy-wood package in packaging/arch (no install)"
	@echo "make hw-report      what the installer detects on this machine"

test:
	tests/run.sh

validate:
	tools/validate.sh

validate-fast:
	tools/validate.sh --fast

shaders:
	tools/shaders.sh

package:
	cd packaging/arch && makepkg -f --nodeps

hw-report:
	./install.sh --hw-report
