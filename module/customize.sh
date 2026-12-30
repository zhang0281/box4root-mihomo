#!/system/bin/sh
# KernelSU / Magisk Module Installation & Upgrade Script for Box4Root (Mihomo + Zashboard)

SKIPUNZIP=0

BOX_DIR="/data/adb/box"
SCRIPTS_DIR="${BOX_DIR}/scripts"
MIHOMO_DIR="${BOX_DIR}/mihomo"
BIN_DIR="${BOX_DIR}/bin"
RUN_DIR="${BOX_DIR}/run"
OLD_MOD_DIR="/data/adb/modules/box_for_root"

ui_print "- Installing / Upgrading Box4Root (Mihomo + Zashboard)..."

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

# Preserve existing offline Zashboard UI across KernelSU/Magisk module updates!
if [ -f "${OLD_MOD_DIR}/webroot/zashboard/index.html" ]; then
  cp -af "${OLD_MOD_DIR}/webroot/zashboard/." "${MODPATH}/webroot/zashboard/"
  ui_print "- Preserved existing Zashboard UI from previous module"
elif [ -f "${MIHOMO_DIR}/ui/index.html" ]; then
  cp -af "${MIHOMO_DIR}/ui/." "${MODPATH}/webroot/zashboard/"
  sed -i 's|<script id="vite-plugin-pwa:register-sw" src="./registerSW.js"></script>||g' "${MODPATH}/webroot/zashboard/index.html" 2>/dev/null || true
  ui_print "- Restored Zashboard UI from /data/adb/box/mihomo/ui"
fi

# Clean staging copy inside module dir
rm -rf "${MODPATH}/box"

# Set module permissions
chmod 0755 "${MODPATH}/service.sh" "${MODPATH}/uninstall.sh"
chown -R root:root "${MODPATH}/webroot"
chown -R root:net_admin "${MIHOMO_DIR}" "${RUN_DIR}" 2>/dev/null || true

ui_print "- Installation complete!"
if [ ! -x "${BIN_DIR}/mihomo" ]; then
  ui_print "- Next: Open KSUWebUI -> Control Center to download Mihomo core & Zashboard UI"
else
  ui_print "- Preserved existing Mihomo core, configs & WebDAV credentials. Reboot to apply."
fi
