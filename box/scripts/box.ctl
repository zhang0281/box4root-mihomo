#!/system/bin/sh

export PATH="/data/adb/ksu/bin:/data/adb/magisk:/data/adb/ap/bin:$PATH:/data/data/com.termux/files/usr/bin"

scripts=$(realpath "$0")
scripts_dir=$(dirname "${scripts}")
. "${scripts_dir}/box.config"

DST="${box_path}/mihomo/config.yaml"
SRC_LOCAL="${box_path}/mihomo/profile_source.yaml"
WEBDAV_CONF="${scripts_dir}/webdav.conf"

is_running() {
  p=$(busybox pidof "${bin_name}" 2>/dev/null | awk '{print $1}')
  [ -n "${p}" ] && [ -d "/proc/${p}" ]
}

is_tproxy_on() {
  iptables -w 100 -t mangle -L BOX_LOCAL -n >/dev/null 2>&1
}

json_escape() {
  printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
}

format_rss_mb() {
  local kb="$1"
  [ -z "${kb}" ] && { echo ""; return; }
  awk -v k="${kb}" 'BEGIN{printf "%.0f MB", k/1024}'
}

get_uptime_str() {
  local pid="$1"
  local et
  et=$(ps -o etime= -p "${pid}" 2>/dev/null | tr -d ' \r\n')
  [ -z "${et}" ] && et=$(busybox ps -o pid,etime 2>/dev/null | awk -v p="${pid}" '$1==p{print $2; exit}')
  echo "${et}"
}

print_info() {
  export TZ=Asia/Shanghai
  running=false; pid=0; tproxy=false; rss=""; uptime=""; has_dav=false; has_bak=false; autostart=true; last_sync=""; dav_host=""
  if is_running; then
    running=true
    pid=$(busybox pidof "${bin_name}" 2>/dev/null | awk '{print $1}')
    rss_kb=$(awk '/VmRSS/{print $2}' "/proc/${pid}/status" 2>/dev/null)
    rss=$(format_rss_mb "${rss_kb}")
    uptime=$(get_uptime_str "${pid}")
  fi
  is_tproxy_on && tproxy=true
  secret=""
  if [ -f "${DST}" ]; then
    secret=$(awk '/^secret:[ \t]*/ {v=$0; sub(/^secret:[ \t]*/, "", v); gsub(/["'\'' \t\r]/, "", v); print v; exit}' "${DST}")
  fi
  if [ -f "${WEBDAV_CONF}" ]; then
    . "${WEBDAV_CONF}"
    [ -n "${WEBDAV_URL}" ] && [ -n "${WEBDAV_USER}" ] && [ -n "${WEBDAV_PASS}" ] && has_dav=true
    dav_host=$(printf '%s' "${WEBDAV_URL}" | sed -E 's|^https?://([^/]+).*|\1|')
  fi
  [ -f "${box_path}/manual" ] && autostart=false
  if [ -f "${SRC_LOCAL}" ]; then
    last_sync=$(date -r "${SRC_LOCAL}" "+%m-%d %H:%M" 2>/dev/null || stat -c %y "${SRC_LOCAL}" 2>/dev/null | cut -c6-16)
  fi
  core_ver=$("${bin_path}" -v 2>/dev/null | head -n 1 | grep -oE 'v[0-9]+\.[0-9]+\.[0-9]+[^ ]*' | head -n 1)
  ui_ver=""
  [ -f "${box_path}/mihomo/ui/.version" ] && ui_ver=$(cat "${box_path}/mihomo/ui/.version" 2>/dev/null | tr -d '\r\n ')
  mod_ver=""
  if [ -f "/data/adb/modules/box_for_root/module.prop" ]; then
    mod_ver=$(awk -F= '/^version=/{print $2; exit}' /data/adb/modules/box_for_root/module.prop 2>/dev/null | tr -d '\r\n ')
  fi
  [ -x "${bin_path}.bak" ] && has_bak=true

  printf '{"running":%s,"pid":%s,"rss":"%s","uptime":"%s","tproxy":%s,"ipv6":"%s","port":9090,"secret":"%s","proxyMode":"%s","pkgCount":%d,"webdavReady":%s,"davHost":"%s","autostart":%s,"lastSync":"%s","coreVer":"%s","uiVer":"%s","moduleVer":"%s","hasCoreBak":%s}\n' \
    "${running}" "${pid}" "$(json_escape "${rss}")" "$(json_escape "${uptime}")" "${tproxy}" "${ipv6}" \
    "$(json_escape "${secret}")" "$(json_escape "${proxy_mode}")" "${#packages_list[@]}" \
    "${has_dav}" "$(json_escape "${dav_host}")" "${autostart}" "$(json_escape "${last_sync}")" \
    "$(json_escape "${core_ver}")" "$(json_escape "${ui_ver}")" "$(json_escape "${mod_ver}")" "${has_bak}"
}

