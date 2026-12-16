#!/usr/bin/env bash
# Fix ASUS ROG Zephyrus G16 (GU605 series) Fn keys and OLED display backlight on Omarchy (Hyprland).
#
# What it solves:
#   1. Fn+F6 (Screenshot) sends SUPER+SHIFT+S (Windows Snipping Tool), which
#      Omarchy binds to Google Maps by default, instead of taking a screenshot.
#   2. Fn+F4 (Aura RGB) and Fn+F5 (Fan/Power Profile) emit XF86Launch3 /
#      XF86Launch4, which are unbound by default in Omarchy.
#   3. OLED display brightness stays stuck at 100% even though the OSD and
#      /sys/class/backlight/intel_backlight change, because Intel i915 needs
#      enable_dpcd_backlight=3 to drive the OLED panel's DPCD interface.
#
# Usage:
#   ./fix-asus-rog-g16.sh [--dpcd-mode N] [--skip-backlight] [--skip-fn-keys]
#   ./fix-asus-rog-g16.sh --revert

set -euo pipefail

CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
HYPR_BINDINGS="$CONFIG_HOME/hypr/bindings.lua"
MODPROBE_CONF="${OMARCHY_MODPROBE_DIR:-/etc/modprobe.d}/i915-backlight.conf"

DPCD_MODE="${DPCD_MODE:-3}"
SKIP_BACKLIGHT=false
SKIP_FN_KEYS=false
REVERT=false

BEGIN_MARKER="-- BEGIN omarchy-scripts: fix-asus-rog-g16"
END_MARKER="-- END omarchy-scripts: fix-asus-rog-g16"

usage() {
  cat <<'EOF'
Usage: fix-asus-rog-g16.sh [OPTIONS]

Configure ASUS ROG Zephyrus G16 (GU605 series) Fn keys and Intel OLED
DPCD backlight control on Omarchy (Hyprland).

Options:
  --dpcd-mode N       Value for i915 enable_dpcd_backlight (default: 3;
                      1=enable, 2=force VESA, 3=force Intel HDR/DPCD)
  --skip-backlight    Only configure Hyprland Fn-key bindings (no sudo needed)
  --skip-fn-keys      Only configure the OLED backlight modprobe fix
  --revert            Remove changes managed by this script and reload
  -h, --help          Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dpcd-mode)
      DPCD_MODE="${2:?Missing value for --dpcd-mode}"
      shift 2
      ;;
    --skip-backlight)
      SKIP_BACKLIGHT=true
      shift
      ;;
    --skip-fn-keys)
      SKIP_FN_KEYS=true
      shift
      ;;
    --revert)
      REVERT=true
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

validate_dpcd_mode() {
  if ! [[ "$DPCD_MODE" =~ ^[0-3]$ ]]; then
    echo "Error: --dpcd-mode must be 0, 1, 2, or 3 (got: '$DPCD_MODE')." >&2
    exit 1
  fi
}

strip_managed_block() {
  local file="$1"
  local tmp
  tmp="$(mktemp)"
  awk -v start="$BEGIN_MARKER" -v end="$END_MARKER" '
    $0 == start { skip = 1; next }
    $0 == end { skip = 0; drop_blank = 1; next }
    drop_blank && $0 == "" { drop_blank = 0; next }
    { drop_blank = 0 }
    !skip { print }
  ' "$file" > "$tmp"
  mv "$tmp" "$file"
}

