#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 VIKINGYFY

FEEDS_PATH="./feeds"
PACKAGE_PATH="./package"

#修补命令统一入口：FIX <名称> <守卫目录> <命令...>
#守卫目录不存在时直接跳过，保证在 bash -e 下不中断
FIX() {
	local NAME=$1
	local GUARD=$2
	shift 2

	[ -d "$GUARD" ] || [ -f "$GUARD" ] || return 0

	echo " "
	if "$@"; then
		echo "$NAME has been fixed!"
	else
		echo "$NAME fix failed; continuing!"
	fi
}

#关闭GnuTLS的TPM2自动探测，避免引入未声明的TSS2依赖
GNUTLS_FILE="$FEEDS_PATH/packages/libs/gnutls/Makefile"
FIX "gnutls" "$GNUTLS_FILE" sed -i '/package.mk/a CONFIGURE_ARGS += --without-tpm2' "$GNUTLS_FILE"

#禁用WFO固件跳转表，避免生成Taroko指令校验拒绝的间接跳转
WFO_FILE="$FEEDS_PATH/rtl9617c/rtl9617c-wfo/firmware/Makefile"
FIX "rtl9617c-wfo" "$WFO_FILE" sed -i '/-fno-jump-tables/!s/-fno-unroll-loops/& -fno-jump-tables/' "$WFO_FILE"

# ZWRT 两个平台使用独立的内核补丁目录。
MT76_DIR="$PACKAGE_PATH/kernel/mt76"
MT76_VERSION=d51a5f8f10cf69823c7a7711f8b856d868edade4
case "${WRT_SOURCE:-}/${WRT_TARGET:-}/${WRT_SUBTARGET:-}" in
	fxfall/ZWRT/zx279131/generic)
		# T60G 的升级内核也嵌入设备专属 initrd，打包前须等它生成。
		T60G_MK=target/linux/zx279131/image/boards/ruijie_t60g.mk
		if [[ -f $T60G_MK ]] && grep -Eq '^[[:space:]]*KERNEL[[:space:]]*:?=.*with-initrd' "$T60G_MK" &&
			! grep -Fq 'ruijie_t60g-initramfs-images' "$T60G_MK"; then
			cat >> "$T60G_MK" <<-'EOF' || exit 1

			ifneq ($(and $(TARGET_PER_DEVICE_ROOTFS),$(CONFIG_TARGET_ROOTFS_INITRAMFS)),)
			$(KDIR)/ruijie_t60g.itb: | ruijie_t60g-initramfs-images
			endif
			EOF
		fi
		# 复用 zte 的 Kconfig 修复以生成 snd-compress.ko。
		SOUND_PATCH=574-sound-allow-selecting-core-modules.patch
		PATCH_DIR=target/linux/zx279131/patches-7.3
		if [[ -d $PATCH_DIR && ! -e $PATCH_DIR/$SOUND_PATCH ]]; then
			cp "target/linux/zte/patches-7.3/$SOUND_PATCH" "$PATCH_DIR/" || exit 1
		fi
		# 未启用 WED 时，补齐 mt76 补丁 240 引用的两个直发接口。
		MT76_PATCH=318-mt76-provide-direct-tx-stubs-without-wed.patch
		if [[ ! -e $MT76_DIR/patches/$MT76_PATCH && -f $MT76_DIR/patches/240-wed-direct-wfdma-host-txfree-and-wifi7-mlo.patch ]] &&
			grep -Fxq "PKG_SOURCE_VERSION:=$MT76_VERSION" "$MT76_DIR/Makefile"; then
			cp "$GITHUB_WORKSPACE/Scripts/patches/$MT76_PATCH" "$MT76_DIR/patches/" || exit 1
		fi
		;;
	fxfall/ZWRT/zte/zx279133)
		# 仅取 fxfall/ZWRT#807 的 MT7996 兼容补丁，固定提交并校验内容。
		MT76_PATCH=317-mt7996-match-mac80211-backports-6.18-and-wed.patch
		if [[ ! -e $MT76_DIR/patches/$MT76_PATCH ]] &&
			grep -Fxq "PKG_SOURCE_VERSION:=$MT76_VERSION" "$MT76_DIR/Makefile" &&
			grep -Fxq 'PKG_VERSION:=6.18.67' "$PACKAGE_PATH/kernel/mac80211/Makefile"; then
			ZWRT_COMMIT=f81344cfb14e902f8654286afd4e3af6575e00ce
			PATCH_SHA256=8325c5bbd93359ccf21ae304eea18a60610b8bd687a382391c03fd846c534a4f
			curl -fsSL --retry 3 "https://raw.githubusercontent.com/fxfall/ZWRT/$ZWRT_COMMIT/package/kernel/mt76/patches/$MT76_PATCH" \
				-o "$MT76_DIR/$MT76_PATCH" || exit 1
			echo "$PATCH_SHA256  $MT76_DIR/$MT76_PATCH" | sha256sum -c - || exit 1
			mv "$MT76_DIR/$MT76_PATCH" "$MT76_DIR/patches/" || exit 1
		fi
		;;
esac

#修改argon主题字体和颜色
ARGON_FILE="$PACKAGE_PATH/luci-theme-argon/luci-app-argon-config/root/etc/config/argon"
FIX "theme-argon" "$ARGON_FILE" sed -i "s/primary '.*'/primary '#31a1a1'/g; s/'0.2'/'0.5'/g; s/'none'/'bing'/g; s/'600'/'normal'/g" "$ARGON_FILE"

#修改aurora菜单式样
AURORA_PATH="$PACKAGE_PATH/luci-app-aurora-config/root/usr/share/aurora"
FIX "theme-aurora" "$AURORA_PATH" find "$AURORA_PATH" -type f -name '*.template' -exec sed -i \
	"s/nav_type '.*'/nav_type 'dropdown'/g; s/struct_radius_base '.*'/struct_radius_base '0.125rem'/g" {} +

#修改natmapt菜单位置
NATMAPT_FILE="$PACKAGE_PATH/luci-app-natmapt/root/usr/share/luci/menu.d/luci-app-natmap.json"
FIX "natmapt" "$NATMAPT_FILE" sed -i "s/network/services/g" "$NATMAPT_FILE"
