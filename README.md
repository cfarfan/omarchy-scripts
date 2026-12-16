# omarchy-scripts

Personal setup and fix scripts for [Omarchy](https://omarchy.org/) (Arch Linux + Hyprland).

> **Note:** Run all scripts as your regular user (do **not** prefix with `sudo`). Scripts that touch system files prompt for `sudo` internally only when needed.

## Quick Start

Run the interactive launcher to pick which scripts to apply (or revert):

```bash
./setup.sh            # Interactive checklist (uses gum)
./setup.sh --all      # Run all scripts
./setup.sh --revert   # Interactively revert selected scripts
```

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

### `fix-asus-rog-g16.sh`

Fixes ASUS ROG Zephyrus G16 (`GU605` series, Intel Arc + OLED) hardware quirks on Omarchy:

1. **Fn+F6 Screenshot key**: Rebinds `SUPER + SHIFT + S` (sent by the hardware Snipping Tool key, which Omarchy binds to Google Maps by default) and `XF86SelectiveScreenshot` to `omarchy-capture-screenshot`.
2. **Fn+F4 (Aura RGB), Fn+F5 (Fan/Power Profile), & ROG key**: Binds `XF86Launch3` to cycle `asusctl aura` modes, `XF86Launch4` to cycle `asusctl profile` (both with desktop notifications), and installs + binds `rog-control-center` to the ROG key (`XF86Launch1`).
3. **Keyboard RGB stuck white (HID LampArray lock)**: Installs a udev rule and helper (`/usr/local/bin/asus-rog-aura-unlock`) that sends HID feature reports `0x46`/`0x36` (`AutonomousMode=1`) to the `0B05:19B6` controller on boot so `asusctl` Aura commands take effect.
4. **OLED display brightness stuck at 100%**: Installs `/etc/modprobe.d/i915-backlight.conf` with `options i915 enable_dpcd_backlight=3` and rebuilds the initramfs via `omarchy-boot-rebuild` (requires a reboot to take effect).

#### Usage

```bash
# Apply all fixes (Fn keys, Aura LampArray unlock, OLED backlight)
./fix-asus-rog-g16.sh

# Apply only Fn-key bindings (no sudo required)
./fix-asus-rog-g16.sh --skip-backlight --skip-aura-unlock --skip-packages

# Use a different i915 DPCD backlight mode (e.g. 1 or 2)
./fix-asus-rog-g16.sh --dpcd-mode 1

# Revert changes
./fix-asus-rog-g16.sh --revert
```

#### Files modified

- `~/.config/hypr/bindings.lua` (backed up before editing)
- `/usr/local/bin/asus-rog-aura-unlock`
- `/etc/udev/rules.d/99-asus-rog-aura-unlock.rules`
- `/etc/modprobe.d/i915-backlight.conf` (triggers `omarchy-boot-rebuild`)

### `setup-hyprshell.sh`

Installs and configures [hyprshell](https://github.com/h3rmt/hyprshell) (successor to `hyprswitch`) for a Mission Control–style workspace overview and visual `Alt + Tab` window switcher:

- **`Super + Tab`** — Workspace & window overview (replaces Omarchy's default Next workspace)
- **`Alt + Tab`** — Visual window switcher (replaces Omarchy's default window cycling)
- **3-finger swipe Up** — Opens the workspace overview (replaces Omarchy's AI console gesture)

#### Usage

```bash
# Install hyprshell-bin, write config, update Hyprland binds/gestures, enable daemon
./setup-hyprshell.sh

# Skip AUR install or 3-finger gesture override
./setup-hyprshell.sh --skip-install --skip-gesture

# Revert changes and disable hyprshell.service
./setup-hyprshell.sh --revert
```

#### Files modified

- `~/.config/hyprshell/config.ron` (backed up before editing)
- `~/.config/hypr/bindings.lua` (backed up before editing)
- `~/.config/hypr/input.lua` (backed up before editing)
- Enables user systemd service `hyprshell.service`
