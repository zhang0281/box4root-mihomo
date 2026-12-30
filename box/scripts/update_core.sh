#!/system/bin/sh

export PATH="/data/adb/ksu/bin:/data/adb/magisk:/data/adb/ap/bin:$PATH:/data/data/com.termux/files/usr/bin"

scripts=$(realpath "$0")
scripts_dir=$(dirname "${scripts}")
. "${scripts_dir}/box.config"

FORCE=0
ROLLBACK=0
CHECK_ONLY=0
for arg in "$@"; do
  case "$arg" in
    --force) FORCE=1 ;;
    --rollback) ROLLBACK=1 ;;
    --check) CHECK_ONLY=1 ;;
  esac
done

get_ver() {
  "$1" -v 2>/dev/null | head -n 1 | grep -oE 'v[0-9]+\.[0-9]+\.[0-9]+[^ ]*' | head -n 1
}

detect_asset_arch() {
  case "$(uname -m 2>/dev/null)" in
    aarch64|arm64) echo "android-arm64-v8" ;;
    armv7l|armv8l) echo "android-armv7" ;;
    x86_64|amd64)  echo "android-amd64" ;;
    *)             echo "android-arm64-v8" ;;
  esac
}

fetch_latest_tag() {
  local url tag
  url=$(curl -sSI --max-redirs 0 --connect-timeout 6 --max-time 12 -o /dev/null -w "%{redirect_url}" "https://github.com/MetaCubeX/mihomo/releases/latest" 2>/dev/null)
  if [ -z "${url}" ]; then
    url=$(curl -fsSLI --connect-timeout 6 --max-time 12 -o /dev/null -w "%{url_effective}" "https://github.com/MetaCubeX/mihomo/releases/latest" 2>/dev/null)
  fi
  tag="${url##*/}"
  if printf '%s' "${tag}" | grep -qE '^v[0-9]+\.[0-9]+'; then
    printf '%s' "${tag}"
    return 0
  fi
  return 1
}

CUR_VER=$(get_ver "${bin_path}")

if [ "${CHECK_ONLY}" = "1" ]; then
  if LATEST_TAG=$(fetch_latest_tag); then
    HAS_UPD=false
    [ -n "${CUR_VER}" ] && [ "${CUR_VER}" != "${LATEST_TAG}" ] && HAS_UPD=true
    [ -z "${CUR_VER}" ] && HAS_UPD=true
    printf '{"ok":true,"current":"%s","latest":"%s","hasUpdate":%s}\n' "${CUR_VER}" "${LATEST_TAG}" "${HAS_UPD}"
    exit 0
  else
    printf '{"ok":false,"current":"%s","latest":"","hasUpdate":false,"error":"无法连接 GitHub"}\n' "${CUR_VER}"
    exit 0
  fi
fi

mkdir -p "${run_path}" "${box_path}/bin"
LOCK_DIR="${run_path}/update_core.lock"
if ! mkdir "${LOCK_DIR}" 2>/dev/null; then
  if [ -n "$(find "${LOCK_DIR}" -mmin +3 2>/dev/null)" ]; then
    rm -rf "${LOCK_DIR}"
    mkdir "${LOCK_DIR}" 2>/dev/null || exit 1
  else
    echo "ERR|内核更新任务正在进行中，请稍候"
    exit 1
  fi
fi

GZ_TMP="${run_path}/mihomo_new.gz.$$"
BIN_TMP="${run_path}/mihomo_new.$$"
CHK_LOG="${run_path}/core_check.log"

cleanup() {
  rm -f "${GZ_TMP}" "${BIN_TMP}"
  rmdir "${LOCK_DIR}" 2>/dev/null || true
}
trap cleanup EXIT

update_module_prop_ver() {
  local ver="$1"
  local prop="/data/adb/modules/box_for_root/module.prop"
  if [ -f "${prop}" ] && [ -n "${ver}" ]; then
    sed -i "s/^version=.*/version=v5.2-mihomo-${ver#v}/" "${prop}" 2>/dev/null || true
  fi
}

if [ "${ROLLBACK}" = "1" ]; then
  BAK="${bin_path}.bak"
  if [ ! -x "${BAK}" ]; then
    echo "ERR|未找到可回滚的备份内核 (mihomo.bak)"
    exit 2
  fi
  BAK_VER=$(get_ver "${BAK}")
  WAS_TPROXY=0
  iptables -w 100 -t mangle -L BOX_LOCAL -n >/dev/null 2>&1 && WAS_TPROXY=1
  "${scripts_dir}/box.service" stop >/dev/null 2>&1 || true
  mv -f "${BAK}" "${bin_path}"
  chown root:net_admin "${bin_path}"
  chmod 0755 "${bin_path}"
  if "${scripts_dir}/box.service" start >/dev/null 2>&1; then
    [ "${WAS_TPROXY}" = "1" ] && "${scripts_dir}/box.tproxy" enable >/dev/null 2>&1
    update_module_prop_ver "${BAK_VER}"
    echo "OK|已回滚到 Mihomo ${BAK_VER:-backup} 并重启成功"
    exit 0
  else
    echo "ERR|回滚后启动失败，请检查 ${run_path}/error_mihomo.log"
    exit 3
  fi
