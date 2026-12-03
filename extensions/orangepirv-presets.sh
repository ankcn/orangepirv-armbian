# @description Preseeds Armbian's first-login wizard for the Orange Pi RV from a local file,
# userpatches/orangepirv-presets.conf (not tracked by git, see orangepirv-presets.conf.example).
# Writes /root/.not_logged_in_yet (user, passwords, Wi-Fi, locale, timezone, shell), optionally the hostname
# and authorized SSH keys. Without the presets file nothing changes. SECURITY: the values sit in plain
# text in the image until the first login (the wizard then deletes the file); Wi-Fi key stays in the
# NetworkManager/netplan config.

function post_family_tweaks__orangepirv_presets() {
	local conf="${USERPATCHES_PATH}/orangepirv-presets.conf"
	if [[ ! -f "${conf}" ]]; then
		display_alert "orangepirv presets" "no ${conf##*/}, first login stays interactive" "info"
		return 0
	fi
	display_alert "orangepirv presets" "applying ${conf##*/}" "info"

	# read the file in a subshell so that its variables cannot leak into the build
	local out
	out="$(
		set -e
		ORPI_USER_NAME="" ORPI_USER_PASSWORD="" ORPI_USER_REALNAME="" ORPI_ROOT_PASSWORD=""
		ORPI_USER_SHELL="bash" ORPI_LOCALE="en_US.UTF-8" ORPI_TIMEZONE="Etc/UTC" ORPI_HOSTNAME=""
		ORPI_WIFI_SSID="" ORPI_WIFI_KEY="" ORPI_WIFI_COUNTRY="" ORPI_ETHERNET="1"
		ORPI_STATIC_IP="" ORPI_STATIC_MASK="" ORPI_STATIC_GATEWAY="" ORPI_STATIC_DNS=""
		ORPI_SSH_KEYS_FILE=""
		# shellcheck disable=SC1090
		source "${conf}"
		# the wizard asks interactively for anything empty, which would block a headless first login
		local v
		for v in ORPI_USER_NAME ORPI_USER_PASSWORD ORPI_ROOT_PASSWORD; do
			[[ -n "${!v}" ]] || { echo "orangepirv-presets.conf: ${v} is empty" >&2; exit 1; }
		done
		q() { printf '%s=%q\n' "$1" "$2"; }
		echo "PRESET_NET_CHANGE_DEFAULTS=1"
		echo "PRESET_NET_ETHERNET_ENABLED=${ORPI_ETHERNET}"
		if [[ -n "${ORPI_WIFI_SSID}" ]]; then
			echo "PRESET_NET_WIFI_ENABLED=1"
			q PRESET_NET_WIFI_SSID "${ORPI_WIFI_SSID}"
			q PRESET_NET_WIFI_KEY "${ORPI_WIFI_KEY}"
			[[ -n "${ORPI_WIFI_COUNTRY}" ]] && q PRESET_NET_WIFI_COUNTRYCODE "${ORPI_WIFI_COUNTRY}"
		else
			echo "PRESET_NET_WIFI_ENABLED=0"
		fi
		if [[ -n "${ORPI_STATIC_IP}" ]]; then
			echo "PRESET_NET_USE_STATIC=1"
			q PRESET_NET_STATIC_IP "${ORPI_STATIC_IP}"
			q PRESET_NET_STATIC_MASK "${ORPI_STATIC_MASK:-255.255.255.0}"
			q PRESET_NET_STATIC_GATEWAY "${ORPI_STATIC_GATEWAY}"
			q PRESET_NET_STATIC_DNS "${ORPI_STATIC_DNS}"
		fi
		q PRESET_USER_SHELL "${ORPI_USER_SHELL}"
		echo "PRESET_CONNECT_WIRELESS=n"
		echo "SET_LANG_BASED_ON_LOCATION=n"
		q PRESET_LOCALE "${ORPI_LOCALE}"
		q PRESET_TIMEZONE "${ORPI_TIMEZONE}"
		q PRESET_ROOT_PASSWORD "${ORPI_ROOT_PASSWORD}"
		q PRESET_USER_NAME "${ORPI_USER_NAME}"
		q PRESET_USER_PASSWORD "${ORPI_USER_PASSWORD}"
		q PRESET_DEFAULT_REALNAME "${ORPI_USER_REALNAME:-${ORPI_USER_NAME}}"
		# extras for the second stage, not for .not_logged_in_yet
		echo "#HOSTNAME=${ORPI_HOSTNAME}"
		echo "#KEYS=${ORPI_SSH_KEYS_FILE}"
	)" || exit_with_error "orangepirv-presets.conf: unreadable or incomplete (see message above)"

	grep -v '^#' <<< "${out}" > "${SDCARD}/root/.not_logged_in_yet"
	chmod 600 "${SDCARD}/root/.not_logged_in_yet"

	local hostname keys
	hostname="$(sed -n 's/^#HOSTNAME=//p' <<< "${out}")"
	keys="$(sed -n 's/^#KEYS=//p' <<< "${out}")"

	if [[ -n "${hostname}" ]]; then
		[[ "${hostname}" =~ ^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$ ]] || exit_with_error "orangepirv-presets.conf: bad ORPI_HOSTNAME '${hostname}'"
		echo "${hostname}" > "${SDCARD}/etc/hostname"
		if grep -q '^127\.0\.1\.1' "${SDCARD}/etc/hosts"; then
			sed -i "s/^127\.0\.1\.1.*/127.0.1.1 ${hostname}/" "${SDCARD}/etc/hosts"
		else
			echo "127.0.1.1 ${hostname}" >> "${SDCARD}/etc/hosts"
		fi
	fi

	if [[ -n "${keys}" ]]; then
		# relative paths are taken from userpatches/
		[[ "${keys}" == /* ]] || keys="${USERPATCHES_PATH}/${keys}"
		[[ -f "${keys}" ]] || exit_with_error "orangepirv-presets.conf: ORPI_SSH_KEYS_FILE not found: ${keys}"
		# root now; the preset user gets the same keys through /etc/skel (copied when the user is created)
		local d
		for d in "${SDCARD}/root/.ssh" "${SDCARD}/etc/skel/.ssh"; do
			mkdir -p "${d}"
			chmod 700 "${d}"
			install -m 600 "${keys}" "${d}/authorized_keys"
		done
	fi
}
