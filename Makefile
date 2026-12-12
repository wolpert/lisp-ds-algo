# Makefile for lisp-ds-algo
#
# Development:
#   make test       Run the full FiveAM suite in a fresh SBCL (the default)
#
# Environment setup (safe to re-run; each step skips work already done):
#   make setup      Install everything below
#   make quicklisp  Install Quicklisp into ~/quicklisp and hook it into ~/.sbclrc
#   make fiveam     Fetch the FiveAM test framework through Quicklisp
#   make registry   Tell ASDF where this project lives
#   make hyperspec  Install the local Common Lisp HyperSpec (needs sudo)
#   make doctor     Report the state of each piece without changing anything

SHELL := /bin/bash

QL_DIR    := $(HOME)/quicklisp
QL_SETUP  := $(QL_DIR)/setup.lisp
QL_URL    := https://beta.quicklisp.org/quicklisp.lisp
SBCLRC    := $(HOME)/.sbclrc

REGISTRY_DIR  := $(HOME)/.config/common-lisp/source-registry.conf.d
REGISTRY_CONF := $(REGISTRY_DIR)/50-lisp-ds-algo.conf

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

.DEFAULT_GOAL := test

.PHONY: test setup quicklisp fiveam registry hyperspec doctor check-sbcl check-debian-cl

# Fresh image every run, so nothing left over in a SLIME session can make a
# test pass. The project directory is added to ASDF's search path directly,
# so this works even without `make registry`. Exits 1 on any failure.
test: $(QL_SETUP)
	@$(SBCL_QL) \
	  --eval '(push #p"$(CURDIR)/" asdf:*central-registry*)' \
	  --eval '(ql:quickload :ds-algo/tests :silent t)' \
	  --eval '(uiop:quit (if (fiveam:run! (uiop:find-symbol* :all-tests :ds-algo/tests)) 0 1))'

setup: check-sbcl check-debian-cl quicklisp fiveam registry hyperspec
	@echo "Setup complete."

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

registry: $(REGISTRY_CONF)

$(REGISTRY_CONF):
	@mkdir -p $(REGISTRY_DIR)
	@echo '(:tree "$(CURDIR)/")' > $@
	@echo "Wrote $@"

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
	[ -f $(REGISTRY_CONF) ] && ok registry $(REGISTRY_CONF) || bad registry "make registry"; \
	[ -f $(HS_INDEX) ] && ok hyperspec /usr/share/doc/hyperspec/ || bad hyperspec "make hyperspec"; \
	$(MAKE) --no-print-directory check-debian-cl >/dev/null 2>&1 && ok debian-cl "no conflicting cl-* packages" || bad debian-cl "run: make check-debian-cl"
