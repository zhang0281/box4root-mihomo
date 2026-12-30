#!/system/bin/sh
# KernelSU / Magisk Module Installation Script for Box4Root (Mihomo + Zashboard)

SKIPUNZIP=0

BOX_DIR="/data/adb/box"
SCRIPTS_DIR="${BOX_DIR}/scripts"
MIHOMO_DIR="${BOX_DIR}/mihomo"
BIN_DIR="${BOX_DIR}/bin"
RUN_DIR="${BOX_DIR}/run"

ui_print "- Installing Box4Root (Mihomo + Zashboard)..."

mkdir -p "${SCRIPTS_DIR}" "${MIHOMO_DIR}" "${BIN_DIR}" "${RUN_DIR}" "${MODPATH}/webroot/zashboard"

# Deploy scripts (preserve existing user box.config & webdav.conf if already present)
if [ -d "${MODPATH}/box/scripts" ]; then
  for f in box.ctl box.inotify box.service box.tproxy net.inotify start.sh sync_webdav.sh update_core.sh update_ui.sh; do
    if [ -f "${MODPATH}/box/scripts/${f}" ]; then
      cp -f "${MODPATH}/box/scripts/${f}" "${SCRIPTS_DIR}/${f}"
      chmod 0755 "${SCRIPTS_DIR}/${f}"
      chown root:root "${SCRIPTS_DIR}/${f}"
    fi
  done

  if [ ! -f "${SCRIPTS_DIR}/box.config" ] && [ -f "${MODPATH}/box/scripts/box.config" ]; then
    cp -f "${MODPATH}/box/scripts/box.config" "${SCRIPTS_DIR}/box.config"
    chmod 0644 "${SCRIPTS_DIR}/box.config"
    chown root:root "${SCRIPTS_DIR}/box.config"
    ui_print "- Created default /data/adb/box/scripts/box.config"
  else
    ui_print "- Preserved existing /data/adb/box/scripts/box.config"
  fi

  if [ -f "${MODPATH}/box/scripts/webdav.conf.example" ]; then
    cp -f "${MODPATH}/box/scripts/webdav.conf.example" "${SCRIPTS_DIR}/webdav.conf.example"
    chmod 0644 "${SCRIPTS_DIR}/webdav.conf.example"
  fi
fi

# Copy example config without touching user's real config.yaml
if [ -f "${MODPATH}/box/mihomo/config.example.yaml" ]; then
  cp -f "${MODPATH}/box/mihomo/config.example.yaml" "${MIHOMO_DIR}/config.example.yaml"
  chmod 0644 "${MIHOMO_DIR}/config.example.yaml"
fi

# Clean staging copy inside module dir
rm -rf "${MODPATH}/box"

# Set module permissions
chmod 0755 "${MODPATH}/service.sh" "${MODPATH}/uninstall.sh"
chown -R root:root "${MODPATH}/webroot"
chown -R root:net_admin "${MIHOMO_DIR}" "${RUN_DIR}" 2>/dev/null || true

ui_print "- Installation complete!"
ui_print "- Open KSUWebUI -> Control Center to:"
ui_print "  1) Download/update Mihomo core & Zashboard UI"
ui_print "  2) Configure WebDAV sync (supports FlClash backup.zip or raw YAML)"
