#!/usr/bin/env bash
# Fix keyboard repeat timing and Caps Lock (Bloq Mayús) release delay on Omarchy (Hyprland).
#
# What it solves:
#   1. Accidental repeated characters (e.g., "aa") caused by Omarchy's aggressive
#      defaults (repeat_delay=250ms, repeat_rate=40/s) vs macOS (~525ms).
#   2. Two consecutive uppercase letters (e.g., "AB" instead of "Ab") when toggling
#      Caps Lock rapidly, caused by XKB unlocking Caps Lock on key release instead
#      of key press.
#
# Usage:
#   ./fix-keyboard-timing.sh [--delay MS] [--rate HZ] [--kb-options OPTS]
#   ./fix-keyboard-timing.sh --revert

set -euo pipefail

CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
XKB_DIR="$CONFIG_HOME/xkb"
XKB_RULES="$XKB_DIR/rules/evdev"
XKB_SYMBOLS="$XKB_DIR/symbols/custom"
HYPR_INPUT="$CONFIG_HOME/hypr/input.lua"

REPEAT_DELAY="${REPEAT_DELAY:-550}"
REPEAT_RATE="${REPEAT_RATE:-25}"
KB_OPTIONS="${KB_OPTIONS:-omarchy:shift_caps_compose,custom:caps_unlock_on_press}"
REVERT=false

BEGIN_MARKER="-- BEGIN omarchy-scripts: fix-keyboard-timing"
END_MARKER="-- END omarchy-scripts: fix-keyboard-timing"

usage() {
  cat <<'EOF'
Usage: fix-keyboard-timing.sh [OPTIONS]

Configure macOS-like key repeat timing and instant Caps Lock unlock-on-press
for Omarchy (Hyprland + libxkbcommon v2).

Options:
  --delay MS          Milliseconds before a held key starts repeating (default: 550)
  --rate HZ           Key repeats per second once repeating (default: 25)
  --kb-options OPTS   XKB kb_options string
                      (default: omarchy:shift_caps_compose,custom:caps_unlock_on_press)
  --revert            Remove changes managed by this script and reload Hyprland
  -h, --help          Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --delay)
      REPEAT_DELAY="${2:?Missing value for --delay}"
      shift 2
      ;;
    --rate)
      REPEAT_RATE="${2:?Missing value for --rate}"
      shift 2
      ;;
    --kb-options)
      KB_OPTIONS="${2:?Missing value for --kb-options}"
      shift 2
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
  echo "Run it as your regular user." >&2
  exit 1
fi

validate_positive_int() {
  local name="$1" value="$2"
  if ! [[ "$value" =~ ^[1-9][0-9]*$ ]]; then
    echo "Error: $name must be a positive integer (got: '$value')." >&2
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

reload_session() {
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

  if command -v omarchy >/dev/null 2>&1 && pgrep -u "$UID" -x fcitx5 >/dev/null 2>&1; then
    echo "Restarting fcitx5 (omarchy restart xcompose)..."
    omarchy restart xcompose
  fi
}

if [[ "$REVERT" == true ]]; then
  if [[ -f "$HYPR_INPUT" ]]; then
    cp "$HYPR_INPUT" "${HYPR_INPUT}.bak.$(date +%s)"
    strip_managed_block "$HYPR_INPUT"
    echo "Removed managed keyboard timing block from $HYPR_INPUT"
  fi

  if [[ -f "$XKB_SYMBOLS" ]]; then
    rm -f "$XKB_SYMBOLS"
    echo "Removed $XKB_SYMBOLS"
  fi

  if [[ -f "$XKB_RULES" ]]; then
    tmp_rules="$(mktemp)"
    grep -v 'custom:caps_unlock_on_press' "$XKB_RULES" > "$tmp_rules" || true
    # Remove the file if only comments/blank lines/include/empty option header remain.
    if ! grep -Eq '^[[:space:]]*[^/!#[:space:]]' "$tmp_rules"; then
      rm -f "$XKB_RULES" "$tmp_rules"
      echo "Removed $XKB_RULES"
    else
      mv "$tmp_rules" "$XKB_RULES"
      echo "Removed custom:caps_unlock_on_press from $XKB_RULES"
    fi
  fi

  reload_session
  echo "Reverted keyboard timing configuration."
  exit 0
fi

validate_positive_int "--delay" "$REPEAT_DELAY"
validate_positive_int "--rate" "$REPEAT_RATE"

# 1. Install user-space XKB rule for Caps Lock unlock-on-press.
mkdir -p "$XKB_DIR/rules" "$XKB_DIR/symbols"

if [[ ! -f "$XKB_RULES" ]]; then
  cat > "$XKB_RULES" <<'EOF'
// Include Omarchy's /etc/xkb/rules/evdev (which includes system %S/evdev).
! include %E/evdev

! option = symbols
  custom:caps_unlock_on_press = +custom(caps_unlock_on_press)
EOF
elif ! grep -q 'custom:caps_unlock_on_press' "$XKB_RULES"; then
  cat >> "$XKB_RULES" <<'EOF'

! option = symbols
  custom:caps_unlock_on_press = +custom(caps_unlock_on_press)
EOF
fi

cat > "$XKB_SYMBOLS" <<'EOF'
// Turn Caps Lock off on key press instead of key release (matching macOS/Windows),
// while preserving Omarchy's Shift + Caps Lock = Compose key.
partial modifier_keys
xkb_symbols "caps_unlock_on_press" {
  replace key <CAPS> {
    type[Group1] = "TWO_LEVEL",
    symbols[Group1] = [ Caps_Lock, Multi_key ],
    actions[Group1] = [ LockMods(modifiers = Lock, unlockOnPress = true), NoAction() ]
  };
};
EOF

# 2. Update ~/.config/hypr/input.lua idempotently.
mkdir -p "$(dirname "$HYPR_INPUT")"
if [[ -f "$HYPR_INPUT" ]]; then
  cp "$HYPR_INPUT" "${HYPR_INPUT}.bak.$(date +%s)"
  strip_managed_block "$HYPR_INPUT"
else
  touch "$HYPR_INPUT"
fi

managed_block="$(cat <<EOF
$BEGIN_MARKER
hl.config({
  input = {
    -- Match macOS-like key repeat timing (Omarchy defaults are 40 / 250).
    repeat_rate = $REPEAT_RATE,
    repeat_delay = $REPEAT_DELAY,

    -- Turn Caps Lock off on press instead of release (like macOS/Windows),
    -- while keeping Omarchy's Shift + Caps Lock compose key.
    kb_options = "$KB_OPTIONS",
  },
})
$END_MARKER
EOF
)"

tmp_input="$(mktemp)"
{
  printf '%s\n\n' "$managed_block"
  cat "$HYPR_INPUT"
} > "$tmp_input"
mv "$tmp_input" "$HYPR_INPUT"

# 3. Reload Hyprland & fcitx5.
reload_session

echo "Applied keyboard timing fix:"
echo "  repeat_delay = ${REPEAT_DELAY} ms"
echo "  repeat_rate  = ${REPEAT_RATE} /sec"
echo "  kb_options   = ${KB_OPTIONS}"
