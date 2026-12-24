#!/usr/bin/env bash
# Set up omarchy-spaces and its companion plugins on Omarchy (Hyprland).
#
# What it sets up:
#   - omarchy-spaces (Hyprland Lua modules): full screen in its own Space,
#     Snap (drag to edges and corners), four-finger gestures, three titlebar
#     buttons. Cloned into ~/.config/hypr/omarchy-spaces and loaded from
#     ~/.config/hypr/hyprland.lua.
#   - Omarchy shell plugins: omarchy-expose (Mission Control),
#     omarchy-fullscreen-bar (title bar on full-screen windows) and
#     omarchy-snap-preview (Snap preview box).
#   - hypr-dragevents (Hyprland plugin, built from source) so Snap knows when a
#     drag ends, plus a post-update hook that rebuilds it after Hyprland updates.
#   - Floating as the default workspace layout.
#
# Usage:
#   ./setup-omarchy-spaces.sh [--skip-dragevents] [--keep-layout]
#   ./setup-omarchy-spaces.sh --revert

set -euo pipefail

CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
HYPR_MAIN="$CONFIG_HOME/hypr/hyprland.lua"
SPACES_DIR="$CONFIG_HOME/hypr/omarchy-spaces"
PLUGINS_DIR="$CONFIG_HOME/omarchy/plugins"
DRAGEVENTS_DIR="$HOME/src/hypr-dragevents"
DRAGEVENTS_HOOK="$CONFIG_HOME/omarchy/hooks/post-update.d/dragevents-rebuild.sh"
LAYOUT_STATE="$STATE_HOME/omarchy-scripts/omarchy-spaces-previous-layout"

GITHUB="https://github.com/cfarfan"
SPACES_URL="$GITHUB/omarchy-spaces.git"
DRAGEVENTS_URL="$GITHUB/hypr-dragevents.git"
# plugin id|repo
PLUGINS=(
  "cfarfan.expose|omarchy-expose"
  "cfarfan.fullscreen-bar|omarchy-fullscreen-bar"
  "cfarfan.snap-preview|omarchy-snap-preview"
)

MARKER="omarchy-scripts: setup-omarchy-spaces"
# block name|line in hyprland.lua it goes after|modules it loads
BLOCKS=(
  "gestures|require(\"hypr.input\")|gestures"
  "titlebars|require(\"hypr.looknfeel\")|titlebars"
  "windows|require(\"hypr.autostart\")|fullscreen snap"
)

SKIP_DRAGEVENTS=false
KEEP_LAYOUT=false
REVERT=false

usage() {
  cat <<'EOF'
Usage: setup-omarchy-spaces.sh [OPTIONS]

Install omarchy-spaces (full screen in its own Space, Snap, gestures, titlebar
buttons) and its companion plugins, and load it from Hyprland.

Options:
  --skip-dragevents   Don't build hypr-dragevents (Snap then watches window
                      movement instead of drag events)
  --keep-layout       Don't make floating the default workspace layout
  --revert            Unload omarchy-spaces, disable its plugins, remove the
                      rebuild hook and restore the previous default layout
                      (downloaded repos are left in place)
  -h, --help          Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --skip-dragevents)
      SKIP_DRAGEVENTS=true
      shift
      ;;
    --keep-layout)
      KEEP_LAYOUT=true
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

# Remove every managed block, and any plain require of the modules, so the
# blocks are the only place they load from.
strip_managed() {
  local tmp
  tmp="$(mktemp)"
  awk -v marker="$MARKER" '
    index($0, "-- BEGIN " marker) == 1 { skip = 1; next }
    index($0, "-- END " marker) == 1 { skip = 0; next }
    skip { next }
    /^require\("hypr\.omarchy-spaces\.[a-z]+"\)$/ { next }
    { print }
  ' "$HYPR_MAIN" > "$tmp"
  mv "$tmp" "$HYPR_MAIN"
}

