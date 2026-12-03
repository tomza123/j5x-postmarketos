#!/bin/sh
# Screen blanking and auto-shutdown on inactivity (without suspend).
# Seaded: /etc/idle-monitor.conf
[ -f /etc/idle-monitor.conf ] && . /etc/idle-monitor.conf
SCREEN_OFF_MIN=${SCREEN_OFF_MIN:-2}
SHUTDOWN_MIN=${SHUTDOWN_MIN:-10}
SSHD_BLOCKS=${SSHD_BLOCKS:-yes}
POLL=${POLL:-10}

CHG=/sys/class/power_supply/sm5703-charger
DPMS=/sys/class/drm/card0-DSI-1/dpms

dpms_set() {
	[ -w "$DPMS" ] || chmod 644 "$DPMS" 2>/dev/null
	echo "$1" > "$DPMS" 2>/dev/null
}

# Was there an event on any input device during the last POLL seconds?
input_activity() {
	for d in /dev/input/event*; do
		[ -e "$d" ] || continue
		timeout 1 dd if="$d" bs=16 count=1 of=/dev/null 2>/dev/null && return 0
	done
	return 1
}

sshd_sessions() { who 2>/dev/null | grep -c . ; }

idle=0
screen_off=0
dpms_set on

while :; do
	online=$(cat "$CHG/online" 2>/dev/null || echo 0)
	sessions=$(sshd_sessions)
	activity=0
	input_activity && activity=1

	if [ "$activity" = "1" ]; then
		idle=0
		[ "$screen_off" = "1" ] && { dpms_set on; screen_off=0; }
	else
		idle=$((idle + POLL))
	fi

	if [ "$screen_off" = "0" ] && [ $((idle/60)) -ge "$SCREEN_OFF_MIN" ]; then
		dpms_set off; screen_off=1
	fi

	block_ssh=0
	[ "$SSHD_BLOCKS" = "yes" ] && [ "$sessions" -gt 0 ] && block_ssh=1
	if [ $((idle/60)) -ge "$SHUTDOWN_MIN" ] && [ "$online" = "0" ] && [ "$block_ssh" = "0" ]; then
		logger -t idle-monitor "idle $((idle/60)) min, charger disconnected -> poweroff"
		sync
		systemctl poweroff
		exit 0
	fi
	sleep "$POLL"
done
