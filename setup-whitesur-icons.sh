#!/usr/bin/env bash
# Set up the WhiteSur icon theme (macOS Big Sur style) on Omarchy.
#
# What it sets up:
#   - WhiteSur, cloned into ~/src/WhiteSur-icon-theme and installed with its
#     own installer into ~/.local/share/icons (no root needed).
#   - WhiteSur-dark (or -light) for GTK apps (gsettings) and for the Omarchy
#     shell's dock, launcher and overlays (~/.config/qtengine/config.json).
#   - Omarchy's icon set switched to Original, so apps WhiteSur doesn't cover
#     keep their own icons instead of Omarchy's flat, theme-tinted ones.
#
# Usage:
#   ./setup-whitesur-icons.sh [--color VARIANT] [--light] [--keep-icon-set]
#   ./setup-whitesur-icons.sh --revert

set -euo pipefail

SRC_DIR="$HOME/src/WhiteSur-icon-theme"
REPO_URL="https://github.com/vinceliuice/WhiteSur-icon-theme.git"
ICONS_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/icons"
QTENGINE="${XDG_CONFIG_HOME:-$HOME/.config}/qtengine/config.json"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/omarchy-scripts"
GTK_STATE="$STATE_DIR/whitesur-icons-previous-gtk"
QT_STATE="$STATE_DIR/whitesur-icons-previous-qt"
SET_STATE="$STATE_DIR/whitesur-icons-previous-icon-set"

COLOR="default"
SHADE="dark"
KEEP_SET=false
REVERT=false

usage() {
  cat <<'EOF'
Usage: setup-whitesur-icons.sh [OPTIONS]

Install the WhiteSur icon theme (macOS Big Sur style) and use it for GTK apps
and the Omarchy shell (dock, launcher, Exposé).

Options:
  --color VARIANT   Accent for folders and symbols: default, purple, pink, red,
                    orange, yellow, green, grey or nord (default: default, blue)
  --light           Use the light version instead of the dark one
  --keep-icon-set   Keep Omarchy's own icon set (Papercraft, Arcade...) for the
                    apps WhiteSur doesn't cover, instead of switching to Original
  --revert          Restore the previous icon themes and Omarchy icon set
                    (WhiteSur stays installed; remove it with
                    ~/src/WhiteSur-icon-theme/install.sh --remove)
  -h, --help        Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --color)
      [[ $# -ge 2 ]] || { echo "Error: --color needs a value." >&2; exit 1; }
      COLOR="$2"
      shift 2
      ;;
    --light)
      SHADE="light"
      shift
      ;;
    --keep-icon-set)
      KEEP_SET=true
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

if [[ ! $COLOR =~ ^(default|blue|purple|pink|red|orange|yellow|green|grey|nord)$ ]]; then
  echo "Error: unknown color '$COLOR'." >&2
  exit 1
fi
[[ $COLOR == "blue" ]] && COLOR="default"

if [[ $EUID -eq 0 ]]; then
  echo "Error: Do not run this script with sudo (it installs into \$HOME)." >&2
  echo "Run it as your regular user." >&2
  exit 1
fi

for cmd in git gsettings jq omarchy; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "Error: '$cmd' is required." >&2
    exit 1
  fi
done

# Remember a setting once, before the first change, so --revert restores it.
remember() {
  local file="$1" value="$2"
  mkdir -p "$STATE_DIR"
  [[ -f "$file" ]] || printf '%s\n' "$value" > "$file"
}

qt_icon_theme() {
  [[ -f "$QTENGINE" ]] && jq -r '.theme.iconTheme // empty' "$QTENGINE" || true
}

set_qt_icon_theme() {
  [[ -f "$QTENGINE" ]] || return 0
  local tmp
  cp "$QTENGINE" "${QTENGINE}.bak.$(date +%s)"
  tmp="$(mktemp)"
  jq --arg t "$1" '.theme.iconTheme = $t' "$QTENGINE" > "$tmp"
  mv "$tmp" "$QTENGINE"
}

gtk_icon_theme() {
  gsettings get org.gnome.desktop.interface icon-theme | tr -d "'"
}

restart_shell() {
  if [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
    echo "Restarting the Omarchy shell..."
    omarchy restart shell >/dev/null 2>&1 || true
  fi
}

if [[ "$REVERT" == true ]]; then
  if [[ -f "$GTK_STATE" ]]; then
    gsettings set org.gnome.desktop.interface icon-theme "$(cat "$GTK_STATE")"
    echo "GTK icon theme: $(cat "$GTK_STATE")"
    rm -f "$GTK_STATE"
  fi
  if [[ -f "$QT_STATE" ]]; then
    set_qt_icon_theme "$(cat "$QT_STATE")"
    echo "Shell icon theme: $(cat "$QT_STATE")"
    rm -f "$QT_STATE"
  fi
  if [[ -f "$SET_STATE" ]]; then
    omarchy icons set "$(cat "$SET_STATE")" >/dev/null
    echo "Omarchy icon set: $(cat "$SET_STATE")"
    rm -f "$SET_STATE"
  fi
  restart_shell
  echo "Reverted. WhiteSur is still installed in $ICONS_DIR;"
  echo "remove it with: $SRC_DIR/install.sh --remove"
  exit 0
fi

# 1. Get or update WhiteSur.
if [[ -d "$SRC_DIR/.git" ]]; then
  echo "Updating $SRC_DIR"
  git -C "$SRC_DIR" pull --ff-only --quiet
elif [[ -e "$SRC_DIR" ]]; then
  echo "Error: $SRC_DIR exists but is not a git repository; move it away first." >&2
  exit 1
else
  echo "Cloning $REPO_URL"
  mkdir -p "$(dirname "$SRC_DIR")"
  git clone --quiet --depth 1 "$REPO_URL" "$SRC_DIR"
fi

# 2. Install it for this user.
echo "Installing WhiteSur ($COLOR) into $ICONS_DIR"
(cd "$SRC_DIR" && ./install.sh --dest "$ICONS_DIR" --theme "$COLOR" >/dev/null)

THEME="WhiteSur"
[[ $COLOR != "default" ]] && THEME="WhiteSur-$COLOR"
THEME="$THEME-$SHADE"
if [[ ! -f "$ICONS_DIR/$THEME/index.theme" ]]; then
  echo "Error: the installer did not create $ICONS_DIR/$THEME." >&2
  exit 1
fi

# 3. Use it for GTK apps and the shell.
remember "$GTK_STATE" "$(gtk_icon_theme)"
gsettings set org.gnome.desktop.interface icon-theme "$THEME"
echo "GTK icon theme: $THEME"

if [[ -f "$QTENGINE" ]]; then
  remember "$QT_STATE" "$(qt_icon_theme)"
  set_qt_icon_theme "$THEME"
  echo "Shell icon theme: $THEME"
else
  echo "Warning: $QTENGINE not found; the shell keeps its icon theme." >&2
fi

# 4. Apps WhiteSur doesn't cover keep their own icons.
if [[ "$KEEP_SET" == false ]]; then
  current_set="$(omarchy icons current | tr '[:upper:]' '[:lower:]' | tr ' ' '-')"
  if [[ "$current_set" != "original" ]]; then
    remember "$SET_STATE" "$current_set"
    omarchy icons set original >/dev/null
    echo "Omarchy icon set: Original (was $current_set)"
  fi
fi

restart_shell

echo
echo "WhiteSur icons are set up ($THEME). Restart open apps to see their new icons."
