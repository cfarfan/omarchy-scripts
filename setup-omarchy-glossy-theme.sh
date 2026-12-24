#!/usr/bin/env bash
# Set up omarchy-glossy-theme on Omarchy (Hyprland).
#
# What it sets up:
#   - omarchy-glossy-theme (Hyprland Lua module): rounded windows with soft
#     shadows and a hairline border, and frosted glass behind the shell's
#     surfaces. Cloned into ~/.config/hypr/omarchy-glossy-theme and loaded from
#     ~/.config/hypr/hyprland.lua, after hypr.looknfeel.
#   - See-through popups, menus, notifications and tooltips: the module's
#     shell.toml is linked to ~/.config/omarchy/shell.toml (an existing file
#     there is moved aside and restored by --revert).
#   - A glassy bar, and the dock's glassy shelf when it is off, so the blur shows.
#
# Usage:
#   ./setup-omarchy-glossy-theme.sh [--keep-bar]
#   ./setup-omarchy-glossy-theme.sh --revert

set -euo pipefail

CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
HYPR_MAIN="$CONFIG_HOME/hypr/hyprland.lua"
GLOSSY_DIR="$CONFIG_HOME/hypr/omarchy-glossy-theme"
GLOSSY_URL="https://github.com/cfarfan/omarchy-glossy-theme.git"
STATE_DIR="$STATE_HOME/omarchy-scripts"
BAR_STATE="$STATE_DIR/omarchy-glossy-theme-previous-bar"
DOCK_STATE="$STATE_DIR/omarchy-glossy-theme-previous-dock"
SHELL_TOML="$CONFIG_HOME/omarchy/shell.toml"
SHELL_TOML_SAVED="$STATE_DIR/omarchy-glossy-theme-previous-shell.toml"

MARKER="omarchy-scripts: setup-omarchy-glossy-theme"
ANCHOR='require("hypr.looknfeel")'
MODULE='require("hypr.omarchy-glossy-theme.glossy")'

KEEP_BAR=false
REVERT=false

usage() {
  cat <<'EOF'
Usage: setup-omarchy-glossy-theme.sh [OPTIONS]

Install omarchy-glossy-theme (rounded windows, soft shadows, frosted shell
surfaces) and load it from Hyprland. Works with any Omarchy theme.

Options:
  --keep-bar   Don't change the bar and dock backgrounds
  --revert     Unload the module and restore the previous shell.toml and the
               bar and dock backgrounds (the downloaded repo is left in place)
  -h, --help   Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --keep-bar)
      KEEP_BAR=true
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
  echo "Run it as your regular user." >&2
  exit 1
fi

for cmd in git omarchy hyprctl; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "Error: '$cmd' is required." >&2
    exit 1
  fi
done

if [[ ! -f "$HYPR_MAIN" ]]; then
  echo "Error: $HYPR_MAIN not found (this needs Omarchy's Hyprland Lua config)." >&2
  exit 1
fi

# Remove the managed block, and any plain require of the module.
strip_managed() {
  local tmp
  tmp="$(mktemp)"
  awk -v marker="$MARKER" -v module="$MODULE" '
    index($0, "-- BEGIN " marker) == 1 { skip = 1; next }
    index($0, "-- END " marker) == 1 { skip = 0; next }
    skip { next }
    $0 == module { next }
    { print }
  ' "$HYPR_MAIN" > "$tmp"
  mv "$tmp" "$HYPR_MAIN"
}

insert_block() {
  local block tmp
  block="-- BEGIN $MARKER"$'\n'"$MODULE"$'\n'"-- END $MARKER"
  tmp="$(mktemp)"
  if grep -qxF "$ANCHOR" "$HYPR_MAIN"; then
    awk -v anchor="$ANCHOR" -v block="$block" '
      { print }
      $0 == anchor && !done { print block; done = 1 }
    ' "$HYPR_MAIN" > "$tmp"
  else
    echo "Warning: '$ANCHOR' not found in $HYPR_MAIN; loading the module at the end." >&2
    { cat "$HYPR_MAIN"; printf '\n%s\n' "$block"; } > "$tmp"
  fi
  mv "$tmp" "$HYPR_MAIN"
}

