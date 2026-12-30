#!/usr/bin/env bash
# One-shot, repeatable OpenWrt build for SiFive HiFive Premier P550 (ESWIN EIC7700).
# Based on upstream openwrt/openwrt (openwrt-24.10) + target/linux/eswin.
#
# Layouts supported:
#   1. Script at the root of this repository (the OpenWrt tree itself):
#        git clone -b openwrt-p550 git@github.com:DC-DeepComputing/eswin-openwrt.git
#        cd eswin-openwrt && bash build_p550.sh
#      -> OW=<repo>, BSP=<repo>/bsp-src, DL=<repo>/dl (both git-ignored)
#   2. Legacy workspace layout:
#        <work>/build_p550.sh, <work>/openwrt, <work>/dl, <work>/bsp-src
#      -> OW=<work>/openwrt, BSP=<work>/bsp-src, DL=<work>/dl
#   Overridable with ESWIN_BSP=... / ESWIN_DL=...
#
# The ESWIN vendor kernel (EIC7X-2025.12, 6.6.115) is not stored in this
# repository. On first run the script downloads the tag archive straight from
# its original location,
#   https://github.com/eswincomputing/linux-stable/archive/refs/tags/EIC7X-2025.12.tar.gz
# verifies its sha256 and extracts it to dl/ + bsp-src/linux-eswin. If the
# download is unavailable it falls back to cloning the tag over git.
# A pre-downloaded tarball placed at dl/linux-eswin-EIC7X-2025.12.tar.gz is
# used as-is (offline builds).
#
# Safe to re-run: kernel edits are idempotent, .config is regenerated each run.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -f "$SCRIPT_DIR/scripts/feeds" ] && [ -d "$SCRIPT_DIR/target/linux/eswin" ]; then
  # Running from the repository root.
  OW="$SCRIPT_DIR"
  WORK="$OW"
else
  # Legacy workspace layout.
  WORK="$SCRIPT_DIR"
  OW="$WORK/openwrt"
fi
BSP="${ESWIN_BSP:-$WORK/bsp-src}"
KERNEL="$BSP/linux-eswin"
DL="${ESWIN_DL:-$WORK/dl}"
TGZ="$DL/linux-eswin-EIC7X-2025.12.tar.gz"
KERNEL_TAG="EIC7X-2025.12"
KERNEL_URL="${ESWIN_KERNEL_URL:-https://github.com/eswincomputing/linux-stable/archive/refs/tags/${KERNEL_TAG}.tar.gz}"
KERNEL_SHA256="9a254467218c719bf525b6a75456aac4f1099007b5ce0e53ed38c3f2c7de08a3"
TGT="$OW/target/linux/eswin"

echo "==> [1/6] Preparing ESWIN vendor kernel tree"
if [ ! -f "$KERNEL/Makefile" ]; then
  if [ ! -f "$TGZ" ]; then
    echo "    downloading $KERNEL_URL"
    mkdir -p "$DL"
    if command -v curl >/dev/null 2>&1 && \
       curl -fL --retry 3 --retry-delay 3 --connect-timeout 20 -o "$TGZ.tmp" "$KERNEL_URL"; then
      if command -v sha256sum >/dev/null 2>&1; then
        got="$(sha256sum "$TGZ.tmp" | awk '{print $1}')"
        if [ "$got" = "$KERNEL_SHA256" ]; then
          echo "    sha256 OK: $got"
        else
          echo "    WARNING: sha256 $got differs from recorded $KERNEL_SHA256" >&2
          echo "             (upstream archive may have been regenerated; continuing)" >&2
        fi
      fi
      mv "$TGZ.tmp" "$TGZ"
    else
      rm -f "$TGZ.tmp"
      echo "    download failed; falling back to git clone of tag $KERNEL_TAG" >&2
    fi
  fi
  if [ -f "$TGZ" ]; then
    echo "    extracting $TGZ"
    mkdir -p "$BSP"
    tar -xzf "$TGZ" -C "$BSP"
    if [ -d "$BSP/linux-stable-EIC7X-2025.12" ]; then
      mv "$BSP/linux-stable-EIC7X-2025.12" "$KERNEL"
    elif [ -d "$BSP/linux-stable" ]; then
      mv "$BSP/linux-stable" "$KERNEL"
    fi
  else
    echo "    cloning $KERNEL_TAG"
    git clone --depth=1 -b "$KERNEL_TAG" \
      https://github.com/eswincomputing/linux-stable.git "$KERNEL"
  fi
