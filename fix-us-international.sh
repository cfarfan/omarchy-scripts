#!/usr/bin/env bash
# Enable the US International keyboard layout (with dead keys) on Omarchy (Hyprland).
#
# What it solves:
#   `omarchy setup keyboard` only lists base console keymaps and does not expose
#   XKB variants like US International (`us` / `intl`), which lets you type
#   Spanish/European accents directly (e.g., ' + a -> á, ~ + n -> ñ).
#
# Usage:
#   ./fix-us-international.sh [--variant VARIANT] [--layout LAYOUT]
#   ./fix-us-international.sh --revert

set -euo pipefail

CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
HYPR_INPUT="$CONFIG_HOME/hypr/input.lua"

KB_LAYOUT="${KB_LAYOUT:-us}"
KB_VARIANT="${KB_VARIANT:-intl}"
REVERT=false

BEGIN_MARKER="-- BEGIN omarchy-scripts: fix-us-international"
END_MARKER="-- END omarchy-scripts: fix-us-international"

usage() {
  cat <<'EOF'
Usage: fix-us-international.sh [OPTIONS]

Configure the US International keyboard layout variant in Omarchy (Hyprland).

Options:
  --variant VARIANT   XKB keyboard variant (default: intl; e.g. intl, altgr-intl)
  --layout LAYOUT     XKB keyboard layout (default: us)
  --revert            Remove changes managed by this script and reload Hyprland
  -h, --help          Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --variant)
      KB_VARIANT="${2:?Missing value for --variant}"
      shift 2
      ;;
    --layout)
      KB_LAYOUT="${2:?Missing value for --layout}"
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
    echo "Removed managed US International block from $HYPR_INPUT"
  fi

  reload_session
  echo "Reverted US International keyboard configuration."
  exit 0
fi

# Update ~/.config/hypr/input.lua idempotently.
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
    kb_layout = "$KB_LAYOUT",
    kb_variant = "$KB_VARIANT",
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

reload_session

echo "Applied US International keyboard fix:"
echo "  kb_layout  = ${KB_LAYOUT}"
echo "  kb_variant = ${KB_VARIANT}"
