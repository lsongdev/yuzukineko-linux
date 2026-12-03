SHELL := /bin/sh

OUT ?= $(CURDIR)/dist
JOBS ?= 8

.PHONY: all test verify
all:
	JOBS="$(JOBS)" sh ./build.sh "$(OUT)"

test:
	@set -e; for test in tests/*.sh; do sh "$$test"; done

verify:
	cd "$(OUT)" && sha256sum -c SHA256SUMS
