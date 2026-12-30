# SPDX-License-Identifier: GPL-2.0-only
#
# HiFive Premier P550 boots through vendor U-Boot 2024.01 + extlinux on
# eMMC partition 1 (ext4, 512MiB). We produce a boot.tar.gz containing
# Image, dtb and extlinux/extlinux.conf plus OpenWrt's rootfs.ext4.
# Nothing is written to the eMMC by the build system itself.

include $(TOPDIR)/rules.mk
include $(INCLUDE_DIR)/image.mk

KERNEL_LOADADDR:=0x84000000

EXTLINUX_TEMPLATE:=$(TOPDIR)/target/linux/$(BOARD)/image/extlinux.conf.template

define Build/extlinux-conf
	cp $(EXTLINUX_TEMPLATE) $@.extlinux
endef

define Build/p550-boot
	rm -rf $@.boot
	mkdir -p $@.boot/openwrt
	cp $(IMAGE_KERNEL) $@.boot/openwrt/Image
	cp $(KDIR)/image-$(DEVICE_DTS).dtb $@.boot/openwrt/eic7700-hifive-premier-p550.dtb
	cp $@.extlinux $@.boot/openwrt/extlinux.conf
endef

define Build/p550-archive
	tar -czf $@ -C $@.boot .
endef

define Build/rootfs-copy
	cp -f $(IMAGE_ROOTFS) $@
endef

define Device/Default
  PROFILES := Default
  KERNEL_NAME := Image
  KERNEL := kernel-bin
  IMAGES := boot.tar.gz rootfs.ext4
  IMAGE/boot.tar.gz := extlinux-conf | p550-boot | p550-archive
  IMAGE/rootfs.ext4 := rootfs-copy
endef

include p550.mk

$(eval $(call BuildImage))