fi
[ -f "$KERNEL/Makefile" ] || { echo "kernel tree missing" >&2; exit 1; }
echo "    kernel: $(head -5 "$KERNEL/Makefile" | tr '\n' ' ')"

# Vendor 6.6.115 has an unused variable in eic7700_sata_phy_exit() that fails
# under -Werror=unused-variable; remove it (idempotent).
SATA_PHY="$KERNEL/drivers/phy/eswin/phy-eic7700-sata.c"
python3 - "$SATA_PHY" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
old = "static int eic7700_sata_phy_exit(struct phy *phy)\n{\n\tstruct eic7700_sata_phy *sata_phy = phy_get_drvdata(phy);\n\tint ret;\n\tu32 val;"
if old in s:
    open(p, "w", encoding="utf-8", newline="\n").write(s.replace(old, old.replace("\n\tint ret;", ""), 1))
PY

# Vendor eswin-lpcpu.c uses enable_irq_wake() without including <linux/interrupt.h>
LPCPU="$KERNEL/drivers/soc/eswin/eswin-lpcpu.c"
if ! grep -q '^#include <linux/interrupt.h>' "$LPCPU"; then
  sed -i 's|^#include <linux/iommu.h>|#include <linux/iommu.h>\n#include <linux/interrupt.h>|' "$LPCPU"
fi

# OpenWrt generic hack 261-lib-arc4-unhide is not applied to the external
# ESWIN kernel tree; make CRYPTO_LIB_ARC4 selectable so the OpenWrt config's
# CONFIG_CRYPTO_LIB_ARC4=y sticks and backports mac80211 does not depend on a
# libarc4.ko module.
ARC4K="$KERNEL/lib/crypto/Kconfig"
python3 - "$ARC4K" <<'ARCPY'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
old = "config CRYPTO_LIB_ARC4\n\ttristate\n"
new = "config CRYPTO_LIB_ARC4\n\ttristate \"ARC4 cipher library\"\n"
if old in s:
    open(p, "w", encoding="utf-8", newline="\n").write(s.replace(old, new, 1))
ARCPY

# ESWIN family drops SWIOTLB (arch/riscv/Kconfig), but the 32-bit DMA mask of
# MT7916 then fails on buffers above 4GiB (DMA addr ... overflow). Re-enable it.
sed -i 's/select SWIOTLB if MMU && !ARCH_ESWIN_EIC770X_SOC_FAMILY/select SWIOTLB if MMU/' \
  "$KERNEL/arch/riscv/Kconfig"

echo "==> [2/6] Updating OpenWrt feeds (first run only)"
if [ ! -d "$OW/feeds/luci" ]; then
  ( cd "$OW" && ./scripts/feeds update -a && ./scripts/feeds install -a )
else
  echo "    feeds already present"
fi

