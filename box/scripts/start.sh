#!/system/bin/sh

export PATH="/data/adb/ksu/bin:/data/adb/magisk:/data/adb/ap/bin:$PATH:/data/data/com.termux/files/usr/bin"

module_dir="/data/adb/modules/box_for_root"
scripts=$(realpath "$0")
scripts_dir=$(dirname "${scripts}")
. "${scripts_dir}/box.config"

wait_until_login() {
  local test_file="/sdcard/Android/.BOX4TEST"
  local tries=0
  while [ ${tries} -lt 120 ]; do
    if true > "${test_file}" 2>/dev/null; then
      rm -f "${test_file}"
      break
    fi
    sleep 1
    tries=$((tries + 1))
  done
  while [ ! -f "/data/system/packages.list" ]; do
    sleep 1
  done
}

wait_until_login
mkdir -p "${run_path}"
rm -f "${pid_file}"

if [ ! -f "${box_path}/manual" ] && [ ! -f "${module_dir}/disable" ]; then
  [ -f "${run_path}/run.log" ] && mv -f "${run_path}/run.log" "${run_path}/run.log.bak"
  "${scripts_dir}/sync_webdav.sh" --local-only --no-reload >> "${run_path}/run.log" 2>&1 || true
  "${scripts_dir}/box.service" start >> "${run_path}/run.log" 2>&1 && \
  "${scripts_dir}/box.tproxy" enable >> "${run_path}/run.log" 2>&1
fi
