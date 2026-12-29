# Makefile for lisp-ds-algo, the course
#
# This directory holds the lessons and the starter code. You do the
# exercises in a workspace of your own, which has its own small Makefile.
#
# Doing the course:
#   make start DIR=~/my-ds-algo
#                   Create a workspace: a copy of starter/ in a new git
#                   repository, registered with ASDF
#
# Working on the course itself:
#   make test       Check that the starter code passes its tests (the default)
#
# Documentation:
#   make info       Build the lessons into an Info manual, build/info/ds-algo.info
#   make info-open  Build it, then show it in the running Emacs (needs its server)
#   make clean      Remove build/
#
# Environment setup (safe to re-run; each step skips work already done):
#   make setup      Install everything below
#   make quicklisp  Install Quicklisp into ~/quicklisp and hook it into ~/.sbclrc
#   make fiveam     Fetch the FiveAM test framework through Quicklisp
#   make hyperspec  Install the local Common Lisp HyperSpec (needs sudo)
#   make doctor     Report the state of each piece without changing anything

SHELL := /bin/bash

QL_DIR    := $(HOME)/quicklisp
QL_SETUP  := $(QL_DIR)/setup.lisp
QL_URL    := https://beta.quicklisp.org/quicklisp.lisp
SBCLRC    := $(HOME)/.sbclrc

# Written by `make registry` in a workspace; only read here, by doctor.
REGISTRY_CONF := $(HOME)/.config/common-lisp/source-registry.conf.d/50-lisp-ds-algo.conf

# The Debian hyperspec package downloads over FTP, which LispWorks no longer
# serves. Its install script uses a pre-placed tarball if one exists, so we
# fetch the same file over HTTPS, verify the hash the package expects, and
# put it where the script looks.
HS_INDEX := /usr/share/doc/hyperspec/Front/index.htm
HS_URL   := https://ftp.lispworks.com/pub/software_tools/reference/HyperSpec-7-0.tar.gz
HS_SHA   := 1ac1666a9dc697dbd8881262cad4371bcd2e9843108b643e2ea93472ba85d7c3
HS_DROP  := /root/tmp/HyperSpec-7-0.tar.gz

# Batch SBCL that ignores ~/.sbclrc and loads Quicklisp explicitly, so
# results don't depend on personal init files.
SBCL_QL := sbcl --noinform --non-interactive --no-userinit --load $(QL_SETUP)

