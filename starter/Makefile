# Makefile for your ds-algo workspace
#
#   make test       Run the full FiveAM suite in a fresh SBCL (the default)
#   make registry   Tell ASDF (and so SLIME) to load ds-algo from this directory
#
# `make registry` was run for you when the workspace was created. Run it
# again if you move this directory or switch back from another workspace.

SHELL := /bin/bash

QL_SETUP := $(HOME)/quicklisp/setup.lisp

REGISTRY_DIR  := $(HOME)/.config/common-lisp/source-registry.conf.d
REGISTRY_CONF := $(REGISTRY_DIR)/50-lisp-ds-algo.conf

.DEFAULT_GOAL := test

.PHONY: test registry

# Fresh image every run, so nothing left over in a SLIME session can make a
# test pass. --no-userinit ignores ~/.sbclrc, so results don't depend on
# personal init files. This directory is added to ASDF's search path
# directly, so this works even without `make registry`. Exits 1 on any
# failure.
test:
	@[ -f "$(QL_SETUP)" ] || { echo "Quicklisp not found: run 'make setup' in the course directory"; exit 1; }
	@sbcl --noinform --non-interactive --no-userinit --load "$(QL_SETUP)" \
	  --eval '(push #p"$(CURDIR)/" asdf:*central-registry*)' \
	  --eval '(ql:quickload :ds-algo/tests :silent t)' \
	  --eval '(uiop:quit (if (fiveam:run! (uiop:find-symbol* :all-tests :ds-algo/tests)) 0 1))'

registry:
	@mkdir -p "$(REGISTRY_DIR)"
	@echo '(:tree "$(CURDIR)/")' > "$(REGISTRY_CONF)"
	@echo "ASDF now loads ds-algo from $(CURDIR)"
