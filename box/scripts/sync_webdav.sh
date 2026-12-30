#!/system/bin/sh

export PATH="/data/adb/ksu/bin:/data/adb/magisk:/data/adb/ap/bin:$PATH:/data/data/com.termux/files/usr/bin"

scripts=$(realpath "$0")
scripts_dir=$(dirname "${scripts}")
. "${scripts_dir}/box.config"

LOCAL_ONLY=0
NO_RELOAD=0
TEST_FILE=""
for arg in "$@"; do
  case "$arg" in
    --local-only) LOCAL_ONLY=1 ;;
    --no-reload)  NO_RELOAD=1 ;;
    --from-file=*) TEST_FILE="${arg#--from-file=}" ;;
  esac
done

mkdir -p "${run_path}" "${box_path}/mihomo"
LOCK_DIR="${run_path}/sync.lock"
if ! mkdir "${LOCK_DIR}" 2>/dev/null; then
  if [ -n "$(find "${LOCK_DIR}" -mmin +1 2>/dev/null)" ]; then
    rm -rf "${LOCK_DIR}"
    mkdir "${LOCK_DIR}" 2>/dev/null || exit 0
  else
    echo "ERR|sync already in progress"
    exit 1
  fi
fi

SRC_LOCAL="${box_path}/mihomo/profile_source.yaml"
DST="${box_path}/mihomo/config.yaml"
DL_TMP="${run_path}/webdav_dl.tmp.$$"
YAML_TMP="${run_path}/webdav_yaml.tmp.$$"
CFG_TMP="${DST}.tmp.$$"
CURL_CFG="${run_path}/curl_dav.tmp.$$"

cleanup() {
  rm -f "${DL_TMP}" "${YAML_TMP}" "${CFG_TMP}" "${CURL_CFG}"
  rmdir "${LOCK_DIR}" 2>/dev/null || true
}
trap cleanup EXIT

log() {
  export TZ=Asia/Shanghai
  echo "$(date +"[%Y-%m-%d %H:%M:%S %Z]") [Sync]: $1"
}

SOURCE_MODE="local"
INPUT_YAML="${SRC_LOCAL}"

if [ -n "${TEST_FILE}" ]; then
  cp -f "${TEST_FILE}" "${DL_TMP}" || { echo "ERR|cannot read test file"; exit 1; }
  SOURCE_MODE="file"
elif [ "${LOCAL_ONLY}" = "0" ]; then
  WEBDAV_CONF="${scripts_dir}/webdav.conf"
  [ -f "${WEBDAV_CONF}" ] && . "${WEBDAV_CONF}"

  if [ -z "${WEBDAV_URL}" ] || [ -z "${WEBDAV_USER}" ] || [ -z "${WEBDAV_PASS}" ]; then
    log "NEED_WEBDAV_CONFIG: missing WebDAV url/user/password"
    echo "NEED_WEBDAV_CONFIG|请先在控制台配置 WebDAV 账号与应用密码"
    exit 10
  fi

  # Write curl auth config safely (chmod 600, never exposes password in process argv)
  umask 077
  {
    esc_user=$(printf '%s' "${WEBDAV_USER}" | sed 's/\\/\\\\/g; s/"/\\"/g')
    esc_pass=$(printf '%s' "${WEBDAV_PASS}" | sed 's/\\/\\\\/g; s/"/\\"/g')
    printf 'user = "%s:%s"\n' "${esc_user}" "${esc_pass}"
    printf 'user-agent = "FlClash"\n'
  } > "${CURL_CFG}"
  chmod 600 "${CURL_CFG}"

  CANDIDATES=""
  case "${WEBDAV_URL}" in
    */)
      CANDIDATES="${WEBDAV_URL}FlClash/backup.zip ${WEBDAV_URL}backup.zip"
      ;;
    *)
      CANDIDATES="${WEBDAV_URL}"
      ;;
  esac

  DL_OK=0
  LAST_CODE="000"
  for url in ${CANDIDATES}; do
    LAST_CODE=$(curl -sSL -K "${CURL_CFG}" --connect-timeout 10 --max-time 35 -o "${DL_TMP}" -w "%{http_code}" "${url}" 2>/dev/null)
    if [ "${LAST_CODE}" = "200" ] && [ -s "${DL_TMP}" ]; then
      DL_OK=1
      break
    fi
  done
  rm -f "${CURL_CFG}"

  if [ "${DL_OK}" != "1" ]; then
    if [ "${LAST_CODE}" = "401" ] || [ "${LAST_CODE}" = "403" ]; then
      log "ERROR: WebDAV auth failed (HTTP ${LAST_CODE})"
      echo "ERR|WebDAV 认证失败 (HTTP ${LAST_CODE})，请检查账号或应用密码"
    else
      log "ERROR: WebDAV download failed (HTTP ${LAST_CODE})"
      echo "ERR|WebDAV 下载失败 (HTTP ${LAST_CODE})，请检查路径或网络"
    fi
    exit 3
  fi
  SOURCE_MODE="webdav"