INFO_DIR  := $(CURDIR)/build/info
INFO_FILE := $(INFO_DIR)/ds-algo.info
INFO_SRC  := $(wildcard docs/*.org) docs/build-info.el

.DEFAULT_GOAL := test

.PHONY: test start info info-open clean check-info-tools setup quicklisp fiveam hyperspec doctor check-sbcl check-debian-cl

test: $(QL_SETUP)
	@$(MAKE) --no-print-directory -C starter test

# Expands a leading ~ itself because zsh passes DIR=~/x through unexpanded.
# Refuses a directory that already has anything in it, and one inside this
# repository, where your work would mix with the course again.
start:
	@[ -n "$(DIR)" ] || { echo "Say where to put your workspace: make start DIR=~/my-ds-algo"; exit 1; }
	@dir="$(DIR)"; dir=$$(realpath -m -- "$${dir/#\~/$$HOME}"); \
	case "$$dir/" in "$(CURDIR)/"*) \
	  echo "$$dir is inside the course repository. Pick a directory outside it."; exit 1;; esac; \
	if [ -e "$$dir" ] && { [ ! -d "$$dir" ] || [ -n "$$(ls -A "$$dir")" ]; }; then \
	  echo "$$dir already exists and isn't an empty directory. Nothing was changed."; exit 1; \
	fi; \
	mkdir -p "$$dir" && cp -R starter/. "$$dir/" && \
	git -C "$$dir" init -q && git -C "$$dir" add -A && \
	{ git -C "$$dir" commit -q -m "Starter code" || \
	  echo "Couldn't make the first commit (see above). Fix that, then commit in $$dir."; } && \
	$(MAKE) --no-print-directory -C "$$dir" registry && \
	echo "Your workspace is ready: $$dir" && \
	echo "Restart SLIME if it's running, then begin with docs/topic-00-build-and-debug.org."

info: $(INFO_FILE)

# install-info writes $(INFO_DIR)/dir, the menu Emacs merges into C-h i.
$(INFO_FILE): $(INFO_SRC) | check-info-tools
	@mkdir -p $(INFO_DIR)
	@emacs -Q --batch -l docs/build-info.el \
	  -f ds-algo-export-texinfo $(INFO_DIR)/ds-algo.texi
	@makeinfo --no-split -o $@ $(INFO_DIR)/ds-algo.texi
	@install-info $@ $(INFO_DIR)/dir
	@echo "Built $@"

info-open: info
	@emacsclient -e '(info "$(INFO_FILE)")' >/dev/null || \
	  { echo "No Emacs server. Run M-x server-start, or open this file with C-u C-h i:"; \
	    echo "  $(INFO_FILE)"; exit 1; }

clean:
	rm -rf build

check-info-tools:
	@command -v emacs >/dev/null || { echo "emacs not found"; exit 1; }
	@command -v makeinfo >/dev/null || { echo "makeinfo not found: sudo apt install texinfo"; exit 1; }
	@command -v install-info >/dev/null || { echo "install-info not found: sudo apt install install-info"; exit 1; }

setup: check-sbcl check-debian-cl quicklisp fiveam hyperspec
	@echo "Setup complete. Next: make start DIR=~/my-ds-algo"

check-sbcl:
	@command -v sbcl >/dev/null || { echo "sbcl not found: sudo apt install sbcl"; exit 1; }

# Debian's cl-* packages are found by ASDF before Quicklisp's copies, which
# leads to stale or mixed library versions. Refuse to continue if present.
check-debian-cl:
	@pkgs=$$(dpkg-query -W -f='$${Status} $${Package}\n' 'cl-*' 2>/dev/null \
	         | awk '/ installed / {print $$4}' | tr '\n' ' '); \
	if [ -n "$$pkgs" ]; then \
	  echo "Debian Common Lisp packages are installed: $$pkgs"; \
	  echo "They conflict with Quicklisp. Remove them with:"; \
	  echo "  sudo apt remove $$pkgs && sudo apt autoremove"; \
	  exit 1; \
	fi

quicklisp: $(QL_SETUP)
	@if grep -q 'quicklisp/setup.lisp' $(SBCLRC) 2>/dev/null; then \
	  echo "Quicklisp already loaded by $(SBCLRC)"; \
	else \
	  $(SBCL_QL) --eval '(ql-util:without-prompting (ql:add-to-init-file))'; \
	fi

$(QL_SETUP):
	@tmp=$$(mktemp -d) && trap 'rm -rf "$$tmp"' EXIT && \
	curl -fsSL -o "$$tmp/quicklisp.lisp" $(QL_URL) && \
	sbcl --non-interactive --no-userinit \
	     --load "$$tmp/quicklisp.lisp" \
	     --eval '(quicklisp-quickstart:install :path "$(QL_DIR)/")'

fiveam: $(QL_SETUP)
	@$(SBCL_QL) --eval '(ql:quickload :fiveam :silent t)' \
	            --eval '(format t "FiveAM ~a ready~%" (asdf:component-version (asdf:find-system :fiveam)))'

hyperspec:
	@if [ -f $(HS_INDEX) ]; then \
	  echo "HyperSpec already installed at /usr/share/doc/hyperspec/"; \
	else \
	  tmp=$$(mktemp -d) && trap 'rm -rf "$$tmp"' EXIT && \
	  curl -fsSL -o "$$tmp/hs.tar.gz" $(HS_URL) && \
	  echo "$(HS_SHA)  $$tmp/hs.tar.gz" | sha256sum --check --quiet && \
	  sudo install -D -m 644 "$$tmp/hs.tar.gz" $(HS_DROP) && \
	  { sudo dpkg --configure hyperspec 2>/dev/null || sudo apt-get install -y hyperspec; } && \
	  sudo rm -f $(HS_DROP); \
	fi

doctor:
	@ok() { printf '  %-12s ok    %s\n' "$$1" "$$2"; }; \
	bad() { printf '  %-12s MISSING  %s\n' "$$1" "$$2"; }; \
	command -v sbcl >/dev/null && ok sbcl "$$(sbcl --version)" || bad sbcl "sudo apt install sbcl"; \
	[ -f $(QL_SETUP) ] && ok quicklisp $(QL_DIR) || bad quicklisp "make quicklisp"; \
	grep -q 'quicklisp/setup.lisp' $(SBCLRC) 2>/dev/null && ok sbclrc $(SBCLRC) || bad sbclrc "make quicklisp"; \
	[ -f $(QL_SETUP) ] && v=$$($(SBCL_QL) --eval '(let ((s (asdf:find-system :fiveam nil))) (when s (format t "~a ~a" (asdf:component-version s) (asdf:system-source-directory s))))' 2>/dev/null | tail -1); \
	[ -n "$$v" ] && ok fiveam "$$v" || bad fiveam "make fiveam"; \
	ws=$$(sed -n 's/^(:tree "\(.*\)\/")$$/\1/p' $(REGISTRY_CONF) 2>/dev/null); \
	[ -n "$$ws" ] && [ -f "$$ws/ds-algo.asd" ] && ok workspace "$$ws" || bad workspace "make start DIR=~/my-ds-algo"; \
	[ -f $(HS_INDEX) ] && ok hyperspec /usr/share/doc/hyperspec/ || bad hyperspec "make hyperspec"; \
	command -v emacs >/dev/null && ok emacs "$$(emacs --version | head -1)" || bad emacs "needed by make info"; \
	command -v makeinfo >/dev/null && ok makeinfo "$$(makeinfo --version | head -1)" || bad makeinfo "sudo apt install texinfo"; \
	command -v install-info >/dev/null && ok install-info "$$(command -v install-info)" || bad install-info "sudo apt install install-info"; \
	$(MAKE) --no-print-directory check-debian-cl >/dev/null 2>&1 && ok debian-cl "no conflicting cl-* packages" || bad debian-cl "run: make check-debian-cl"
