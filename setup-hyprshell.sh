#!/usr/bin/env bash
# Install and configure hyprshell (Mission Control-style workspace overview + Alt+Tab switcher) on Omarchy (Hyprland).
#
# What it sets up:
#   1. Installs `hyprshell-bin` from the AUR if missing.
#   2. Writes ~/.config/hyprshell/config.ron (Super+Tab overview, Alt+Tab switcher).
#   3. Unbinds Omarchy's conflicting SUPER+TAB / ALT+TAB / ALT+SHIFT+TAB in ~/.config/hypr/bindings.lua.
#   4. Replaces 3-finger swipe Up (AI console) with hyprshell Overview in ~/.config/hypr/input.lua.
#   5. Enables and starts `hyprshell.service` for the user session.
#
# Usage:
#   ./setup-hyprshell.sh [--skip-install] [--skip-gesture]
#   ./setup-hyprshell.sh --revert

set -euo pipefail

CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
HYPR_BINDINGS="$CONFIG_HOME/hypr/bindings.lua"
HYPR_INPUT="$CONFIG_HOME/hypr/input.lua"
HYPRSHELL_CONFIG="$CONFIG_HOME/hyprshell/config.ron"

SKIP_INSTALL=false
SKIP_GESTURE=false
REVERT=false

BEGIN_MARKER="-- BEGIN omarchy-scripts: setup-hyprshell"
END_MARKER="-- END omarchy-scripts: setup-hyprshell"

usage() {
  cat <<'EOF'
Usage: setup-hyprshell.sh [OPTIONS]

Install and configure hyprshell (workspace overview + Alt+Tab window switcher)
on Omarchy (Hyprland).

Options:
  --skip-install   Skip installing hyprshell-bin from the AUR
  --skip-gesture   Skip replacing the 3-finger swipe Up gesture
  --revert         Remove changes managed by this script and disable hyprshell
  -h, --help       Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --skip-install)
      SKIP_INSTALL=true
      shift
      ;;
    --skip-gesture)
      SKIP_GESTURE=true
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

if [[ "$REVERT" == true ]]; then
  if command -v systemctl >/dev/null 2>&1 && systemctl --user list-unit-files hyprshell.service >/dev/null 2>&1; then
    systemctl --user disable --now hyprshell.service || true
    echo "Disabled and stopped hyprshell.service"
  fi

  if [[ -f "$HYPR_BINDINGS" ]]; then
    cp "$HYPR_BINDINGS" "${HYPR_BINDINGS}.bak.$(date +%s)"
    strip_managed_block "$HYPR_BINDINGS"
    echo "Removed managed hyprshell unbinds from $HYPR_BINDINGS"
  fi

  if [[ -f "$HYPR_INPUT" ]]; then
    cp "$HYPR_INPUT" "${HYPR_INPUT}.bak.$(date +%s)"
    strip_managed_block "$HYPR_INPUT"
    echo "Removed managed hyprshell gesture from $HYPR_INPUT"
  fi

  reload_hyprland
  echo "Reverted hyprshell configuration (config left at $HYPRSHELL_CONFIG)."
  exit 0
fi

# 1. Install hyprshell-bin from AUR if missing.
if [[ "$SKIP_INSTALL" == false ]] && ! command -v hyprshell >/dev/null 2>&1; then
  echo "Installing hyprshell-bin from AUR..."
  if command -v omarchy >/dev/null 2>&1; then
    omarchy pkg aur add hyprshell-bin
  elif command -v yay >/dev/null 2>&1; then
    yay -S --needed --noconfirm hyprshell-bin
  elif command -v paru >/dev/null 2>&1; then
    paru -S --needed --noconfirm hyprshell-bin
  else
    echo "Error: No AUR helper (omarchy, yay, or paru) found to install hyprshell-bin." >&2
    exit 1
  fi
fi

# 2. Write ~/.config/hyprshell/config.ron (backing up any existing file).
mkdir -p "$(dirname "$HYPRSHELL_CONFIG")"
if [[ -f "$HYPRSHELL_CONFIG" ]]; then
  cp "$HYPRSHELL_CONFIG" "${HYPRSHELL_CONFIG}.bak.$(date +%s)"
