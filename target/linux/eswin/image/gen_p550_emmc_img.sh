#!/bin/sh
# Package OpenWrt boot add-on + rootfs for a non-destructive P550 install.
# RockOS on eMMC p1 (boot) and p3 (root) is preserved; OpenWrt uses
# /openwrt/* on p1 and eMMC p4 (userdata) as its root.
#
# Usage: ./gen_p550_emmc_img.sh <boot.tar.gz> <rootfs.ext4> [outdir]
set -e

BOOT_TGZ="$1"
ROOTFS="$2"
OUTDIR="${3:-.}"

[ -f "$BOOT_TGZ" ] || { echo "missing $BOOT_TGZ" >&2; exit 1; }
[ -f "$ROOTFS" ] || { echo "missing $ROOTFS" >&2; exit 1; }
mkdir -p "$OUTDIR"

TMPDIR=$(mktemp -d)
trap 'rm -rf "$TMPDIR"' EXIT
tar -xzf "$BOOT_TGZ" -C "$TMPDIR"
cp -f "$ROOTFS" "$TMPDIR/rootfs.ext4"

tar -czf "$OUTDIR/p550-openwrt-bundle.tar.gz" -C "$TMPDIR" .
echo "Generated $OUTDIR/p550-openwrt-bundle.tar.gz"
echo
echo "Board-side install (run from a Linux shell on the board):"
echo "  mount /dev/mmcblk0p1 /mnt/boot"
echo "  tar -xzf p550-openwrt-bundle.tar.gz -C /mnt/boot"
echo "  cat /mnt/boot/openwrt/extlinux.conf >> /mnt/boot/extlinux/extlinux.conf"
echo "  dd if=/mnt/boot/rootfs.ext4 of=/dev/mmcblk0p4 bs=1M status=progress"
echo "  sync; reboot"