check_updates_parallel() {
  mkdir -p "${run_path}"
  local ctmp="${run_path}/chk_core.$$"
  local utmp="${run_path}/chk_ui.$$"
  "${scripts_dir}/update_core.sh" --check > "${ctmp}" 2>/dev/null &
  local p1=$!
  "${scripts_dir}/update_ui.sh" --check > "${utmp}" 2>/dev/null &
  local p2=$!
  wait ${p1} ${p2} 2>/dev/null || true
  local cjson ujson
  cjson=$(cat "${ctmp}" 2>/dev/null)
  ujson=$(cat "${utmp}" 2>/dev/null)
  rm -f "${ctmp}" "${utmp}"
  [ -z "${cjson}" ] && cjson='{"ok":false,"current":"","latest":"","hasUpdate":false,"error":"检查超时"}'
  [ -z "${ujson}" ] && ujson='{"ok":false,"current":"","latest":"","hasUpdate":false,"error":"检查超时"}'
  printf '{"core":%s,"ui":%s}\n' "${cjson}" "${ujson}"
}

print_packages() {
  local inst_list="" dual_list=""
  inst_list=$(pm list packages 2>/dev/null | sed 's/^package://' | tr -d '\r')
  # Fallback to /data/system/packages.list if pm is unavailable
  if [ -z "${inst_list}" ] && [ -r /data/system/packages.list ]; then
    inst_list=$(awk '{print $1}' /data/system/packages.list)
  fi
  dual_list=$(pm list packages --user 999 2>/dev/null | sed 's/^package://' | tr -d '\r')

  local inst_cnt=0 miss_cnt=0 dual_cnt=0 first=1
  local items=""
  for pkg in "${packages_list[@]}"; do
    local p_clean="${pkg#*:}"
    local is_inst=false is_dual=false
    if printf '%s\n' "${inst_list}" | grep -qx "${p_clean}"; then
      is_inst=true
      inst_cnt=$((inst_cnt + 1))
    else
      miss_cnt=$((miss_cnt + 1))
    fi
    if [ -n "${dual_list}" ] && printf '%s\n' "${dual_list}" | grep -qx "${p_clean}"; then
      is_dual=true
      dual_cnt=$((dual_cnt + 1))
      if [ "${is_inst}" = "false" ]; then
        is_inst=true
        inst_cnt=$((inst_cnt + 1))
        miss_cnt=$((miss_cnt - 1))
      fi
    fi
    [ "${first}" = "0" ] && items="${items},"
    items="${items}{\"pkg\":\"$(json_escape "${pkg}")\",\"installed\":${is_inst},\"dual\":${is_dual}}"
    first=0
  done
  printf '{"mode":"%s","installedCount":%d,"missingCount":%d,"dualCount":%d,"packages":[%s]}\n' \
    "$(json_escape "${proxy_mode}")" "${inst_cnt}" "${miss_cnt}" "${dual_cnt}" "${items}"
}

print_logs() {
  local kind="$1"
  local f=""
  case "${kind}" in
    mihomo) f="${run_path}/mihomo.log" ;;
    run)
      local out=""
      if [ -f "${run_path}/run.log" ] && [ -s "${run_path}/run.log" ]; then
        tail -n 60 "${run_path}/run.log"
        out="1"
      fi
      if [ -f "${run_path}/error_mihomo.log" ] && [ -s "${run_path}/error_mihomo.log" ]; then
        [ -n "${out}" ] && echo ""
        echo "=== error_mihomo.log ==="
        tail -n 40 "${run_path}/error_mihomo.log"
        out="1"
      fi
      [ -z "${out}" ] && echo "(暂无启动或错误日志)"
      return 0
      ;;
    sync)   f="${run_path}/sync_check.log" ;;
    error)  f="${run_path}/error_mihomo.log" ;;
    *)      f="${run_path}/mihomo.log" ;;
  esac
  if [ -f "${f}" ] && [ -s "${f}" ]; then
    tail -n 80 "${f}"
  else
    echo "(暂无日志内容: ${f})"
  fi
}