reload_hyprland() {
  if command -v hyprctl >/dev/null 2>&1 && [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
    echo "Reloading Hyprland..."
    hyprctl reload >/dev/null
    local errors
    errors="$(hyprctl configerrors || true)"
    if [[ -n "$errors" ]]; then
      echo "Hyprland reported configuration errors:" >&2
      echo "$errors" >&2
      exit 1
    fi
  else
    echo "Skipping hyprctl reload (no active Hyprland session detected)."
  fi
}

rebuild_boot_image() {
  if command -v omarchy-boot-rebuild >/dev/null 2>&1; then
    echo "Rebuilding boot image (omarchy-boot-rebuild)..."
    sudo omarchy-boot-rebuild
  else
    echo "Warning: omarchy-boot-rebuild not found; rebuild your initramfs manually." >&2
  fi
}

if [[ "$REVERT" == true ]]; then
  if [[ "$SKIP_FN_KEYS" == false && -f "$HYPR_BINDINGS" ]]; then
    cp "$HYPR_BINDINGS" "${HYPR_BINDINGS}.bak.$(date +%s)"
    strip_managed_block "$HYPR_BINDINGS"
    echo "Removed managed ASUS ROG Fn-key bindings from $HYPR_BINDINGS"
    reload_hyprland
  fi

  if [[ "$SKIP_BACKLIGHT" == false && -f "$MODPROBE_CONF" ]]; then
    sudo rm -f "$MODPROBE_CONF"
    echo "Removed $MODPROBE_CONF"
    rebuild_boot_image
    echo "Reboot for the backlight revert to take effect."
  fi

  echo "Reverted ASUS ROG Zephyrus G16 configuration."
  exit 0
fi

validate_dpcd_mode

# 1. Configure Hyprland Fn-key bindings idempotently.
if [[ "$SKIP_FN_KEYS" == false ]]; then
  mkdir -p "$(dirname "$HYPR_BINDINGS")"
  if [[ -f "$HYPR_BINDINGS" ]]; then
    cp "$HYPR_BINDINGS" "${HYPR_BINDINGS}.bak.$(date +%s)"
    strip_managed_block "$HYPR_BINDINGS"
  else
    touch "$HYPR_BINDINGS"
  fi

  managed_block="$(cat <<EOF
$BEGIN_MARKER
-- ASUS ROG Zephyrus G16 Fn keys
-- Fn+F6 sends SUPER + SHIFT + S (Windows Snipping Tool), which Omarchy binds to Google Maps by default.
o.rebind("SUPER + SHIFT + S", "Screenshot", "omarchy-capture-screenshot")
o.bind("XF86SelectiveScreenshot", "Screenshot", "omarchy-capture-screenshot")
o.bind("ALT + XF86SelectiveScreenshot", "Screenrecording", "omarchy-capture-screenrecording --stop-recording || omarchy-menu toggle trigger.capture.screenrecord")
o.bind("SUPER + CTRL + XF86SelectiveScreenshot", "Extract text (OCR) from screenshot", "omarchy-capture-text")
o.bind("XF86Launch3", "Next Aura RGB mode", "asusctl aura effect --next-mode", { locked = true })
o.bind("SHIFT + XF86Launch3", "Previous Aura RGB mode", "asusctl aura effect --prev-mode", { locked = true })
o.bind("XF86Launch4", "Cycle fan/power profile", "asusctl profile next && notify-send -t 2000 'ASUS Profile' \"\$(asusctl profile get | head -n1)\"", { locked = true })
$END_MARKER
EOF
)"

  tmp_bindings="$(mktemp)"
  {
    cat "$HYPR_BINDINGS"
    printf '\n%s\n' "$managed_block"
  } > "$tmp_bindings"
  mv "$tmp_bindings" "$HYPR_BINDINGS"

  reload_hyprland
  echo "Applied ASUS ROG Fn-key bindings in $HYPR_BINDINGS"
fi

# 2. Configure Intel i915 DPCD backlight control for the OLED panel.
if [[ "$SKIP_BACKLIGHT" == false ]]; then
  desired_conf="# ASUS ROG Zephyrus G16 (GU605) OLED: force Intel HDR/DPCD backlight interface
options i915 enable_dpcd_backlight=$DPCD_MODE"

  if [[ -f "$MODPROBE_CONF" && "$(<"$MODPROBE_CONF")" == "$desired_conf" ]]; then
    echo "$MODPROBE_CONF already matches (enable_dpcd_backlight=$DPCD_MODE); skipping boot rebuild."
  else
    printf '%s\n' "$desired_conf" | sudo install -Dm644 /dev/stdin "$MODPROBE_CONF"
    echo "Wrote $MODPROBE_CONF (enable_dpcd_backlight=$DPCD_MODE)"
    rebuild_boot_image
    echo "Reboot for the OLED backlight fix to take effect."
  fi
fi
