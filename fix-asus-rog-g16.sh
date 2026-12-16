#!/usr/bin/env bash
# Fix ASUS ROG Zephyrus G16 (GU605 series) Fn keys, Aura RGB, and OLED display backlight on Omarchy (Hyprland).
#
# What it solves:
#   1. Fn+F6 (Screenshot) sends SUPER+SHIFT+S (Windows Snipping Tool), which
#      Omarchy binds to Google Maps by default, instead of taking a screenshot.
#   2. Fn+F4 (Aura RGB), Fn+F5 (Fan/Power Profile), and the ROG key emit
#      XF86Launch3 / XF86Launch4 / XF86Launch1, which are unbound by default
#      in Omarchy (and installs rog-control-center for the ROG key).
#   3. Keyboard RGB stays stuck white because the 0B05:19B6 ITE controller
#      boots in Windows 11 HID LampArray host-controlled mode until HID feature
#      reports 0x46/0x36 (AutonomousMode=1) are sent.
#   4. OLED display brightness stays stuck at 100% even though the OSD and
#      /sys/class/backlight/intel_backlight change, because Intel i915 needs
#      enable_dpcd_backlight=3 to drive the OLED panel's DPCD interface.
#
# Usage:
#   ./fix-asus-rog-g16.sh [--dpcd-mode N] [--skip-backlight] [--skip-aura-unlock] [--skip-fn-keys]
#   ./fix-asus-rog-g16.sh --revert

set -euo pipefail

CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
HYPR_BINDINGS="$CONFIG_HOME/hypr/bindings.lua"
MODPROBE_CONF="${OMARCHY_MODPROBE_DIR:-/etc/modprobe.d}/i915-backlight.conf"
AURA_UNLOCK_BIN="/usr/local/bin/asus-rog-aura-unlock"
AURA_UDEV_RULE="/etc/udev/rules.d/99-asus-rog-aura-unlock.rules"

DPCD_MODE="${DPCD_MODE:-3}"
SKIP_BACKLIGHT=false
SKIP_AURA_UNLOCK=false
SKIP_FN_KEYS=false
SKIP_PACKAGES=false
REVERT=false

BEGIN_MARKER="-- BEGIN omarchy-scripts: fix-asus-rog-g16"
END_MARKER="-- END omarchy-scripts: fix-asus-rog-g16"

usage() {
  cat <<'EOF'
Usage: fix-asus-rog-g16.sh [OPTIONS]

Configure ASUS ROG Zephyrus G16 (GU605 series) Fn keys, HID LampArray Aura
RGB unlock, and Intel OLED DPCD backlight control on Omarchy (Hyprland).

Options:
  --dpcd-mode N        Value for i915 enable_dpcd_backlight (default: 3;
                       1=enable, 2=force VESA, 3=force Intel HDR/DPCD)
  --skip-backlight     Skip the OLED backlight modprobe fix
  --skip-aura-unlock   Skip the HID LampArray udev rule & helper
  --skip-fn-keys       Skip Hyprland Fn-key bindings
  --skip-packages      Skip installing rog-control-center
  --revert             Remove changes managed by this script and reload
  -h, --help           Show this help message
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
    --skip-aura-unlock)
      SKIP_AURA_UNLOCK=true
      shift
      ;;
    --skip-fn-keys)
      SKIP_FN_KEYS=true
      shift
      ;;
    --skip-packages)
      SKIP_PACKAGES=true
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

if [[ $EUID -eq 0 ]]; then
  echo "Error: Do not run this script with sudo (it edits files under \$HOME/.config)." >&2
  echo "Run it as your regular user; it will prompt for sudo only when needed." >&2
  exit 1
fi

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

  if [[ "$SKIP_AURA_UNLOCK" == false && ( -f "$AURA_UNLOCK_BIN" || -f "$AURA_UDEV_RULE" ) ]]; then
    sudo rm -f "$AURA_UNLOCK_BIN" "$AURA_UDEV_RULE"
    sudo udevadm control --reload-rules
    echo "Removed $AURA_UNLOCK_BIN and $AURA_UDEV_RULE"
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