_probe_url() {
  local extra_flags="$1" url="$2" out_file="$3" cfg_file="${4:-}"
  local res code t_sec ms
  if [ -n "${cfg_file}" ] && [ -f "${cfg_file}" ]; then
    res=$(curl -sS -K "${cfg_file}" ${extra_flags} --connect-timeout 4 --max-time 6 -o /dev/null -w "%{http_code} %{time_total}" "${url}" 2>/dev/null || echo "000 0")
  else
    res=$(curl -sS ${extra_flags} --connect-timeout 4 --max-time 6 -o /dev/null -w "%{http_code} %{time_total}" "${url}" 2>/dev/null || echo "000 0")
  fi
  code=$(printf '%s' "${res}" | awk '{print $1}')
  t_sec=$(printf '%s' "${res}" | awk '{print $2}')
  ms=$(awk -v s="${t_sec:-0}" 'BEGIN{printf "%d", s*1000}')
  if [ "${code}" = "200" ] || [ "${code}" = "204" ] || [ "${code}" = "301" ] || [ "${code}" = "302" ]; then
    printf '{"ok":true,"code":%s,"ms":%s}' "${code}" "${ms}" > "${out_file}"
  else
    printf '{"ok":false,"code":%s,"ms":%s}' "${code:-0}" "${ms:-0}" > "${out_file}"
  fi
}

test_network() {
  mkdir -p "${run_path}"
  local f_api="${run_path}/net_api.$$"
  local f_cn="${run_path}/net_cn.$$"
  local f_proxy="${run_path}/net_proxy.$$"
  local f_v6="${run_path}/net_v6.$$"
  local f_cfg="${run_path}/net_apicfg.$$"

  local secret=""
  if [ -f "${DST}" ]; then
    secret=$(awk '/^secret:[ \t]*/ {v=$0; sub(/^secret:[ \t]*/, "", v); gsub(/["'\'' \t\r]/, "", v); print v; exit}' "${DST}")
  fi
  if [ -n "${secret}" ]; then
    umask 077
    printf 'header = "Authorization: Bearer %s"\n' "$(printf '%s' "${secret}" | sed 's/\\/\\\\/g; s/"/\\"/g')" > "${f_cfg}"
    chmod 600 "${f_cfg}"
  fi

  _probe_url "-4" "http://127.0.0.1:9090/version" "${f_api}" "${f_cfg}" &
  local p1=$!
  _probe_url "-4" "https://connect.rom.miui.com/generate_204" "${f_cn}" &
  local p2=$!
  _probe_url "-4" "https://www.gstatic.com/generate_204" "${f_proxy}" &
  local p3=$!
  local p4=""
  if [ "${ipv6}" = "enable" ]; then
    _probe_url "-6" "https://ipv6.baidu.com" "${f_v6}" &
    p4=$!
  else
    printf '{"ok":false,"code":0,"ms":0,"disabled":true}' > "${f_v6}"
  fi

  wait ${p1} ${p2} ${p3} ${p4} 2>/dev/null || true
  local j_api j_cn j_proxy j_v6
  j_api=$(cat "${f_api}" 2>/dev/null); [ -z "${j_api}" ] && j_api='{"ok":false,"code":0,"ms":0}'
  j_cn=$(cat "${f_cn}" 2>/dev/null); [ -z "${j_cn}" ] && j_cn='{"ok":false,"code":0,"ms":0}'
  j_proxy=$(cat "${f_proxy}" 2>/dev/null); [ -z "${j_proxy}" ] && j_proxy='{"ok":false,"code":0,"ms":0}'
  j_v6=$(cat "${f_v6}" 2>/dev/null); [ -z "${j_v6}" ] && j_v6='{"ok":false,"code":0,"ms":0}'
  rm -f "${f_api}" "${f_cn}" "${f_proxy}" "${f_v6}" "${f_cfg}"

  printf '{"api":%s,"cn":%s,"proxy":%s,"ipv6":%s}\n' "${j_api}" "${j_cn}" "${j_proxy}" "${j_v6}"
}

set_ipv6_mode() {
  local want="$1"
  local val=""
  case "${want}" in
    on|enable|true)   val="enable" ;;
    off|disable|false) val="disable" ;;
    *)
      echo "${ipv6}"
      return 0
      ;;
  esac
  if grep -q '^ipv6=' "${scripts_dir}/box.config"; then
    sed -i "s/^ipv6=.*/ipv6=\"${val}\"/" "${scripts_dir}/box.config"
  else
    printf '\nipv6="%s"\n' "${val}" >> "${scripts_dir}/box.config"
  fi
  if is_running && is_tproxy_on; then
    "${scripts_dir}/box.tproxy" renew >/dev/null 2>&1 || true
  fi
  echo "OK|ipv6=${val}"
}

