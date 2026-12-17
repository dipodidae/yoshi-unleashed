# Per-hack work goes through ./rf (./rf -h). Exported from romforge by `./rf export`.
PY := .venv/bin/python
SHELL := /usr/bin/env bash
.PHONY: help setup lint

help:
	@echo "make setup   local tools (.tools/), venv (.venv/), git hooks"
	@echo "make lint    byte-compile the Python"
	@echo "per hack:    ./rf build <hack> / ./rf test <hack> / ./rf patch <hack>   (./rf -h for everything)"

setup:
	core/scripts/setup.sh

lint:
	$(PY) -m py_compile core/rf/*.py core/rf/art/*.py packs/*/levellab/*.py
