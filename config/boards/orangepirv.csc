# Xunlong Orange Pi RV: StarFive JH7110 (4x SiFive U74), GbE (YT8531), HDMI, 4x USB (VL805), M.2 M-key, AP6256 Wi-Fi
BOARD_NAME="Orange Pi RV"
BOARD_VENDOR="xunlong"
BOARDFAMILY="starfive2"
INTRODUCED="2025"

# Mainline kernel only: the newest linux-X.Y.y stable series (see config/sources/families/starfive2.conf)
KERNEL_TARGET="current"
KERNEL_TEST_TARGET="current"

# U-Boot lives in the on-board SPI NOR (factory firmware); Armbian neither builds nor writes it.
# One manual step per board is needed, see userpatches/README-orangepirv.md (U-Boot environment).
BOOTCONFIG="none"

# The DTB is named explicitly: the boot script loads /boot/dtb/${fdtfile}, fdtfile= comes from
# armbianEnv.txt, where the build framework writes BOOT_FDT_FILE.
BOOT_FDT_FILE="starfive/jh7110-orangepi-rv.dtb"

# boot.scr instead of extlinux: the script fixes /memory of the DTB (the mainline DTS says 4 GiB,
# the board may have 2) and disables the unused ISP/VOUT clock controllers (power domains).
BOOTSCRIPT="boot-orangepirv.cmd:boot.cmd"
BOOTENV_FILE="orangepirv.txt"

# Serial console only: the mainline kernel has no driver for the JH7110 display controller and U-Boot
# stops the display before the kernel starts (checked on the board: HDMI stays blank).
DEFAULT_CONSOLE="serial"
HAS_VIDEO_OUTPUT="no"

# First-run presets (user, passwords, Wi-Fi, locale, SSH keys) from the local, untracked
# userpatches/orangepirv-presets.conf; without that file the image asks on first login as usual.
enable_extension "orangepirv-presets"

# Fail the build rather than produce an unbootable image.
function pre_umount_final_image__orangepirv_verify_boot() {
	declare boot="${MOUNT}/boot"

	[[ -f "${boot}/boot.scr" ]] || exit_with_error "boot.scr missing in image" "${boot}/boot.scr"
	[[ -f "${boot}/armbianEnv.txt" ]] || exit_with_error "armbianEnv.txt missing in image" "${boot}/armbianEnv.txt"
	if [[ -e "${boot}/extlinux/extlinux.conf" ]]; then
		# U-Boot's distro scan prefers extlinux over boot.scr, so the DTB fixups of boot.scr would be skipped
		exit_with_error "extlinux.conf must not exist, boot.scr is the only supported boot method" "${boot}/extlinux/extlinux.conf"
	fi

	grep -q "^rootdev=" "${boot}/armbianEnv.txt" || exit_with_error "armbianEnv.txt has no rootdev=" "${boot}/armbianEnv.txt"
	grep -qx "fdtfile=${BOOT_FDT_FILE}" "${boot}/armbianEnv.txt" || exit_with_error "armbianEnv.txt has no fdtfile=${BOOT_FDT_FILE}" "${boot}/armbianEnv.txt"
	grep -q "fdt memory" "${boot}/boot.cmd" || exit_with_error "boot.cmd lost its memory fixup" "${boot}/boot.cmd"
	grep -q "fdt set /soc/clock-controller@295c0000 status" "${boot}/boot.cmd" || exit_with_error "boot.cmd lost its ISP/VOUT fixup" "${boot}/boot.cmd"

	# /boot/dtb is a symlink to dtb-<kernel version>: test the exact path boot.scr loads (find would not follow it)
	if [[ ! -e "${boot}/dtb/${BOOT_FDT_FILE}" ]]; then
		display_alert "Contents of ${boot}" "$(ls -la "${boot}" "${boot}/dtb/" 2>&1 | head -40)" "err"
		exit_with_error "DTB not found in image" "/boot/dtb/${BOOT_FDT_FILE} (is it in this kernel's arch/riscv/boot/dts?)"
	fi

	display_alert "U-Boot will load" "dtb/${BOOT_FDT_FILE} via boot.scr" "info"
}
