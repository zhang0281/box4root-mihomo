#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
DIST_DIR="${ROOT_DIR}/dist"
VERSION="$(awk -F= '/^version=/{print $2; exit}' "${ROOT_DIR}/module/module.prop")"
OUT_ZIP="${DIST_DIR}/Box4Root-Mihomo-${VERSION}.zip"

usage() {
  cat <<EOF
Usage:
  ./pack.sh                 Build flashable KernelSU/Magisk module ZIP under dist/
  ./pack.sh --push [SERIAL] Push updated scripts & webroot directly to connected ADB device
                            (preserves device box.config, webdav.conf, config.yaml, zashboard/)
EOF
}

build_zip() {
  # Verify update.json stays in sync with module/module.prop
  if [ -f "${ROOT_DIR}/update.json" ]; then
    python3 - "${ROOT_DIR}/module/module.prop" "${ROOT_DIR}/update.json" <<'PY'
import json, sys
props = {}
for line in open(sys.argv[1], encoding="utf-8"):
    if "=" in line and not line.strip().startswith("#"):
        k, v = line.strip().split("=", 1)
        props[k] = v
upd = json.load(open(sys.argv[2], encoding="utf-8"))
assert upd.get("version") == props.get("version"), f"version mismatch: {upd.get('version')} != {props.get('version')}"
assert str(upd.get("versionCode")) == props.get("versionCode"), f"versionCode mismatch: {upd.get('versionCode')} != {props.get('versionCode')}"
PY
  fi

  mkdir -p "${DIST_DIR}"
  local stage
  stage="$(mktemp -d)"
  trap "rm -rf '${stage}'" EXIT

  cp -a "${ROOT_DIR}/module/." "${stage}/"
  mkdir -p "${stage}/box/scripts" "${stage}/box/mihomo"
  cp -a "${ROOT_DIR}/box/scripts/." "${stage}/box/scripts/"
  cp -a "${ROOT_DIR}/box/mihomo/config.example.yaml" "${stage}/box/mihomo/"

  # Ensure no sensitive runtime files ever enter the release ZIP
  rm -f "${stage}/box/scripts/webdav.conf" \
        "${stage}/box/mihomo/config.yaml" \
        "${stage}/box/mihomo/profile_source.yaml"

  chmod 0755 "${stage}/customize.sh" "${stage}/service.sh" "${stage}/uninstall.sh"
  chmod 0755 "${stage}/box/scripts/"*.sh "${stage}/box/scripts/box.ctl" \
             "${stage}/box/scripts/box.inotify" "${stage}/box/scripts/box.service" \
             "${stage}/box/scripts/box.tproxy" "${stage}/box/scripts/net.inotify"

  rm -f "${OUT_ZIP}"
  python3 - "${stage}" "${OUT_ZIP}" <<'PY'
import os, sys, zipfile
src, dst = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(dst, "w", zipfile.ZIP_DEFLATED) as zf:
    for root, _, files in os.walk(src):
        for fn in sorted(files):
            full = os.path.join(root, fn)
            rel = os.path.relpath(full, src)
            zf.write(full, rel)
print(f"Built {dst} ({os.path.getsize(dst)} bytes)")
PY
}

push_adb() {
  local serial="${1:-}"
  local adb_args=()
  [ -n "${serial}" ] && adb_args=(-s "${serial}")

  local stage tar_tmp
  stage="$(mktemp -d)"
  tar_tmp="${stage}/deploy.tar.gz"
  trap "rm -rf '${stage}'" EXIT

  mkdir -p "${stage}/scripts" "${stage}/webroot"
  for f in box.ctl box.inotify box.service box.tproxy net.inotify start.sh sync_webdav.sh update_core.sh update_ui.sh; do
    cp -f "${ROOT_DIR}/box/scripts/${f}" "${stage}/scripts/${f}"
  done
  cp -f "${ROOT_DIR}/module/module.prop" "${stage}/module.prop"
  cp -f "${ROOT_DIR}/module/webroot/index.html" "${stage}/webroot/index.html"
  cp -a "${ROOT_DIR}/module/webroot/vendor" "${stage}/webroot/vendor"

  tar -czf "${tar_tmp}" -C "${stage}" module.prop scripts webroot
  adb "${adb_args[@]}" push "${tar_tmp}" /data/local/tmp/box4root_deploy.tar.gz
  adb "${adb_args[@]}" shell su <<'EOF'
set -eu
mkdir -p /data/local/tmp/box4root_unpack
rm -rf /data/local/tmp/box4root_unpack/*
tar -xzf /data/local/tmp/box4root_deploy.tar.gz -C /data/local/tmp/box4root_unpack

for f in /data/local/tmp/box4root_unpack/scripts/*; do
  bn="$(basename "$f")"
  cp -f "$f" "/data/adb/box/scripts/${bn}"
  chmod 0755 "/data/adb/box/scripts/${bn}"
  chown root:root "/data/adb/box/scripts/${bn}"
done

cp -f /data/local/tmp/box4root_unpack/module.prop /data/adb/modules/box_for_root/module.prop
chmod 0644 /data/adb/modules/box_for_root/module.prop
chown root:root /data/adb/modules/box_for_root/module.prop

rm -rf /data/adb/modules/box_for_root/webroot/vendor
cp -f /data/local/tmp/box4root_unpack/webroot/index.html /data/adb/modules/box_for_root/webroot/index.html
cp -a /data/local/tmp/box4root_unpack/webroot/vendor /data/adb/modules/box_for_root/webroot/vendor
chown -R root:root /data/adb/modules/box_for_root/webroot/index.html /data/adb/modules/box_for_root/webroot/vendor
chmod 0644 /data/adb/modules/box_for_root/webroot/index.html /data/adb/modules/box_for_root/webroot/vendor/mdui/*

rm -rf /data/local/tmp/box4root_unpack /data/local/tmp/box4root_deploy.tar.gz
echo "DEPLOY_OK"
EOF
}

case "${1:-}" in
  --push) push_adb "${2:-}" ;;
  -h|--help) usage ;;
  "") build_zip ;;
  *) usage; exit 1 ;;
esac