fi

if ! LATEST_TAG=$(fetch_latest_tag); then
  echo "ERR|获取 Mihomo 最新版本号失败，请检查网络"
  exit 3
fi

if [ "${FORCE}" = "0" ] && [ -n "${CUR_VER}" ] && [ "${CUR_VER}" = "${LATEST_TAG}" ]; then
  echo "UP_TO_DATE|Mihomo 当前已是最新版 ${CUR_VER}"
  exit 0
fi

ASSET_ARCH=$(detect_asset_arch)
DL_URL="https://github.com/MetaCubeX/mihomo/releases/download/${LATEST_TAG}/mihomo-${ASSET_ARCH}-${LATEST_TAG}.gz"
HTTP_CODE=$(curl -sSL --connect-timeout 15 --max-time 180 -o "${GZ_TMP}" -w "%{http_code}" "${DL_URL}" 2>/dev/null)
if [ "${HTTP_CODE}" != "200" ] || [ ! -s "${GZ_TMP}" ]; then
  echo "ERR|下载 Mihomo ${LATEST_TAG} 失败 (HTTP ${HTTP_CODE})"
  exit 4
fi

if ! gzip -dc "${GZ_TMP}" > "${BIN_TMP}" 2>/dev/null; then
  echo "ERR|解压 Mihomo ${LATEST_TAG} 失败，文件可能不完整"
  exit 5
fi
rm -f "${GZ_TMP}"

BIN_SIZE=$(stat -c %s "${BIN_TMP}" 2>/dev/null || echo 0)
if [ "${BIN_SIZE}" -lt 5000000 ]; then
  echo "ERR|解压后内核体积异常 (${BIN_SIZE} bytes)，已中止替换"
  exit 5
fi

chown root:net_admin "${BIN_TMP}"
chmod 0755 "${BIN_TMP}"

NEW_VER=$(get_ver "${BIN_TMP}")
if [ -z "${NEW_VER}" ]; then
  echo "ERR|新内核无法执行 (-v 校验失败)，已保留原内核"
  exit 6
fi

if [ -f "${box_path}/mihomo/config.yaml" ]; then
  if ! "${BIN_TMP}" -t -d "${box_path}/mihomo" -f "${box_path}/mihomo/config.yaml" > "${CHK_LOG}" 2>&1; then
    ERR_TAIL=$(tail -n 2 "${CHK_LOG}" | tr '\n' ' ')
    echo "ERR|新内核配置校验失败 (-t)，已保留原内核: ${ERR_TAIL}"
    exit 6
  fi
fi

WAS_RUNNING=0
WAS_TPROXY=0
busybox pidof "${bin_name}" >/dev/null 2>&1 && WAS_RUNNING=1
iptables -w 100 -t mangle -L BOX_LOCAL -n >/dev/null 2>&1 && WAS_TPROXY=1

cp -f "${bin_path}" "${bin_path}.bak" 2>/dev/null || true
[ "${WAS_RUNNING}" = "1" ] && "${scripts_dir}/box.service" stop >/dev/null 2>&1 || true

mv -f "${BIN_TMP}" "${bin_path}"
chown root:net_admin "${bin_path}"
chmod 0755 "${bin_path}"

if [ "${WAS_RUNNING}" = "1" ]; then
  if "${scripts_dir}/box.service" start >/dev/null 2>&1; then
    [ "${WAS_TPROXY}" = "1" ] && "${scripts_dir}/box.tproxy" enable >/dev/null 2>&1
  else
    if [ -x "${bin_path}.bak" ]; then
      mv -f "${bin_path}.bak" "${bin_path}"
      chown root:net_admin "${bin_path}"
      chmod 0755 "${bin_path}"
      "${scripts_dir}/box.service" start >/dev/null 2>&1 || true
      [ "${WAS_TPROXY}" = "1" ] && "${scripts_dir}/box.tproxy" enable >/dev/null 2>&1 || true
    fi
    echo "ERR|新内核 ${NEW_VER} 启动失败，已自动回滚到 ${CUR_VER}"
    exit 7
  fi
fi

update_module_prop_ver "${NEW_VER}"
echo "OK|Mihomo 内核已更新: ${CUR_VER:-unknown} -> ${NEW_VER}"
