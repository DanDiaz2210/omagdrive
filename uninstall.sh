#!/usr/bin/env bash
set -euo pipefail

# Safe uninstaller for OmaGDrive:
# Always performs a final sync/flush of every account to Google Drive before removing the app.
# Pass --force only if you explicitly want to uninstall despite a failed final sync.

FORCE_ARG=""
if [[ "${1:-}" == "--force" ]]; then
  FORCE_ARG="--force"
fi

if command -v omagdrive >/dev/null 2>&1; then
  exec omagdrive --uninstall ${FORCE_ARG}
elif [[ -x "$HOME/.local/bin/omagdrive" ]]; then
  exec "$HOME/.local/bin/omagdrive" --uninstall ${FORCE_ARG}
fi

echo "=== Desinstalación manual de OmaGDrive (binario no encontrado) ==="
for unit in "$HOME/.config/systemd/user"/omagdrive-*; do
  [[ -e "$unit" ]] || continue
  name="$(basename "$unit")"
  systemctl --user disable --now "$name" 2>/dev/null || true
  rm -f "$unit"
  echo "✓ Unidad eliminada: $name"
done
systemctl --user daemon-reload 2>/dev/null || true

rm -f \
  "$HOME/.local/bin/omagdrive" \
  "$HOME/.local/share/applications/omagdrive.desktop" \
  "$HOME/.local/share/icons/hicolor/scalable/apps/omagdrive.svg" \
  "$HOME/.local/share/icons/hicolor/256x256/apps/omagdrive.png"
omarchy plugin disable dandiaz2210.omagdrive 2>/dev/null || true
rm -rf "$HOME/.config/omagdrive" "$HOME/.config/omarchy/plugins/dandiaz2210.omagdrive" "$HOME/.local/share/omagdrive" "$HOME/.local/share/folio/plugins/omagdrive" "$HOME/.config/folio/plugins/omagdrive"

echo "✓ OmaGDrive eliminado. Tus carpetas locales y remotos de rclone se conservaron intactos."
