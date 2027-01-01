#!/bin/bash
# SPDX-License-Identifier: MIT

set -euo pipefail
export LC_ALL=C

# Only ccache rolls forward across source commits.
echo "ccache_prefix=ccache-$WRT_CACHE_PREFIX" >> "$GITHUB_OUTPUT"
echo "ccache_key=ccache-$WRT_CACHE_PREFIX-$WRT_HASH" >> "$GITHUB_OUTPUT"

cache_inputs() {
	tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner -cf - -- "$@" | sha256sum | cut -d' ' -f1
}

# Use the options referenced by these recipes plus settings inherited from rules.mk.
build_key() {
	local name=$1 extra=$2 files digest
	shift 2
	files=$(cache_inputs "$@")
	digest=$({
		echo "${ImageOS:-linux} $(uname -m) $files"
		grep -rhoE --include=Makefile --include='*.mk' 'CONFIG_[[:alnum:]_-]+' "$@" |
			awk -F= -v extra="^CONFIG_($extra)" '
				NR == FNR { used[$1] = 1; next }
				$1 in used || $1 ~ extra
			' - .config | sort
	} | sha256sum)
	echo "${name}_key=$name-$WRT_CACHE_PREFIX-${digest%% *}" >> "$GITHUB_OUTPUT"
}

# CONFIG_LINUX_x_y tracks the series used for kernel headers.
build_key toolchain 'ARCH$|CPU_|TARGET_SUFFIX$|EXTRA_OPTIMIZATION$|LINUX_[0-9]|LIBC$|DEBUG$' \
	toolchain include/toolchain-build.mk include/hardening.mk

tools=(tools include/host-build.mk)
if grep -Fxq 'CONFIG_USE_RUST_TOOLCHAIN=y' .config; then
	tools+=(include/rust-values.mk include/rust-host-build.mk)
fi
build_key tools 'HOST_|OPTIMIZE_HOST_TOOLS|BPF_TOOLCHAIN|RUST_' "${tools[@]}"

# OpenWrt hashes recipe mtimes into .prepared. Normalize them after hashing the contents.
recipes=(feeds/packages/lang/golang feeds/packages/lang/perl)
if [[ -d ${recipes[0]} && -d ${recipes[1]} ]]; then
	build_key host 'HOST_|OPTIMIZE_HOST_TOOLS|CCACHE|BUILD_SUFFIX' include/host-build.mk "${recipes[@]}"
	find "${recipes[@]}" -type f -exec touch -d @946684800 {} +
fi

if grep -Fxq 'CONFIG_USE_RUST_PREBUILT=y' .config; then
	rust=$(cache_inputs tools/rust include/rust-values.mk package/libs/libstd-rust)
	echo "rust_key=rust-dist-$(uname -m)-$rust" >> "$GITHUB_OUTPUT"
fi
