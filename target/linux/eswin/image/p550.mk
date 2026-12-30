# SPDX-License-Identifier: GPL-2.0-only

define Device/hifive_premier_p550
  DEVICE_VENDOR := SiFive
  DEVICE_MODEL := HiFive Premier P550
  DEVICE_DTS_DIR := ../dts
  DEVICE_DTS := eic7700-hifive-premier-p550
  KERNEL_NAME := Image
  KERNEL := kernel-bin
  IMAGES := boot.tar.gz rootfs.ext4
  IMAGE/boot.tar.gz := extlinux-conf | p550-boot | p550-archive
  IMAGE/rootfs.ext4 := rootfs-copy
endef

TARGET_DEVICES += hifive_premier_p550
