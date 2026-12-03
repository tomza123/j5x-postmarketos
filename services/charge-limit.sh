#!/bin/sh
# Keep battery charge <= CHARGE_LIMIT% (default 70) by stopping charging in SM5703.
# Kasutab regmap debugfs-i (CONFIG_REGMAP_ALLOW_WRITE_DEBUGFS=y).
LIMIT=${CHARGE_LIMIT:-70}
HYST=${CHARGE_HYST:-3}
CHG=/sys/class/power_supply/sm5703-charger
FG=/sys/class/power_supply/sm5703-fuel-gauge

find_reg() {
	for d in /sys/kernel/debug/regmap/*/; do
		[ -f "$d/name" ] || continue
		[ "$(cat "$d/name" 2>/dev/null)" = "sm5703" ] && { echo "$d/registers"; return 0; }
	done
	return 1
}

one() {
	REG=$(find_reg) || { echo "sm5703 regmap puudub" >&2; return 1; }
	[ -w "$REG" ] || { echo "regmap pole kirjutatav (config?)" >&2; return 1; }

	mode=$(awk '/^0c:/{print $2; exit}' "$REG" 2>/dev/null)
	[ -n "$mode" ] || return 1
	base=$((0x$mode & 0xf8))
	cur=$((0x$mode & 0x7))

	online=$(cat "$CHG/online" 2>/dev/null || echo 0)
	cap=$(cat "$FG/capacity" 2>/dev/null || echo 0)

	if [ "$online" = "1" ]; then
		if [ "$cap" -ge "$LIMIT" ] && [ "$cur" -ne 4 ]; then
			printf '0c %02x\n' $((base | 4)) > "$REG" && echo "charging STOPPED (${cap}% >= ${LIMIT}%)"
		elif [ "$cap" -le $((LIMIT - HYST)) ] && [ "$cur" -ne 5 ]; then
			printf '0c %02x\n' $((base | 5)) > "$REG" && echo "charging RESUMED (${cap}% <= $((LIMIT - HYST))%)"
		fi
	fi
}

if [ "$1" = "--loop" ]; then
	while :; do one; sleep 30; done
else
	one
fi