# 1. Install rog-control-center for the ROG button if missing.
if [[ "$SKIP_PACKAGES" == false && "$SKIP_FN_KEYS" == false ]] && ! command -v rog-control-center >/dev/null 2>&1; then
  echo "Installing rog-control-center..."
  if command -v omarchy >/dev/null 2>&1; then
    omarchy pkg add rog-control-center
  else
    sudo pacman -S --needed --noconfirm rog-control-center
  fi
fi

# 2. Configure Hyprland Fn-key bindings idempotently.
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
o.bind("XF86Launch3", "Next Aura RGB mode", "asusctl aura effect --next-mode && notify-send -t 2000 'ASUS Aura' \"\$(awk -F': ' '/current_mode:/ {gsub(/,/, \"\", \$2); print \$2}' /etc/asusd/aura_*.ron)\"", { locked = true })
o.bind("SHIFT + XF86Launch3", "Previous Aura RGB mode", "asusctl aura effect --prev-mode && notify-send -t 2000 'ASUS Aura' \"\$(awk -F': ' '/current_mode:/ {gsub(/,/, \"\", \$2); print \$2}' /etc/asusd/aura_*.ron)\"", { locked = true })
o.bind("XF86Launch4", "Cycle fan/power profile", "asusctl profile next && notify-send -t 2000 'ASUS Profile' \"\$(asusctl profile get | head -n1)\"", { locked = true })
o.bind("XF86Launch1", "ROG Control Center", { launch = "rog-control-center", focus = "^rog-control-center\$" })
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

# 2. Install persistent HID LampArray -> Autonomous mode unlock for 0B05:19B6 Aura RGB.
if [[ "$SKIP_AURA_UNLOCK" == false ]]; then
  tmp_unlock="$(mktemp)"
  cat > "$tmp_unlock" <<'EOF'
#!/usr/bin/env python3
"""Switch ASUS ROG 0B05:19B6 keyboard out of HID LampArray host mode into Autonomous (Aura) mode."""
import fcntl
import glob
import os
import sys

HIDIOCSFEATURE_2 = (3 << 30) | (2 << 16) | (ord("H") << 8) | 0x06


def unlock_device(dev_path: str) -> None:
    with open(dev_path, "r+b", buffering=0) as f:
        for report_id in (0x46, 0x36):
            buf = bytearray([report_id, 0x01])
            try:
                fcntl.ioctl(f, HIDIOCSFEATURE_2, buf)
            except OSError:
                pass


def main() -> None:
    if len(sys.argv) > 1:
        for dev in sys.argv[1:]:
            if os.path.exists(dev):
                unlock_device(dev)
        return

    for sys_hid in sorted(glob.glob("/sys/class/hidraw/hidraw*")):
        uevent_path = os.path.join(sys_hid, "device", "uevent")
        try:
            uevent = open(uevent_path).read()
        except OSError:
            continue
        if "00000B05:000019B6" not in uevent.upper():
            continue
        unlock_device("/dev/" + os.path.basename(sys_hid))


if __name__ == "__main__":
    main()
EOF

  tmp_rule="$(mktemp)"
  cat > "$tmp_rule" <<EOF
# Unlock ASUS ROG 0B05:19B6 keyboard from Windows HID LampArray host mode so asusctl Aura RGB works
ACTION=="add", SUBSYSTEM=="hidraw", KERNELS=="*:0B05:19B6.*", RUN+="$AURA_UNLOCK_BIN /dev/%k"
EOF

  sudo install -Dm755 "$tmp_unlock" "$AURA_UNLOCK_BIN"
  sudo install -Dm644 "$tmp_rule" "$AURA_UDEV_RULE"
  rm -f "$tmp_unlock" "$tmp_rule"
  sudo udevadm control --reload-rules
  sudo "$AURA_UNLOCK_BIN"
  echo "Installed persistent ASUS Aura LampArray unlock ($AURA_UDEV_RULE)"
fi

# 3. Configure Intel i915 DPCD backlight control for the OLED panel.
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