reload_hyprland() {
  if [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
    echo "Reloading Hyprland..."
    hyprctl reload >/dev/null
    sleep 1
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

# Remember a setting once, before the first change, so --revert restores it.
remember() {
  local file="$1" value="$2"
  mkdir -p "$STATE_DIR"
  [[ -f "$file" ]] || printf '%s\n' "$value" > "$file"
}

if [[ "$REVERT" == true ]]; then
  cp "$HYPR_MAIN" "${HYPR_MAIN}.bak.$(date +%s)"
  strip_managed
  echo "Removed omarchy-glossy-theme from $HYPR_MAIN"

  if [[ -L "$SHELL_TOML" && "$(readlink -f "$SHELL_TOML")" == "$(readlink -f "$GLOSSY_DIR/shell.toml")" ]]; then
    rm -f "$SHELL_TOML"
    if [[ -f "$SHELL_TOML_SAVED" ]]; then
      mv "$SHELL_TOML_SAVED" "$SHELL_TOML"
      echo "Restored your previous $SHELL_TOML"
    else
      echo "Removed the glossy $SHELL_TOML link"
    fi
  fi

  if [[ -f "$BAR_STATE" ]]; then
    previous="$(cat "$BAR_STATE")"
    if [[ "$previous" =~ ^(opaque|glassy)$ ]]; then
      omarchy bar background "$previous" >/dev/null
      echo "Restored the bar background: $previous"
    fi
    rm -f "$BAR_STATE"
  fi
  if [[ -f "$DOCK_STATE" ]]; then
    previous="$(cat "$DOCK_STATE")"
    if [[ "$previous" =~ ^(auto|glassy|none)$ ]]; then
      omarchy dock background "$previous" >/dev/null
      echo "Restored the dock background: $previous"
    fi
    rm -f "$DOCK_STATE"
  fi

  reload_hyprland
  echo "Reverted omarchy-glossy-theme. The downloaded repo is still in $GLOSSY_DIR"
  exit 0
fi

# 1. The module.
if [[ -d "$GLOSSY_DIR/.git" ]]; then
  echo "Updating $GLOSSY_DIR"
  git -C "$GLOSSY_DIR" pull --ff-only --quiet
elif [[ -e "$GLOSSY_DIR" ]]; then
  echo "Error: $GLOSSY_DIR exists but is not a git repository; move it away first." >&2
  exit 1
else
  echo "Cloning $GLOSSY_URL"
  git clone --quiet "$GLOSSY_URL" "$GLOSSY_DIR"
fi

# 2. Load it from hyprland.lua.
cp "$HYPR_MAIN" "${HYPR_MAIN}.bak.$(date +%s)"
strip_managed
insert_block
echo "Loaded omarchy-glossy-theme from $HYPR_MAIN"

# 3. See-through popups, menus and notifications (the shell reloads it live).
target="$GLOSSY_DIR/shell.toml"
if [[ -L "$SHELL_TOML" && "$(readlink -f "$SHELL_TOML")" == "$(readlink -f "$target")" ]]; then
  echo "Shell surfaces: already linked to $target"
else
  if [[ -e "$SHELL_TOML" || -L "$SHELL_TOML" ]]; then
    mkdir -p "$STATE_DIR"
    if [[ -e "$SHELL_TOML_SAVED" ]]; then
      cp -P "$SHELL_TOML" "${SHELL_TOML}.bak.$(date +%s)"
      rm -f "$SHELL_TOML"
    else
      mv "$SHELL_TOML" "$SHELL_TOML_SAVED"
    fi
    echo "Moved your existing $SHELL_TOML aside (--revert restores it)"
  fi
  mkdir -p "$(dirname "$SHELL_TOML")"
  ln -s "$target" "$SHELL_TOML"
  echo "Shell surfaces: see-through, from $target"
fi

# 4. See-through bar and dock, so the blur behind them shows.
if [[ "$KEEP_BAR" == false ]]; then
  bar="$(omarchy bar background)"
  if [[ "$bar" != "glassy" ]]; then
    remember "$BAR_STATE" "$bar"
    omarchy bar background glassy >/dev/null
    echo "Bar background: glassy (was $bar)"
  else
    echo "Bar background is already glassy"
  fi
  dock="$(omarchy dock background)"
  if [[ "$dock" == "none" ]]; then
    remember "$DOCK_STATE" "$dock"
    omarchy dock background auto >/dev/null
    echo "Dock background: auto, glassy once a Space has a window (was none)"
  else
    echo "Dock background: $dock"
  fi
fi

reload_hyprland

echo
echo "omarchy-glossy-theme is set up: rounded windows, soft shadows, frosted shell surfaces."
echo "Tune it in $GLOSSY_DIR/glossy.lua (corner, smoothness, shadow size, lift)"
echo "and $GLOSSY_DIR/shell.toml (how see-through popups, menus and notifications are)."
