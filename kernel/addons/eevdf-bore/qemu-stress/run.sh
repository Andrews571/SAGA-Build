#!/bin/bash
# usage: run.sh MODE LOG [timeout]
m=$1; log=$2; to=${3:-150}
d=/tmp/kv/rd_$m; rm -rf $d; mkdir -p $d; cp /tmp/kv/src/init$m $d/init
(cd $d && find . | cpio -o -H newc 2>/dev/null | gzip > /tmp/kv/rd_$m.cpio.gz)
cd /tmp/kv && timeout $to qemu-system-aarch64 -machine virt -cpu cortex-a72 -smp 4 -m 1024 -nographic -net none -kernel arch/arm64/boot/Image -initrd rd_$m.cpio.gz -append "console=ttyAMA0 rdinit=/init panic=-1 loglevel=4 sysrq_always_enabled=1" -no-reboot > $log 2>&1
grep -anE "DD_OK|t=(10|30|60|90) |Oops|BUG|WARNING|Unable|EEVDF|pc :|stall" $log | head -8; echo "last:"; tail -2 $log | cut -c1-120
