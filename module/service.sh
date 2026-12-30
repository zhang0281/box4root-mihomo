#!/system/bin/sh

export PATH="/data/adb/ksu/bin:/data/adb/magisk:/data/adb/ap/bin:$PATH"

module_dir="/data/adb/modules/box_for_root"
scripts_dir="/data/adb/box/scripts"

(
  until [ "$(getprop sys.boot_completed)" = "1" ]; do
    sleep 2
  done
  "${scripts_dir}/start.sh"
) </dev/null >/dev/null 2>&1 &

# Watch module disable/enable toggle
inotifyd "${scripts_dir}/box.inotify" "${module_dir}" </dev/null >/dev/null 2>&1 &

# Watch network changes for LOCAL_IP_V4 / LOCAL_IP_V6 refresh
(
  while [ ! -f /data/misc/net/rt_tables ]; do
    sleep 3
  done
  inotifyd "${scripts_dir}/net.inotify" /data/misc/net
) </dev/null >/dev/null 2>&1 &
