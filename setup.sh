#!/usr/bin/env bash
# Interactive launcher for omarchy-scripts.
#
# Usage:
#   ./setup.sh            # Interactively pick scripts to apply
#   ./setup.sh --all      # Apply all scripts
#   ./setup.sh --revert   # Interactively pick scripts to revert

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

RUN_ALL=false
REVERT=false

usage() {
  cat <<'EOF'
Usage: setup.sh [OPTIONS]

Interactive menu to apply or revert Omarchy setup/fix scripts.

Options:
  --all      Apply all scripts without prompting
  --revert   Interactively choose scripts to revert
  -h, --help Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --all)
      RUN_ALL=true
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
  echo "Error: Do not run setup.sh with sudo (scripts edit files under \$HOME/.config)." >&2
  echo "Run it as your regular user; individual scripts will prompt for sudo only when needed." >&2
  exit 1
fi

SCRIPTS=(
  "fix-keyboard-timing.sh|Keyboard timing — macOS-like key repeat & instant Caps Lock unlock"
  "fix-us-international.sh|US International layout — dead keys for Spanish/European accents (us/intl)"
  "fix-asus-rog-g16.sh|ASUS ROG Zephyrus G16 — Fn keys, Aura RGB unlock, ROG Control Center & OLED backlight"
  "setup-omarchy-spaces.sh|omarchy-spaces — full screen in its own Space, Snap, 4-finger gestures, Mission Control"
  "setup-omarchy-glossy-theme.sh|omarchy-glossy-theme — rounded windows, soft shadows, frosted bar, dock and menus"
  "setup-whitesur-icons.sh|WhiteSur icons — macOS Big Sur style app icons for GTK apps, the dock and launcher"
)

selected_files=()

if [[ "$RUN_ALL" == true ]]; then
  for entry in "${SCRIPTS[@]}"; do
    selected_files+=("${entry%%|*}")
  done
else
  action_label="apply"
  [[ "$REVERT" == true ]] && action_label="revert"

  if command -v gum >/dev/null 2>&1; then
    labels=()
    for entry in "${SCRIPTS[@]}"; do
      labels+=("${entry#*|}")
    done

    mapfile -t chosen < <(
      gum choose --no-limit \
        --header "Select omarchy-scripts to ${action_label} (Space to toggle, Enter to confirm):" \
        "${labels[@]}" || true
    )

    for pick in "${chosen[@]}"; do
      for entry in "${SCRIPTS[@]}"; do
        if [[ "${entry#*|}" == "$pick" ]]; then
          selected_files+=("${entry%%|*}")
          break
        fi
      done
    done
  else
    echo "Select omarchy-scripts to ${action_label} (space-separated numbers, or 'a' for all):"
    for i in "${!SCRIPTS[@]}"; do
      printf "  %d) %s\n" "$((i + 1))" "${SCRIPTS[$i]#*|}"
    done
    read -r -p "> " reply
    if [[ "$reply" == "a" || "$reply" == "A" ]]; then
      for entry in "${SCRIPTS[@]}"; do
        selected_files+=("${entry%%|*}")
      done
    else
      for token in $reply; do
        if [[ "$token" =~ ^[0-9]+$ ]] && (( token >= 1 && token <= ${#SCRIPTS[@]} )); then
          selected_files+=("${SCRIPTS[$((token - 1))]%%|*}")
        fi
      done
    fi
  fi
fi

if (( ${#selected_files[@]} == 0 )); then
  echo "No scripts selected. Nothing to do."
  exit 0
fi

failed=()
for script in "${selected_files[@]}"; do
  echo
  echo "============================================================"
  if [[ "$REVERT" == true ]]; then
    echo "Reverting: $script"
    echo "============================================================"
    if ! "$SCRIPT_DIR/$script" --revert; then
      failed+=("$script")
    fi
  else
    echo "Running: $script"
    echo "============================================================"
    if ! "$SCRIPT_DIR/$script"; then
      failed+=("$script")
    fi
  fi
done

echo
echo "============================================================"
if (( ${#failed[@]} == 0 )); then
  echo "All selected scripts completed successfully."
else
  echo "Finished with errors in: ${failed[*]}" >&2
  exit 1
fi