fi

cat > "$HYPRSHELL_CONFIG" <<'EOF'
(
    version: 3,
    windows: (
        scale: 8.5,
        items_per_row: 5,
        overview: (
            key: "tab",
            modifier: "super",
            filter_by: [],
            hide_filtered: false,
            launcher: (
                launch_modifier: "ctrl",
                width: 650,
                max_items: 5,
                show_when_empty: false,
                plugins: (
                    applications: (
                        run_cache_weeks: 8,
                        show_execs: false,
                        show_actions_submenu: false,
                    ),
                    terminal: None,
                    shell: None,
                    websearch: None,
                    calc: None,
                    path: None,
                    actions: None,
                ),
            ),
        ),
        switch: (
            modifier: "alt",
            filter_by: [],
            switch_workspaces: false,
            exclude_special_workspaces: ".*",
        ),
    ),
)
EOF

if command -v hyprshell >/dev/null 2>&1; then
  hyprshell -c "$HYPRSHELL_CONFIG" config check >/dev/null
fi

# 3. Unbind conflicting Omarchy defaults in ~/.config/hypr/bindings.lua.
mkdir -p "$(dirname "$HYPR_BINDINGS")"
if [[ -f "$HYPR_BINDINGS" ]]; then
  cp "$HYPR_BINDINGS" "${HYPR_BINDINGS}.bak.$(date +%s)"
  strip_managed_block "$HYPR_BINDINGS"
else
  touch "$HYPR_BINDINGS"
fi

bindings_block="$(cat <<EOF
$BEGIN_MARKER
-- Let hyprshell own Super+Tab (workspace overview) and Alt+Tab (window switcher).
-- Replaces Omarchy defaults: SUPER+TAB (Next workspace), ALT+TAB / ALT+SHIFT+TAB (Cycle windows).
hl.unbind("SUPER + TAB")
hl.unbind("ALT + TAB")
hl.unbind("ALT + SHIFT + TAB")
$END_MARKER
EOF
)"

tmp_bindings="$(mktemp)"
{
  cat "$HYPR_BINDINGS"
  printf '\n%s\n' "$bindings_block"
} > "$tmp_bindings"
mv "$tmp_bindings" "$HYPR_BINDINGS"

# 4. Replace 3-finger swipe Up with hyprshell Overview in ~/.config/hypr/input.lua.
if [[ "$SKIP_GESTURE" == false ]]; then
  mkdir -p "$(dirname "$HYPR_INPUT")"
  if [[ -f "$HYPR_INPUT" ]]; then
    cp "$HYPR_INPUT" "${HYPR_INPUT}.bak.$(date +%s)"
    strip_managed_block "$HYPR_INPUT"
  else
    touch "$HYPR_INPUT"
  fi

  gesture_block="$(cat <<EOF
$BEGIN_MARKER
-- Replace 3-finger swipe Up (was: AI console / qconsole) with hyprshell Overview.
hl.gesture({ fingers = 3, direction = "up", action = "unset" })
hl.gesture({ fingers = 3, direction = "up", action = function() hl.exec_cmd("hyprshell socat '\"OpenOverview\"'") end })
$END_MARKER
EOF
)"

  tmp_input="$(mktemp)"
  {
    cat "$HYPR_INPUT"
    printf '\n%s\n' "$gesture_block"
  } > "$tmp_input"
  mv "$tmp_input" "$HYPR_INPUT"
fi

# 5. Reload Hyprland and enable/start hyprshell daemon.
reload_hyprland

if command -v systemctl >/dev/null 2>&1 && [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
  systemctl --user enable --now hyprshell.service
  echo "Enabled and started hyprshell.service"
fi

echo "Configured hyprshell:"
echo "  Super + Tab          -> Workspace & window overview"
echo "  Alt + Tab            -> Window switcher"
if [[ "$SKIP_GESTURE" == false ]]; then
  echo "  3-finger swipe Up    -> Workspace & window overview"
fi