fi

# Extract YAML if downloaded file is a ZIP (FlClash backup.zip) or use directly if raw YAML
if [ "${SOURCE_MODE}" = "webdav" ] || [ "${SOURCE_MODE}" = "file" ]; then
  MAGIC=$(head -c 2 "${DL_TMP}" 2>/dev/null)
  if [ "${MAGIC}" = "PK" ]; then
    TARGET_NAME="${WEBDAV_PROFILE:-}"
    ZIP_LIST=$(busybox unzip -l "${DL_TMP}" 2>/dev/null)
    ENTRY=""
    if [ -n "${TARGET_NAME}" ]; then
      ENTRY=$(printf '%s\n' "${ZIP_LIST}" | awk -v target="${TARGET_NAME}" '
        {
          f = $NF;
          if (f == target || substr(f, length(f) - length(target)) == "/" target) {
            print f; exit;
          }
        }
      ')
    fi
    # Auto-detect currentProfileId from FlClash config.json inside backup.zip
    if [ -z "${ENTRY}" ]; then
      CUR_ID=$(busybox unzip -p "${DL_TMP}" config.json 2>/dev/null | grep -oE '"currentProfileId"[ \t]*:[ \t]*"[^"]+"' | head -n 1 | sed 's/.*"currentProfileId"[ \t]*:[ \t]*"//; s/"$//')
      if [ -n "${CUR_ID}" ]; then
        ENTRY=$(printf '%s\n' "${ZIP_LIST}" | awk -v target="${CUR_ID}.yaml" '
          {
            f = $NF;
            if (f == target || substr(f, length(f) - length(target)) == "/" target) {
              print f; exit;
            }
          }
        ')
      fi
    fi
    # Final fallback: first .yaml/.yml under profiles/
    if [ -z "${ENTRY}" ]; then
      ENTRY=$(printf '%s\n' "${ZIP_LIST}" | awk '{f=$NF; if (f ~ /(^|\/)profiles\/[^\/]+\.ya?ml$/ || f ~ /\.ya?ml$/) {print f; exit}}')
    fi
    if [ -z "${ENTRY}" ]; then
      log "ERROR: no profile YAML found inside backup.zip"
      echo "ERR|备份包中未找到配置文件 (${TARGET_NAME:-auto})"
      exit 4
    fi
    if ! busybox unzip -p "${DL_TMP}" "${ENTRY}" > "${YAML_TMP}" 2>/dev/null || [ ! -s "${YAML_TMP}" ]; then
      log "ERROR: failed to extract ${ENTRY} from zip"
      echo "ERR|解压 ${ENTRY} 失败"
      exit 4
    fi
    INPUT_YAML="${YAML_TMP}"
  else
    cp -f "${DL_TMP}" "${YAML_TMP}"
    INPUT_YAML="${YAML_TMP}"
  fi
fi

if [ ! -s "${INPUT_YAML}" ]; then
  log "ERROR: source profile missing: ${INPUT_YAML}"
  echo "ERR|本地配置文件不存在"
  exit 1
fi

# Generate runtime config.yaml:
# - tun.enable=false, tproxy-port=7893, external-ui=ui, dns.listen=:7874
# - strips routing-mark (breaks Android netd fwmark/netId routing)
awk -v tproxy_port="${tproxy_port}" -v dns_listen="${clash_dns_listen}" '
BEGIN {
  sec = "";
  seen_tproxy = 0;
  seen_ui = 0;
}
{
  sub(/\r$/, "");
  line = $0;

  if (line ~ /^[A-Za-z0-9_-]+:/) {
    sec = line;
    sub(/:.*/, "", sec);
  }

  if (line ~ /^routing-mark:[ \t]*/) {
    next;
  }

  if (line ~ /^tproxy-port:[ \t]*/) {
    print "tproxy-port: " tproxy_port;
    seen_tproxy = 1;
    next;
  }

  if (line ~ /^external-controller:[ \t]*/) {
    print line;
    if (!seen_ui) {
      print "external-ui: ui";
      seen_ui = 1;
    }
    next;
  }
  if (line ~ /^external-ui:[ \t]*/) {
    if (!seen_ui) {
      print "external-ui: ui";
      seen_ui = 1;
    }
    next;
  }

  if (sec == "tun" && line ~ /^  enable:[ \t]*/) {
    print "  enable: false";
    next;
  }

  if (sec == "dns" && line ~ /^  listen:[ \t]*/) {
    print "  listen: " dns_listen;
    next;
  }

  print line;
}
END {
  if (!seen_tproxy) print "tproxy-port: " tproxy_port;
  if (!seen_ui) print "external-ui: ui";
}
' "${INPUT_YAML}" > "${CFG_TMP}"

# Validate with mihomo -t BEFORE replacing active config
if ! "${bin_path}" -t -d "${box_path}/mihomo" -f "${CFG_TMP}" > "${run_path}/sync_check.log" 2>&1; then
  log "ERROR: mihomo -t failed; keeping previous working config."
  ERR_TAIL=$(tail -n 2 "${run_path}/sync_check.log" | tr '\n' ' ')
  echo "ERR|配置校验失败，已保留原配置: ${ERR_TAIL}"
  exit 2
fi

if [ "${INPUT_YAML}" != "${SRC_LOCAL}" ]; then
  cp -f "${INPUT_YAML}" "${SRC_LOCAL}"
  chown root:net_admin "${SRC_LOCAL}"
  chmod 0640 "${SRC_LOCAL}"
fi
mv -f "${CFG_TMP}" "${DST}"
chown root:net_admin "${DST}"
chmod 0640 "${DST}"

# Parse x-android-tproxy if present
SYNC_MODE=$(awk '
  /^x-android-tproxy:[ \t]*$/ { in_blk=1; next }
  in_blk && /^[^ \t#]/ { in_blk=0 }
  in_blk && /^[ \t]+proxy-mode:[ \t]*/ {
    v=$0; sub(/^[ \t]+proxy-mode:[ \t]*/, "", v);
    sub(/[ \t]*#.*$/, "", v); gsub(/["'\'' \t]/, "", v);
    print v; exit;
  }
' "${SRC_LOCAL}")

SYNC_PKGS=$(awk '
  /^x-android-tproxy:[ \t]*$/ { in_blk=1; next }
  in_blk && /^[^ \t#]/ { in_blk=0; in_list=0 }
  in_blk && /^[ \t]+packages-list:[ \t]*/ { in_list=1; next }
  in_blk && in_list && /^[ \t]+[A-Za-z0-9_-]+:/ { in_list=0 }
  in_blk && in_list && /^[ \t]*-[ \t]+/ {
    v=$0; sub(/^[ \t]*-[ \t]+/, "", v);
    sub(/[ \t]*#.*$/, "", v); gsub(/["'\'' \t]/, "", v);
    if (v != "") print v;
  }
' "${SRC_LOCAL}")

TPROXY_CHANGED=0
PKG_STATUS="kept(${#packages_list[@]})"
if [ -n "${SYNC_MODE}" ] || [ -n "${SYNC_PKGS}" ]; then
  [ -z "${SYNC_MODE}" ] && SYNC_MODE="blacklist"
  OLD_HASH=$(sed -n '/# >>> AUTO-SYNCED FROM x-android-tproxy >>>/,/# <<< AUTO-SYNCED FROM x-android-tproxy <<</p' "${scripts_dir}/box.config" | md5sum | awk '{print $1}')

  BLK_FILE="${run_path}/tproxy_block.tmp.$$"
  {
    echo "# >>> AUTO-SYNCED FROM x-android-tproxy >>>"
    echo "proxy_mode=\"${SYNC_MODE}\""
    echo "packages_list=("
    for pkg in ${SYNC_PKGS}; do
      echo "  \"${pkg}\""
    done
    echo ")"
    echo "# <<< AUTO-SYNCED FROM x-android-tproxy <<<"
  } > "${BLK_FILE}"

  PKG_COUNT=$(echo "${SYNC_PKGS}" | wc -w)
  PKG_STATUS="${PKG_COUNT}"
  NEW_HASH=$(md5sum "${BLK_FILE}" | awk '{print $1}')

  if [ "${OLD_HASH}" != "${NEW_HASH}" ]; then
    BCFG_TMP="${scripts_dir}/box.config.tmp.$$"
    awk -v blk="${BLK_FILE}" '
      /# >>> AUTO-SYNCED FROM x-android-tproxy >>>/ {
        while ((getline line < blk) > 0) print line;
        close(blk);
        skip = 1;
        next;
      }
      /# <<< AUTO-SYNCED FROM x-android-tproxy <<</ {
        skip = 0;
        next;
      }
      !skip { print }
    ' "${scripts_dir}/box.config" > "${BCFG_TMP}"
    mv -f "${BCFG_TMP}" "${scripts_dir}/box.config"
    chmod 0644 "${scripts_dir}/box.config"
    TPROXY_CHANGED=1
  fi
  rm -f "${BLK_FILE}"
fi

# Hot-reload Mihomo + renew TProxy if running
RELOADED="no"
if [ "${NO_RELOAD}" = "0" ] && busybox pidof "${bin_name}" >/dev/null 2>&1; then
  SECRET=$(awk '/^secret:[ \t]*/ {v=$0; sub(/^secret:[ \t]*/, "", v); gsub(/["'\'' \t\r]/, "", v); print v; exit}' "${DST}")
  if [ -n "${SECRET}" ]; then
    HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" -X PUT \
      -H "Authorization: Bearer ${SECRET}" \
      -H "Content-Type: application/json" \
      -d "{\"path\":\"${DST}\"}" \
      "http://127.0.0.1:9090/configs?force=true" 2>/dev/null)
  else
    HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" -X PUT \
      -H "Content-Type: application/json" \
      -d "{\"path\":\"${DST}\"}" \
      "http://127.0.0.1:9090/configs?force=true" 2>/dev/null)
  fi
  if [ "${HTTP_CODE}" = "204" ] || [ "${HTTP_CODE}" = "200" ]; then
    RELOADED="hot"
  else
    "${scripts_dir}/box.service" restart >/dev/null 2>&1
    RELOADED="restart"
  fi
  if [ "${TPROXY_CHANGED}" = "1" ] && iptables -w 100 -t mangle -L BOX_LOCAL -n >/dev/null 2>&1; then
    "${scripts_dir}/box.tproxy" renew >/dev/null 2>&1
  fi
fi

log "OK: source=${SOURCE_MODE}, mode=${SYNC_MODE:-${proxy_mode}}, pkgs=${PKG_STATUS}, tproxy_changed=${TPROXY_CHANGED}, reload=${RELOADED}"
echo "OK|source=${SOURCE_MODE}|pkgs=${PKG_STATUS}|tproxy_changed=${TPROXY_CHANGED}|reload=${RELOADED}"