echo "==> [3/6] Installing DTS + vendor defconfig"
cp -f "$KERNEL"/arch/riscv/boot/dts/eswin/*.dts "$TGT/dts/"
cp -f "$KERNEL"/arch/riscv/boot/dts/eswin/*.dtsi "$TGT/dts/"
sed -i 's/\r$//' "$TGT/dts/"*.dts "$TGT/dts/"*.dtsi
DEFCONFIG="$KERNEL/arch/riscv/configs/eic7700_pm_defconfig"
if [ -f "$DEFCONFIG" ]; then
  echo "    defconfig: $(basename "$DEFCONFIG")"
  cp -f "$DEFCONFIG" "$TGT/p550/config-6.6"
  # OpenWrt lan uses br-lan; bridge.ko is not packaged when =m, so build it in
  sed -i 's/^CONFIG_BRIDGE=m$/CONFIG_BRIDGE=y/' "$TGT/p550/config-6.6"
  # Wireless: K1-style. Keep cfg80211/mac80211 as kernel modules (=m) so the
  # OpenWrt backports kmod stack (kmod-cfg80211/kmod-mac80211) is the only one;
  # with =y they would collide in modpost ("exported twice ... vmlinux").
  sed -i 's/^CONFIG_CFG80211=y$/CONFIG_CFG80211=m/; s/^CONFIG_MAC80211=y$/CONFIG_MAC80211=m/' \
    "$TGT/p550/config-6.6"
  cat >> "$TGT/p550/config-6.6" <<'EOF'

# OpenWrt rootfs / boot requirements (vendor defconfig has these as modules/unset)
CONFIG_SQUASHFS=y
CONFIG_OVERLAY_FS=y
CONFIG_EFI_PARTITION=y
CONFIG_MMC=y
CONFIG_MMC_BLOCK=y
CONFIG_BLK_DEV=y
CONFIG_DEVTMPFS=y
CONFIG_DEVTMPFS_MOUNT=y
# Vendor defconfig sets CONFIG_WERROR=y; OpenWrt gcc flags turn harmless
# vendor driver warnings into hard errors.
# CONFIG_WERROR is not set
# Vendor regulator drivers call devm_hwmon_device_register_with_info()
CONFIG_HWMON=y
# DWMAC_WIN2030 lives under "if STMMAC_PLATFORM" in stmmac/Kconfig
CONFIG_STMMAC_PLATFORM=y
# br-lan creation fails with NO_DEVICE when CONFIG_BRIDGE=m and bridge.ko is absent
CONFIG_BRIDGE=y
# USB host: vendor defconfig has CONFIG_USB=y but no CONFIG_USB_SUPPORT, so the
# generic config's "# CONFIG_USB_SUPPORT is not set" drops the whole USB subsystem.
CONFIG_USB_SUPPORT=y
CONFIG_USB=y
CONFIG_USB_XHCI_HCD=y
CONFIG_USB_DWC3=y
CONFIG_USB_DWC3_ESWIN=y
CONFIG_USB_ROLE_SWITCH=y
CONFIG_USB_STORAGE=y
CONFIG_USB_UAS=y
CONFIG_USB_HID=y
CONFIG_INPUT=y
CONFIG_INPUT_EVDEV=y
CONFIG_HID=y
CONFIG_HID_GENERIC=y
# Wireless: cfg80211/mac80211 are modules (sed above) and the in-kernel mt76
# driver stays off; OpenWrt backports' kmod-cfg80211, kmod-mac80211 and
# kmod-mt7915e own the MT7916 (PCI 14c3:7906). Modules load after the rootfs
# is mounted, so firmware/regdb come from the rootfs (kmod-mt7916-firmware +
# base-files/lib/firmware/eic7x), no EXTRA_FIRMWARE.
# CONFIG_WLAN_VENDOR_MEDIATEK is not set
# CONFIG_MT7915E is not set
CONFIG_RELAY=y
# 32-bit DMA mask devices (MT7916) need bounce buffers for >4GiB buffers
CONFIG_SWIOTLB=y
# Generic OpenWrt config builds libarc4 into the kernel; keep it builtin
# (needs the Kconfig prompt above on the external tree).
CONFIG_CRYPTO_LIB_ARC4=y
EOF
else
  echo "    WARNING: no eic7700_pm_defconfig found, keeping current config-6.6" >&2
fi
chmod +x "$TGT"/image/gen_p550_emmc_img.sh \
         "$TGT"/base-files/etc/board.d/02_network \
         "$TGT"/base-files/etc/uci-defaults/98-custom-init-env.sh \
         "$TGT"/base-files/etc/uci-defaults/99-eswin-wifi-defaults \
         "$TGT"/base-files/etc/hotplug.d/ieee80211/20-eswin-wifi-defaults

# Local package patch: mt76 2025.11.06 creates the RX page_pool without
# PP_FLAG_PAGE_FRAG, but the ESWIN 6.6.115 kernel (like other kernels < 6.12)
# still requires it for page_pool_alloc_frag(); otherwise it warns and returns
# NULL, leaving RX rings empty and breaking MT7916 MCU communication.
MTPATCH="$OW/package/kernel/mt76/patches/101-page-pool-set-PP_FLAG_PAGE_FRAG-on-older-kernels.patch"
if [ ! -f "$MTPATCH" ]; then
cat > "$MTPATCH" <<'PATCH'
From: OpenWrt P550 port <openwrt@localhost>
Subject: wifi: mt76: set PP_FLAG_PAGE_FRAG for kernels that still require it

mt76 2025.11.06 creates the RX page_pool with flags = 0 and then allocates
buffers with page_pool_alloc_frag().  Kernels >= 6.12 dropped the requirement
for PP_FLAG_PAGE_FRAG when using the frag helpers, but older kernels (such as
the ESWIN 6.6.115 vendor kernel) still warn and return NULL unless the flag
is set, which leaves the RX rings empty and breaks MCU communication.

Set PP_FLAG_PAGE_FRAG when the flag is defined so the driver works on both
old and new kernels.

---
--- a/mac80211.c
+++ b/mac80211.c
@@ -615,7 +615,11 @@
 {
 	struct page_pool_params pp_params = {
 		.order = 0,
+#ifdef PP_FLAG_PAGE_FRAG
+		.flags = PP_FLAG_PAGE_FRAG,
+#else
 		.flags = 0,
+#endif
 		.nid = NUMA_NO_NODE,
 		.dev = dev->dma_dev,
 	};
PATCH
fi

echo "==> [4/6] Writing .config for eswin/p550"
cat > "$OW/.config" <<EOF
CONFIG_TARGET_eswin=y
CONFIG_TARGET_eswin_p550=y
CONFIG_TARGET_eswin_p550_DEVICE_hifive_premier_p550=y
CONFIG_EXTERNAL_KERNEL_TREE="$KERNEL"
CONFIG_KERNEL_GIT_CLONE_URI=""
CONFIG_TARGET_ROOTFS_EXT4FS=y
# Web management UI (LuCI + uhttpd)
CONFIG_PACKAGE_luci=y
CONFIG_PACKAGE_luci-light=y
CONFIG_PACKAGE_luci-base=y
CONFIG_PACKAGE_luci-mod-admin-full=y
CONFIG_PACKAGE_luci-mod-network=y
CONFIG_PACKAGE_luci-mod-status=y
CONFIG_PACKAGE_luci-mod-system=y
CONFIG_PACKAGE_luci-i18n-base-zh-cn=y
CONFIG_PACKAGE_luci-i18n-firewall-zh-cn=y
CONFIG_PACKAGE_uhttpd=y
CONFIG_PACKAGE_uhttpd-mod-ubus=y
# Wireless: MT7916 (PCI 14c3:7906) on the PCIe slot.
# Kernel builds cfg80211/mac80211 as modules (=m) with in-kernel mt76 disabled,
# so the OpenWrt backports kmod stack provides the whole wireless stack.
CONFIG_PACKAGE_kmod-cfg80211=y
CONFIG_PACKAGE_kmod-mac80211=y
CONFIG_PACKAGE_kmod-mt7915e=y
CONFIG_PACKAGE_kmod-mt7916-firmware=y
CONFIG_DRIVER_11AC_SUPPORT=y
CONFIG_DRIVER_11AX_SUPPORT=y
CONFIG_PACKAGE_wifi-scripts=y
CONFIG_PACKAGE_wireless-regdb=y
CONFIG_PACKAGE_hostapd-basic-mbedtls=y
CONFIG_PACKAGE_hostapd-common=y
CONFIG_PACKAGE_hostapd-utils=y
CONFIG_PACKAGE_iw=y
CONFIG_PACKAGE_iwinfo=y
EOF
cd "$OW"
make defconfig
# defconfig may reset external kernel tree; enforce it explicitly
sed -i "s|^CONFIG_EXTERNAL_KERNEL_TREE=.*|CONFIG_EXTERNAL_KERNEL_TREE=\"$KERNEL\"|" .config
sed -i 's|^CONFIG_KERNEL_GIT_CLONE_URI=.*|CONFIG_KERNEL_GIT_CLONE_URI=""|' .config
sed -i 's|^CONFIG_KERNEL_WERROR=y|# CONFIG_KERNEL_WERROR is not set|' .config
# PPPoA plugin in ppp-2.4.9 fails on RISC-V (missing asm/rwonce.h); leave PPP off.
sed -i 's|^CONFIG_PACKAGE_ppp=y|# CONFIG_PACKAGE_ppp is not set|' .config
sed -i 's|^CONFIG_PACKAGE_ppp-mod-pppoe=y|# CONFIG_PACKAGE_ppp-mod-pppoe is not set|' .config

echo "==> [5/6] Building (make -j$(nproc))"
make -j"$(nproc)"

echo "==> [6/6] Artifacts"
ls -lh "$OW"/bin/targets/eswin/p550/ || true
echo "Done."
