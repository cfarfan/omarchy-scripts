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

### `setup-omarchy-spaces.sh`

Sets up [omarchy-spaces](https://github.com/cfarfan/omarchy-spaces) and its companions, so every one
of these comes from its own repo and updates with a rerun:

1. **omarchy-spaces** (Hyprland Lua modules), cloned into `~/.config/hypr/omarchy-spaces` and loaded
   from `hyprland.lua`: full screen in its own Space (`Super + F` and the titlebar's maximize
   button), Snap (drag to edges and corners, `Super + Ctrl + Alt + arrows`), four-finger gestures
   (left/right switch Spaces, up opens Mission Control) and three titlebar buttons.
2. **Shell plugins**, added with `omarchy plugin add` and enabled:
   [omarchy-expose](https://github.com/cfarfan/omarchy-expose) (Mission Control),
   [omarchy-fullscreen-bar](https://github.com/cfarfan/omarchy-fullscreen-bar) (title bar on
   full-screen windows) and [omarchy-snap-preview](https://github.com/cfarfan/omarchy-snap-preview)
   (Snap preview box).
3. **[hypr-dragevents](https://github.com/cfarfan/hypr-dragevents)**, built from source into
   `~/.local/share/hypr-dragevents/`, with a post-update hook that rebuilds it after Hyprland
   updates. Needs `g++` and `pkg-config` (`base-devel`); without them Snap falls back to watching
   window movement.
4. **Floating** as the default workspace layout (`omarchy hyprland workspace layout default`).

#### Usage

```bash
# Set up or update everything
./setup-omarchy-spaces.sh

# Without building hypr-dragevents, or without changing the default layout
./setup-omarchy-spaces.sh --skip-dragevents --keep-layout

# Revert: unload the modules, disable the plugins, remove the hook, restore the layout
./setup-omarchy-spaces.sh --revert
```

#### Files modified

- `~/.config/hypr/hyprland.lua` (backed up before editing; managed blocks)
- `~/.config/hypr/omarchy-spaces/` (git clone)
- `~/.config/omarchy/plugins/cfarfan.expose`, `cfarfan.fullscreen-bar`, `cfarfan.snap-preview` (git clones)
- `~/src/hypr-dragevents/` (git clone) and `~/.local/share/hypr-dragevents/dragevents.so`
- `~/.config/omarchy/hooks/post-update.d/dragevents-rebuild.sh`
- `~/.local/state/omarchy/workspace-layouts/default.lua` (through `omarchy hyprland workspace layout default`)

### `setup-omarchy-glossy-theme.sh`

Sets up [omarchy-glossy-theme](https://github.com/cfarfan/omarchy-glossy-theme), a look that works
with any Omarchy theme:

1. **Rounded windows** (12 px, smooth corners), **soft shadows** and a **hairline border** in the
   theme's colours, from the module cloned into `~/.config/hypr/omarchy-glossy-theme` and loaded
   from `hyprland.lua` after `hypr.looknfeel`.
2. **Frosted glass** behind the bar, dock, menus, notifications and the Exposé, full-screen bar and
   Snap preview overlays. The bar is switched to `glassy` (`omarchy bar background`), and the
   dock's glassy shelf is turned on (`auto`) if it's off.
3. **See-through popups**: bar flyouts and plugin popup cards, menus, the launcher,
   notifications, tooltips and the polkit prompt, through the module's `shell.toml`, linked to
   `~/.config/omarchy/shell.toml`. An existing file there is moved aside and restored on revert.

#### Usage

```bash
# Set up or update
./setup-omarchy-glossy-theme.sh

# Without touching the bar and dock backgrounds
./setup-omarchy-glossy-theme.sh --keep-bar

# Revert: unload the module, restore shell.toml and the bar and dock backgrounds
./setup-omarchy-glossy-theme.sh --revert
```

#### Files modified

- `~/.config/hypr/hyprland.lua` (backed up before editing; managed block)
- `~/.config/hypr/omarchy-glossy-theme/` (git clone)
- `~/.config/omarchy/shell.toml` (symlink to the module's `shell.toml`; a previous file is kept in
  `~/.local/state/omarchy-scripts/`)
- The bar and dock backgrounds, through `omarchy bar background` and `omarchy dock background`

### `setup-whitesur-icons.sh`

Sets up the [WhiteSur icon theme](https://github.com/vinceliuice/WhiteSur-icon-theme), macOS Big
Sur style app icons:

1. **Installs WhiteSur** with its own installer into `~/.local/share/icons`, from a clone in
   `~/src/WhiteSur-icon-theme` (no root needed). Running it again updates it.
2. **Uses `WhiteSur-dark`** for GTK apps (`gsettings`) and for the Omarchy shell's dock, launcher
   and Exposé (`~/.config/qtengine/config.json`).
3. **Switches Omarchy's icon set to Original**, so apps WhiteSur doesn't cover (Omarchy's own apps,
   some web apps) keep their own icons instead of flat, theme-tinted ones.

Changing Omarchy themes doesn't reset any of this. Restart open apps to see their new icons.

#### Usage

```bash
# Set up or update
./setup-whitesur-icons.sh

# Another accent (purple, pink, red, orange, yellow, green, grey, nord), or the light version
./setup-whitesur-icons.sh --color purple --light

# Keep Omarchy's icon set for the apps WhiteSur doesn't cover
./setup-whitesur-icons.sh --keep-icon-set

# Revert: restore the previous icon themes and Omarchy icon set
./setup-whitesur-icons.sh --revert
```

#### Files modified

- `~/.local/share/icons/WhiteSur*` (installed theme; remove with
  `~/src/WhiteSur-icon-theme/install.sh --remove`)
- `~/src/WhiteSur-icon-theme/` (git clone)
- `~/.config/qtengine/config.json` (backed up before editing; `theme.iconTheme`)
- The GTK icon theme (`gsettings`) and Omarchy's icon set (`omarchy icons set`); the previous values
  are kept in `~/.local/state/omarchy-scripts/`
