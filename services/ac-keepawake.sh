#!/bin/sh
# When the charger is connected, block suspend (systemd-inhibit).
CHG=/sys/class/power_supply/sm5703-charger
INH_PID=
cleanup() { [ -n "$INH_PID" ] && kill "$INH_PID" 2>/dev/null; }
trap cleanup EXIT INT TERM

while :; do
	online=$(cat "$CHG/online" 2>/dev/null || echo 0)
	if [ "$online" = "1" ]; then
		if [ -z "$INH_PID" ] || ! kill -0 "$INH_PID" 2>/dev/null; then
			systemd-inhibit --what=sleep --who="ac-keepawake" \
				--why="Charger connected" --mode=block \
				sleep infinity &
			INH_PID=$!
			echo "charger connected -> suspend blocked"
		fi
	else
		if [ -n "$INH_PID" ]; then
			kill "$INH_PID" 2>/dev/null; INH_PID=
			echo "charger disconnected -> suspend allowed"
		fi
	fi
	sleep 10
done
