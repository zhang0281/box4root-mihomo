#!/system/bin/sh

export PATH="/data/adb/ksu/bin:/data/adb/magisk:/data/adb/ap/bin:$PATH:/data/data/com.termux/files/usr/bin"

scripts=$(realpath "$0")
scripts_dir=$(dirname "${scripts}")
. "${scripts_dir}/box.config"

FORCE=0
CHECK_ONLY=0
for arg in "$@"; do
  case "$arg" in
    --force) FORCE=1 ;;
    --check) CHECK_ONLY=1 ;;
  esac
done

UI_DIR="${box_path}/mihomo/ui"
KSU_UI_DIR="/data/adb/modules/box_for_root/webroot/zashboard"
VER_FILE="${UI_DIR}/.version"

CUR_UI=""
[ -f "${VER_FILE}" ] && CUR_UI=$(cat "${VER_FILE}" 2>/dev/null | tr -d '\r\n ')

fetch_latest_tag() {
  local url tag
  url=$(curl -sSI --max-redirs 0 --connect-timeout 6 --max-time 12 -o /dev/null -w "%{redirect_url}" "https://github.com/Zephyruso/zashboard/releases/latest" 2>/dev/null)
  if [ -z "${url}" ]; then
    url=$(curl -fsSLI --connect-timeout 6 --max-time 12 -o /dev/null -w "%{url_effective}" "https://github.com/Zephyruso/zashboard/releases/latest" 2>/dev/null)
  fi
  tag="${url##*/}"
  if printf '%s' "${tag}" | grep -qE '^v[0-9]+\.[0-9]+'; then
    printf '%s' "${tag}"
    return 0
  fi
  return 1
}

if [ "${CHECK_ONLY}" = "1" ]; then
  if LATEST_TAG=$(fetch_latest_tag); then
    HAS_UPD=false
    [ -n "${CUR_UI}" ] && [ "${CUR_UI}" != "${LATEST_TAG}" ] && HAS_UPD=true
    [ -z "${CUR_UI}" ] && HAS_UPD=true
    printf '{"ok":true,"current":"%s","latest":"%s","hasUpdate":%s}\n' "${CUR_UI}" "${LATEST_TAG}" "${HAS_UPD}"
    exit 0
  else
    printf '{"ok":false,"current":"%s","latest":"","hasUpdate":false,"error":"无法连接 GitHub"}\n' "${CUR_UI}"
    exit 0
  fi
fi

mkdir -p "${run_path}" "${UI_DIR}" "${KSU_UI_DIR}"
LOCK_DIR="${run_path}/update_ui.lock"
if ! mkdir "${LOCK_DIR}" 2>/dev/null; then
  if [ -n "$(find "${LOCK_DIR}" -mmin +3 2>/dev/null)" ]; then
    rm -rf "${LOCK_DIR}"
    mkdir "${LOCK_DIR}" 2>/dev/null || exit 1
  else
    echo "ERR|Zashboard 更新任务正在进行中，请稍候"
    exit 1
  fi
fi

ZIP_TMP="${run_path}/zashboard_new.zip.$$"
STAGE_DIR="${run_path}/zashboard_stage.$$"

cleanup() {
  rm -rf "${ZIP_TMP}" "${STAGE_DIR}"
  rmdir "${LOCK_DIR}" 2>/dev/null || true
}
trap cleanup EXIT

if ! LATEST_TAG=$(fetch_latest_tag); then
  echo "ERR|获取 Zashboard 最新版本号失败，请检查网络"
  exit 3
fi

if [ "${FORCE}" = "0" ] && [ -n "${CUR_UI}" ] && [ "${CUR_UI}" = "${LATEST_TAG}" ]; then
  echo "UP_TO_DATE|Zashboard 当前已是最新版 ${CUR_UI}"
  exit 0
fi

DL_URL="https://github.com/Zephyruso/zashboard/releases/download/${LATEST_TAG}/dist.zip"
HTTP_CODE=$(curl -sSL --connect-timeout 15 --max-time 120 -o "${ZIP_TMP}" -w "%{http_code}" "${DL_URL}" 2>/dev/null)
if [ "${HTTP_CODE}" != "200" ] || [ ! -s "${ZIP_TMP}" ]; then
  echo "ERR|下载 Zashboard ${LATEST_TAG} 失败 (HTTP ${HTTP_CODE})"
  exit 4
fi

MAGIC=$(head -c 2 "${ZIP_TMP}" 2>/dev/null)
ZIP_SIZE=$(stat -c %s "${ZIP_TMP}" 2>/dev/null || echo 0)
if [ "${MAGIC}" != "PK" ] || [ "${ZIP_SIZE}" -lt 100000 ]; then
  echo "ERR|下载的 Zashboard 压缩包校验失败 (${ZIP_SIZE} bytes)"
  exit 5
fi

mkdir -p "${STAGE_DIR}"
if ! busybox unzip -oq "${ZIP_TMP}" -d "${STAGE_DIR}" 2>/dev/null; then
  echo "ERR|解压 Zashboard dist.zip 失败"
  exit 5
fi

SRC_DIST=""
if [ -f "${STAGE_DIR}/dist/index.html" ]; then
  SRC_DIST="${STAGE_DIR}/dist"
elif [ -f "${STAGE_DIR}/index.html" ]; then
  SRC_DIST="${STAGE_DIR}"
else
  echo "ERR|压缩包结构异常，未找到 index.html"
  exit 5
fi

rm -rf "${UI_DIR}.new"
cp -a "${SRC_DIST}" "${UI_DIR}.new"
printf '%s\n' "${LATEST_TAG}" > "${UI_DIR}.new/.version"
chown -R root:net_admin "${UI_DIR}.new"
rm -rf "${UI_DIR}.old"
[ -d "${UI_DIR}" ] && mv "${UI_DIR}" "${UI_DIR}.old"
mv "${UI_DIR}.new" "${UI_DIR}"
rm -rf "${UI_DIR}.old"

rm -rf "${KSU_UI_DIR}.new"
cp -a "${SRC_DIST}" "${KSU_UI_DIR}.new"
sed -i 's|<script id="vite-plugin-pwa:register-sw" src="./registerSW.js"></script>||g' "${KSU_UI_DIR}.new/index.html" 2>/dev/null || true
printf '%s\n' "${LATEST_TAG}" > "${KSU_UI_DIR}.new/.version"
chown -R root:root "${KSU_UI_DIR}.new"
rm -rf "${KSU_UI_DIR}.old"
[ -d "${KSU_UI_DIR}" ] && mv "${KSU_UI_DIR}" "${KSU_UI_DIR}.old"
mv "${KSU_UI_DIR}.new" "${KSU_UI_DIR}"
rm -rf "${KSU_UI_DIR}.old"

echo "OK|Zashboard 已更新: ${CUR_UI:-unknown} -> ${LATEST_TAG}"