insert_blocks() {
  local entry name anchor modules block tmp module
  for entry in "${BLOCKS[@]}"; do
    IFS='|' read -r name anchor modules <<<"$entry"
    block="-- BEGIN $MARKER ($name)"$'\n'
    for module in $modules; do
      block+="require(\"hypr.omarchy-spaces.$module\")"$'\n'
    done
    block+="-- END $MARKER ($name)"

    tmp="$(mktemp)"
    if grep -qxF "$anchor" "$HYPR_MAIN"; then
      awk -v anchor="$anchor" -v block="$block" '
        { print }
        $0 == anchor && !done { print block; done = 1 }
      ' "$HYPR_MAIN" > "$tmp"
    else
      # Without the usual line to follow, load it at the end.
      echo "Warning: '$anchor' not found in $HYPR_MAIN; loading $name at the end." >&2
      { cat "$HYPR_MAIN"; printf '\n%s\n' "$block"; } > "$tmp"
    fi
    mv "$tmp" "$HYPR_MAIN"
  done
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

restart_shell() {
  if [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
    echo "Restarting the Omarchy shell..."
    omarchy restart shell >/dev/null 2>&1 || true
  fi
}

# Clone a repo, or fast-forward it when it's already there.
fetch_repo() {
  local url="$1" dir="$2"
  if [[ -d "$dir/.git" ]]; then
    echo "Updating $dir"
    git -C "$dir" pull --ff-only --quiet
  elif [[ -e "$dir" ]]; then
    echo "Error: $dir exists but is not a git repository; move it away first." >&2
    exit 1
  else
    echo "Cloning $url"
    mkdir -p "$(dirname "$dir")"
    git clone --quiet "$url" "$dir"
  fi
}

if [[ "$REVERT" == true ]]; then
  cp "$HYPR_MAIN" "${HYPR_MAIN}.bak.$(date +%s)"
  strip_managed
  echo "Removed omarchy-spaces from $HYPR_MAIN"

  for entry in "${PLUGINS[@]}"; do
    id="${entry%%|*}"
    if [[ -d "$PLUGINS_DIR/$id" ]]; then
      omarchy plugin disable "$id" >/dev/null 2>&1 && echo "Disabled $id" || true
    fi
  done

  if [[ -f "$DRAGEVENTS_HOOK" ]]; then
    rm -f "$DRAGEVENTS_HOOK"
    echo "Removed $DRAGEVENTS_HOOK"
  fi

  if [[ -f "$LAYOUT_STATE" ]]; then
    previous="$(cat "$LAYOUT_STATE")"
    if [[ "$previous" =~ ^(dwindle|floating|scrolling)$ ]]; then
      omarchy hyprland workspace layout default "$previous" >/dev/null
      echo "Restored the default workspace layout: $previous"
    fi
    rm -f "$LAYOUT_STATE"
  fi

  reload_hyprland
  restart_shell
  echo "Reverted omarchy-spaces. The downloaded repos are still in:"
  echo "  $SPACES_DIR"
  echo "  $DRAGEVENTS_DIR"
  for entry in "${PLUGINS[@]}"; do echo "  $PLUGINS_DIR/${entry%%|*}"; done
  exit 0
fi

# 1. The Hyprland Lua modules.
fetch_repo "$SPACES_URL" "$SPACES_DIR"

# 2. The shell plugins.
for entry in "${PLUGINS[@]}"; do
  id="${entry%%|*}"
  repo="${entry#*|}"
  if [[ -d "$PLUGINS_DIR/$id/.git" ]]; then
    echo "Updating plugin $id"
    omarchy plugin update "$id" --yes >/dev/null
  elif [[ -e "$PLUGINS_DIR/$id" ]]; then
    echo "Error: $PLUGINS_DIR/$id exists but is not a git repository; move it away first." >&2
    exit 1
  else
    echo "Adding plugin $id"
    omarchy plugin add "$GITHUB/$repo.git" --yes >/dev/null
  fi
  omarchy plugin enable "$id" >/dev/null
  echo "Enabled $id"
done

# 3. hypr-dragevents, so Snap knows when a drag ends.
if [[ "$SKIP_DRAGEVENTS" == false ]]; then
  missing=()
  for cmd in g++ pkg-config; do
    command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
  done
  if (( ${#missing[@]} > 0 )) || ! pkg-config --exists hyprland 2>/dev/null; then
    echo "Warning: can't build hypr-dragevents (missing: ${missing[*]:-Hyprland headers})." >&2
    echo "Snap will watch window movement instead. Install base-devel and rerun to build it." >&2
  else
    fetch_repo "$DRAGEVENTS_URL" "$DRAGEVENTS_DIR"
    built_for="${XDG_DATA_HOME:-$HOME/.local/share}/hypr-dragevents/built-for"
    if [[ -f "$built_for" && "$(cat "$built_for")" == "$(pkg-config --modversion hyprland)" ]]; then
      echo "hypr-dragevents is already built for this Hyprland"
    else
      echo "Building hypr-dragevents..."
      "$DRAGEVENTS_DIR/build.sh" >/dev/null
    fi
    mkdir -p "$(dirname "$DRAGEVENTS_HOOK")"
    install -m 755 "$DRAGEVENTS_DIR/post-update-hook.sh" "$DRAGEVENTS_HOOK"
    echo "Installed the rebuild hook: $DRAGEVENTS_HOOK"
  fi
fi

# 4. Load the modules from hyprland.lua.
cp "$HYPR_MAIN" "${HYPR_MAIN}.bak.$(date +%s)"
strip_managed
insert_blocks
echo "Loaded omarchy-spaces from $HYPR_MAIN"

# 5. Floating by default: Snap and the titlebar buttons are for floating windows.
if [[ "$KEEP_LAYOUT" == false ]]; then
  current="$(omarchy hyprland workspace layout default)"
  if [[ "$current" != "floating" ]]; then
    mkdir -p "$(dirname "$LAYOUT_STATE")"
    [[ -f "$LAYOUT_STATE" ]] || printf '%s\n' "$current" > "$LAYOUT_STATE"
    omarchy hyprland workspace layout default floating >/dev/null
    echo "Default workspace layout: floating (was $current)"
  else
    echo "Default workspace layout is already floating"
  fi
fi

reload_hyprland
restart_shell

echo
echo "omarchy-spaces is set up:"
echo "  Super + F / maximize button   full screen in its own Space"
echo "  drag to an edge or corner     Snap (Super + Ctrl + Alt + arrows from the keyboard)"
echo "  four fingers left / right     switch Spaces"
echo "  four fingers up               Mission Control"
