# SPDX-License-Identifier: GPL-2.0-only
#
# OpenWrt target for ESWIN EIC7700 RISC-V SoCs (HiFive Premier P550).

include $(TOPDIR)/rules.mk

ARCH:=riscv64
BOARD:=eswin
BOARDNAME:=ESWIN EIC7700 RISC-V SoCs
FEATURES:=ext4 ramdisk rootfs-part squashfs
KERNELNAME:=Image dtbs
SUBTARGETS:=p550
KERNEL_PATCHVER:=6.6

# Full peripheral support (eMMC, eqos Ethernet, PCIe, USB, ...) requires the
# ESWIN linux-stable kernel tree. Tag EIC7X-2025.12 matches the
# 6.6.115-eic7x-2025.12 kernel currently running on the board:
#   git clone --depth=1 -b EIC7X-2025.12 \
#       https://github.com/eswincomputing/linux-stable.git $(TOPDIR)/../bsp-src/linux-eswin
# Without it, OpenWrt falls back to the generic 6.6 kernel (serial console only
# until the ESWIN driver patches are added to patches-6.6/).
ESWIN_KERNEL_TREE ?= $(TOPDIR)/../bsp-src/linux-eswin
ifeq ($(strip $(CONFIG_EXTERNAL_KERNEL_TREE)),)
  ifneq ($(wildcard $(ESWIN_KERNEL_TREE)/Makefile),)
    CONFIG_EXTERNAL_KERNEL_TREE:=$(ESWIN_KERNEL_TREE)
    CONFIG_KERNEL_GIT_CLONE_URI:=""
  endif
endif

include $(INCLUDE_DIR)/target.mk

DEFAULT_PACKAGES += e2fsprogs

define Target/Description
	Build firmware images for ESWIN EIC7700 boards (HiFive Premier P550)
endef

$(eval $(call BuildTarget))
