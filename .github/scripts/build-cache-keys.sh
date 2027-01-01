#!/bin/bash
# SPDX-License-Identifier: MIT

set -euo pipefail
shopt -s inherit_errexit
export LC_ALL=C

# Hash the files after CI customizations, ignoring checkout timestamps and owners.
cache_inputs() {
	tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner -cf - -- "$@" | sha256sum | cut -d' ' -f1
}

host=$({
	uname -sm
	cat /etc/os-release
	gcc -dumpfullversion
	ldd --version
	llvm-config --version
} | sha256sum | cut -d' ' -f1)

# Only compatible builds may reuse the tools and toolchain completion stamps.
# Kernel headers also use generic patches and the selected platform's files.
toolchain=$({
	echo "$host"
	cache_inputs Makefile rules.mk Config.in config include tools toolchain \
		target/linux/generic "target/linux/$WRT_TARGET"
	git ls-tree HEAD -- scripts
	grep '^CONFIG_' .config | grep -Ev '^CONFIG_(PACKAGE_|DEFAULT_|TARGET_DEVICE_|GOLANG_)' | sort
} | sha256sum | cut -d' ' -f1)
scope="$WRT_CACHE_PREFIX-v2-$toolchain"
echo "restore_prefix=$scope-" >> "$GITHUB_OUTPUT"
echo "cache_key=$scope-$WRT_HASH" >> "$GITHUB_OUTPUT"

# OpenWrt's .prepared hash includes recipe mtimes. Keep them stable across
# checkouts, and invalidate the actual host build trees by recipe content.
recipes=(feeds/packages/lang/golang feeds/packages/lang/perl)
if [[ -d ${recipes[0]} && -d ${recipes[1]} ]]; then
	hostpkg=$({
		echo "$host"
		go version
		cache_inputs rules.mk include "${recipes[@]}"
		grep -E '^CONFIG_(GOLANG_|PERL_|HOST_|OPTIMIZE_HOST_TOOLS|AUTOREBUILD|AUTOREMOVE|CCACHE|BUILD_SUFFIX)' .config | sort
	} | sha256sum | cut -d' ' -f1)
	find "${recipes[@]}" -type f -exec touch -d @946684800 {} +
	echo "host_key=hostpkg-$WRT_CACHE_PREFIX-$hostpkg" >> "$GITHUB_OUTPUT"
fi

if grep -Fxq 'CONFIG_USE_RUST_PREBUILT=y' .config; then
	rust=$(cache_inputs tools/rust include/rust-values.mk package/libs/libstd-rust)
	echo "rust_key=rust-dist-$(uname -m)-$rust" >> "$GITHUB_OUTPUT"
fi
