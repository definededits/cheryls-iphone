#!/bin/sh
# Run the on-device self-test in QEMU: boot a fresh copy of the image three
# times (see board/cheryls-iphone-qemu/rootfs-overlay/usr/sbin/cheryl-selftest)
# and fail if any check fails. Logs go to $O/selftest/.
set -u
TOP=$(cd "$(dirname "$0")/../.." && pwd)
O=${O:-$TOP/output-qemu}
LOGS=$O/selftest
mkdir -p "$LOGS"
DISK=$LOGS/disk.img
cp "$O/images/disk.img" "$DISK"

total_fail=0
for stage in 1 2 3; do
	echo "=== Stage $stage"
	DISK=$DISK APPEND="cheryl.selftest=$stage" QEMU_EXTRA="-no-reboot" \
		WEB_PORT=$((18080 + stage)) SSH_PORT=$((12220 + stage)) \
		timeout 900 "$TOP/scripts/qemu/run.sh" < /dev/null > "$LOGS/stage$stage.log" 2>&1
	grep -a -E '^(PASS|FAIL|INFO|== )' "$LOGS/stage$stage.log" | tr -d '\r'
	res=$(grep -a "SELFTEST STAGE $stage RESULT" "$LOGS/stage$stage.log" | tr -d '\r' | tail -n 1)
	if [ -z "$res" ]; then
		echo "Stage $stage did not finish, see $LOGS/stage$stage.log"
		total_fail=$((total_fail + 1))
		break
	fi
	echo "$res"
	f=$(echo "$res" | sed -n 's/.*fail=\([0-9]*\).*/\1/p')
	total_fail=$((total_fail + f))
done

if [ "$total_fail" -eq 0 ]; then
	echo "SELF-TEST PASSED"
else
	echo "SELF-TEST FAILED ($total_fail failures). Logs: $LOGS"
	exit 1
fi
