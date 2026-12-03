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

.PHONY: sd-experiment
sd-experiment:
	@test -n "$(KERNEL_SRC)" -a -n "$(KERNEL_OUT)" || { echo 'Set KERNEL_SRC and KERNEL_OUT.' >&2; exit 2; }
	sh ./scripts/build-sd-experiment.sh "$(KERNEL_SRC)" "$(KERNEL_OUT)" "$(OUT)/sd-experiment"
