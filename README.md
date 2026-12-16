# omarchy-scripts

Personal setup and fix scripts for [Omarchy](https://omarchy.org/) (Arch Linux + Hyprland).

## Scripts

### `fix-keyboard-timing.sh`

Fixes two common keyboard timing differences when coming from macOS:

1. **Accidental repeated letters (`aa`)**: Raises `repeat_delay` (default `550` ms) and lowers `repeat_rate` (default `25`/s) from Omarchy's aggressive defaults (`250` ms / `40`/s).
2. **Two uppercase letters when toggling Caps Lock / Bloq Mayús (`AB` instead of `Ab`)**: Installs a user-space XKB option (`custom:caps_unlock_on_press`) using `LockMods(modifiers = Lock, unlockOnPress = true)` so Caps Lock turns off immediately on key press instead of waiting for key release, while keeping Omarchy's `Shift + Caps Lock` compose key.

#### Usage

```bash
# Apply with defaults (repeat_delay=550ms, repeat_rate=25/s)
./fix-keyboard-timing.sh

# Customize repeat delay and rate
./fix-keyboard-timing.sh --delay 600 --rate 20

# Revert changes
./fix-keyboard-timing.sh --revert
```

#### Files modified

- `~/.config/xkb/rules/evdev`
- `~/.config/xkb/symbols/custom`
- `~/.config/hypr/input.lua` (backed up before editing)

### `fix-us-international.sh`

Enables the **US International (`us` / `intl`)** keyboard variant in Hyprland, which `omarchy setup keyboard` does not list. Lets you type Spanish/European accents directly with dead keys (`'` + `a` → `á`, `~` + `n` → `ñ`, `'` + `Space` → `'`).

#### Usage

```bash
# Enable US International with dead keys (kb_layout="us", kb_variant="intl")
./fix-us-international.sh

# Use AltGr variant instead (' types normally; Right Alt + a/e/i/o/u/n -> á/é/í/ó/ú/ñ)
./fix-us-international.sh --variant altgr-intl

# Revert changes
./fix-us-international.sh --revert
```

#### Files modified

- `~/.config/hypr/input.lua` (backed up before editing)