# Pure POSIX + gzip -n DEFLATE ZIP builder (zero dependency on zip/python)
_pf() {
  if command -v busybox >/dev/null 2>&1; then
    busybox printf "$@"
  else
    printf "$@"
  fi
}

_le16() {
  local v="$1"
  _pf "\\$(printf '%03o' $((v & 255)))\\$(printf '%03o' $(((v >> 8) & 255)))"
}

_le32() {
  local v="$1"
  _pf "\\$(printf '%03o' $((v & 255)))\\$(printf '%03o' $(((v >> 8) & 255)))\\$(printf '%03o' $(((v >> 16) & 255)))\\$(printf '%03o' $(((v >> 24) & 255)))"
}

make_zip_from_dir() {
  local src_dir="$1"
  local out_zip="$2"
  local cd_tmp="${src_dir}/.cd.tmp"
  local gz_tmp="${src_dir}/.gz.tmp"
  local crc_tmp="${src_dir}/.crc.tmp"

  rm -f "${out_zip}" "${cd_tmp}" "${gz_tmp}" "${crc_tmp}"
  : > "${out_zip}"
  : > "${cd_tmp}"

  export TZ=Asia/Shanghai
  local yr mo dy hr mi sc
  yr=$(date +%Y); mo=$(date +%m); dy=$(date +%d); hr=$(date +%H); mi=$(date +%M); sc=$(date +%S)
  mo=${mo#0}; dy=${dy#0}; hr=${hr#0}; mi=${mi#0}; sc=${sc#0}
  [ "${yr}" -lt 1980 ] && yr=2026
  local dos_time=$(( (hr << 11) | (mi << 5) | (sc / 2) ))
  local dos_date=$(( ((yr - 1980) << 9) | (mo << 5) | dy ))

  local count=0
  for fpath in "${src_dir}"/*; do
    [ -f "${fpath}" ] || continue
    local fname="${fpath##*/}"
    local nlen=${#fname}
    local usize
    usize=$(wc -c < "${fpath}" | tr -d ' \r\n')
    gzip -n -c "${fpath}" > "${gz_tmp}" || return 1
    local gz_size
    gz_size=$(wc -c < "${gz_tmp}" | tr -d ' \r\n')
    local csize=$((gz_size - 18))
    [ "${csize}" -lt 0 ] && return 1
    tail -c 8 "${gz_tmp}" | head -c 4 > "${crc_tmp}"

    local offset
    offset=$(wc -c < "${out_zip}" | tr -d ' \r\n')

    # Local file header (30 + nlen bytes) + raw DEFLATE payload
    {
      printf '\120\113\003\004'
      printf '\024\000'
      printf '\000\000'
      printf '\010\000'
      _le16 "${dos_time}"
      _le16 "${dos_date}"
      cat "${crc_tmp}"
      _le32 "${csize}"
      _le32 "${usize}"
      _le16 "${nlen}"
      printf '\000\000'
      printf '%s' "${fname}"
      tail -c +11 "${gz_tmp}" | head -c "${csize}"
    } >> "${out_zip}"

    # Central directory header (46 + nlen bytes)
    {
      printf '\120\113\001\002'
      printf '\024\003'
      printf '\024\000'
      printf '\000\000'
      printf '\010\000'
      _le16 "${dos_time}"
      _le16 "${dos_date}"
      cat "${crc_tmp}"
      _le32 "${csize}"
      _le32 "${usize}"
      _le16 "${nlen}"
      printf '\000\000\000\000\000\000\000\000'
      printf '\000\000\244\201'
      _le32 "${offset}"
      printf '%s' "${fname}"
    } >> "${cd_tmp}"

    count=$((count + 1))
  done

  local cd_offset cd_size
  cd_offset=$(wc -c < "${out_zip}" | tr -d ' \r\n')
  cd_size=$(wc -c < "${cd_tmp}" | tr -d ' \r\n')

  {
    cat "${cd_tmp}"
    printf '\120\113\005\006'
    printf '\000\000\000\000'
    _le16 "${count}"
    _le16 "${count}"
    _le32 "${cd_size}"
    _le32 "${cd_offset}"
    printf '\000\000'
  } >> "${out_zip}"

  rm -f "${cd_tmp}" "${gz_tmp}" "${crc_tmp}"
  return 0
}

export_logs_zip() {
  export TZ=Asia/Shanghai
  local out_dir="${EXPORT_DIR_OVERRIDE:-/sdcard/Download}"
  [ ! -d "${out_dir}" ] && out_dir="/storage/emulated/0/Download"
  mkdir -p "${out_dir}" 2>/dev/null || {
    printf '{"ok":false,"error":"无法访问下载目录 %s"}\n' "$(json_escape "${out_dir}")"
    return 1
  }

  local ts
  ts=$(date +"%Y%m%d-%H%M%S")
  local zip_name="box4root-logs-${ts}.zip"
  local zip_path="${out_dir}/${zip_name}"
  local stage="${run_path}/export_stage.$$"
  rm -rf "${stage}"
  mkdir -p "${stage}"

  local files_cnt=0

  # 1. Redacted system & proxy diagnostics snapshot
  {
    echo "=== Box4Root Diagnostics Snapshot (${ts}) ==="
    echo ""
    echo "--- box.ctl info (redacted) ---"
    print_info | sed -E 's/"secret":"[^"]*"/"secret":"<REDACTED>"/g'
    echo ""
    echo "--- mihomo -v ---"
    "${bin_path}" -v 2>&1 || echo "(not installed)"
    echo ""
    echo "--- ip rule ---"
    ip rule show 2>&1 || true
    echo ""
    echo "--- ip -6 rule ---"
    ip -6 rule show 2>&1 || true
    echo ""
    echo "--- iptables -t mangle -S ---"
    iptables -w 100 -t mangle -S 2>&1 || true
    echo ""
    echo "--- ip6tables -t mangle -S ---"
    ip6tables -w 100 -t mangle -S 2>&1 || true
    echo ""
    echo "--- iptables -t nat -S CLASH_DNS_LOCAL ---"
    iptables -w 100 -t nat -S CLASH_DNS_LOCAL 2>&1 || true
    echo ""
    echo "--- ip6tables -t nat -S CLASH_DNS_LOCAL ---"
    ip6tables -w 100 -t nat -S CLASH_DNS_LOCAL 2>&1 || true
    echo ""
    echo "--- webdav.conf (redacted) ---"
    if [ -f "${WEBDAV_CONF}" ]; then
      sed -E "s/^(WEBDAV_PASS|WEBDAV_USER)=.*/\1='<REDACTED>'/" "${WEBDAV_CONF}"
    else
      echo "(not configured)"
    fi
  } > "${stage}/status.txt"
  files_cnt=$((files_cnt + 1))

  # 2. Recent log files (bounded size)
  if [ -f "${run_path}/mihomo.log" ] && [ -s "${run_path}/mihomo.log" ]; then
    tail -n 2000 "${run_path}/mihomo.log" > "${stage}/mihomo.log"
    files_cnt=$((files_cnt + 1))
  fi
  for lf in error_mihomo.log run.log run.log.bak sync_check.log core_check.log check.log; do
    if [ -f "${run_path}/${lf}" ] && [ -s "${run_path}/${lf}" ]; then
      tail -n 500 "${run_path}/${lf}" > "${stage}/${lf}"
      files_cnt=$((files_cnt + 1))
    fi
  done

  if ! make_zip_from_dir "${stage}" "${zip_path}"; then
    rm -rf "${stage}" "${zip_path}"
    printf '{"ok":false,"error":"打包 ZIP 失败"}\n'
    return 1
  fi
  chmod 0664 "${zip_path}" 2>/dev/null || true
  rm -rf "${stage}"

  local zbytes zhuman
  zbytes=$(wc -c < "${zip_path}" | tr -d ' \r\n')
  zhuman=$(awk -v b="${zbytes}" 'BEGIN{if(b>=1048576) printf "%.1f MB", b/1048576; else if(b>=1024) printf "%.1f KB", b/1024; else printf "%d B", b}')
  printf '{"ok":true,"path":"%s","name":"%s","size":"%s","files":%d}\n' \
    "$(json_escape "${zip_path}")" "$(json_escape "${zip_name}")" "$(json_escape "${zhuman}")" "${files_cnt}"
}

webdav_get() {
  WEBDAV_URL="https://dav.jianguoyun.com/dav/FlClash/backup.zip"
  WEBDAV_USER=""
  WEBDAV_PASS=""
  WEBDAV_PROFILE=""
  [ -f "${WEBDAV_CONF}" ] && . "${WEBDAV_CONF}"
  has_pass=false
  [ -n "${WEBDAV_PASS}" ] && has_pass=true
  printf '{"url":"%s","user":"%s","profile":"%s","hasPass":%s}\n' \
    "$(json_escape "${WEBDAV_URL}")" \
    "$(json_escape "${WEBDAV_USER}")" \
    "$(json_escape "${WEBDAV_PROFILE}")" \
    "${has_pass}"
}

webdav_set_b64() {
  url_b64="$1"; user_b64="$2"; pass_b64="$3"; prof_b64="$4"
  OLD_PASS=""
  if [ -f "${WEBDAV_CONF}" ]; then
    . "${WEBDAV_CONF}"
    OLD_PASS="${WEBDAV_PASS}"
  fi
  new_url=$(printf '%s' "${url_b64}" | busybox base64 -d 2>/dev/null)
  new_user=$(printf '%s' "${user_b64}" | busybox base64 -d 2>/dev/null)
  new_pass=$(printf '%s' "${pass_b64}" | busybox base64 -d 2>/dev/null)
  new_prof=$(printf '%s' "${prof_b64}" | busybox base64 -d 2>/dev/null)

  [ -z "${new_pass}" ] && new_pass="${OLD_PASS}"

  sq_escape() { printf '%s' "$1" | sed "s/'/'\\\\''/g"; }

  umask 077
  {
    printf "WEBDAV_URL='%s'\n" "$(sq_escape "${new_url}")"
    printf "WEBDAV_USER='%s'\n" "$(sq_escape "${new_user}")"
    printf "WEBDAV_PASS='%s'\n" "$(sq_escape "${new_pass}")"
    printf "WEBDAV_PROFILE='%s'\n" "$(sq_escape "${new_prof}")"
  } > "${WEBDAV_CONF}.tmp.$$"
  chmod 600 "${WEBDAV_CONF}.tmp.$$"
  chown root:root "${WEBDAV_CONF}.tmp.$$"
  mv -f "${WEBDAV_CONF}.tmp.$$" "${WEBDAV_CONF}"
  echo "OK|saved"
}

case "$1" in
  info)          print_info ;;
  check_updates) check_updates_parallel ;;
  packages)      print_packages ;;
  logs)          print_logs "$2" ;;
  export_logs)   export_logs_zip ;;
  test_net)      test_network ;;
  ipv6)          set_ipv6_mode "$2" ;;
  autostart)
    if [ "$2" = "on" ]; then
      rm -f "${box_path}/manual"
      echo "OK|autostart=on"
    elif [ "$2" = "off" ]; then
      touch "${box_path}/manual"
      echo "OK|autostart=off"
    else
      [ -f "${box_path}/manual" ] && echo "off" || echo "on"
    fi
    ;;
  webdav_get)     webdav_get ;;
  webdav_set_b64) webdav_set_b64 "$2" "$3" "$4" "$5" ;;
  start)
    if [ ! -f "${DST}" ]; then
      "${scripts_dir}/sync_webdav.sh" --local-only --no-reload >/dev/null 2>&1 || true
    fi
    "${scripts_dir}/box.service" start && "${scripts_dir}/box.tproxy" enable
    ;;
  stop)
    "${scripts_dir}/box.tproxy" disable
    "${scripts_dir}/box.service" stop
    ;;
  toggle)
    if is_running && is_tproxy_on; then "$0" stop; else "$0" start; fi
    ;;
  restart)
    "$0" stop
    sleep 1
    "$0" start
    ;;
  sync)       "${scripts_dir}/sync_webdav.sh" ;;
  sync_local) "${scripts_dir}/sync_webdav.sh" --local-only ;;
  update_core) shift; "${scripts_dir}/update_core.sh" "$@" ;;
  update_ui)   shift; "${scripts_dir}/update_ui.sh" "$@" ;;
  renew)      "${scripts_dir}/box.tproxy" renew ;;
  status)
    "${scripts_dir}/box.service" status
    echo "tproxy: $(${scripts_dir}/box.tproxy status)"
    ;;
  *)
    echo "usage: $0 {info|check_updates|packages|logs|export_logs|test_net|ipv6|autostart|status|start|stop|toggle|restart|sync|sync_local|update_core|update_ui|renew|webdav_get|webdav_set_b64}"
    exit 1
    ;;
esac
