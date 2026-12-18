<p align="center"><img src="Resources/banner.png" alt="Dokko" width="100%"></p>

# Dokko

Dokko is a fully themeable dock for macOS, built with Swift and SwiftUI (macOS 13+).

macOS doesn't let you change the color or shape of the real Dock. Instead, Dokko draws its own
dock window at the bottom of the screen and sets the real Dock to autohide with a huge delay, so
it stays out of sight. When Dokko quits, the real Dock is restored.

## Install

Download the latest `Dokko-vX.Y-macos-universal.zip` from
[Releases](https://github.com/ekoppen/dokko/releases), unzip it and move `Dokko.app` to
Applications. The app isn't notarized, so the first time, right-click it and choose **Open**
(or run `xattr -dr com.apple.quarantine /Applications/Dokko.app`).

Dokko lives in the menu bar. Updates can be installed from the menu bar icon or from
Settings > General. Every release is signed: Dokko only installs an update whose signature
matches, so a damaged or false download is refused. Stable versions are tagged `vX.Y`; test
versions (`vX.Y-beta.N`) are only offered when Settings > General > Test versions is on.

## Uninstall

Quit Dokko from the menu bar icon (this puts the real Dock back), then move `Dokko.app` to the
Trash. Settings are in `~/.config/dokko` and `~/Library/Preferences/nl.doorkoppen.dokko.plist`;
tokens are in the Keychain under "Dokko".

## Features

- **Welcome tour:** on first launch a short setup (dock on/off, screen edge, theme, extras,
  permissions). Open it again from the menu bar icon > Welcome tour.
- **Groups:** combine apps into a single icon (click to expand). Set up via Settings > Groups or by
  right-clicking an app.
- **Context menu:** open, show in Finder, hide/quit, add to a group, pin or remove from the dock
  (inside Dokko only; the real Dock is left untouched). Drag an app out of the dock to remove it,
  or drag it along the dock to reorder.
- **Downloads, Trash, clipboard history and recent apps:** switch each on or off in Settings >
  General, with the number of recent apps to show. The clipboard history keeps the last 20 texts
  in memory only and skips secrets from password managers.
- **Notification badges:** unread counts (like mail) on icons in the dock and the overview, read
  from the real Dock (needs Accessibility).
- **Overview:** a launcher on a hotkey, as a window or full screen, with its own look and
  background. Tabs (rename, reorder, own color or picture per tab) show your apps, tiles, a free
  grid of widgets you drag into place, websites (added by hand or imported from a Safari or
  Chrome bookmark folder or an exported bookmarks file) or a web page such as a Home Assistant
  dashboard, shown without Home Assistant's sidebar if you like. Tab switches tabs, the arrow
  keys and Return pick an item.
- **Laptop and Screen Sharing:** on a laptop's own screen, or in a Screen Sharing session, Dokko
  can hide its dock (Settings > General > Laptop). Bring it in by pushing the pointer against
  the screen edge, or with a hotkey; the overview hotkey works too. A herdr agents tile then shows
  its status in the menu bar.
- **Themes:** shape, color, gradient, glass blur, border, shadow, padding, icon shape, labels.
  You can also hide the background so only the icons remain.
- **Screen edge:** bottom, left or right. A vertical dock has the same magnification, background
  shapes and labels.
- **Position and width:** free vertical (even negative, partly below the screen edge) and
  horizontal position, and an optional fixed width with horizontal scrolling.
- **Hover:** smooth magnification like the real Dock, glow behind the icon, dimming of other icons.
- **Animation:** spring settings, bounce when launching an app, fade when hiding.
- **Other apps' windows:** keep space free (windows are moved/shrunk above the dock) or smart-hide
  the dock when a window covers it. The dock also hides for full-screen apps.
- **Palettes:** nine built-in palettes (Catppuccin, Gruvbox, Tokyo Night, Nord, ...), a palette
  from your wallpaper, and automatically following the wallpaper.
- **Tiles (second dock):** small live tiles left and right of the dock, or at the screen edge:
  Home Assistant sensors, shell commands, JSON from a URL, VPN status, CPU/memory/battery/disk,
  Claude Code usage, herdr agents, clock and weather. Any tile can be a button (open a folder, connect to a
  server, open a URL, run a command, trigger a Home Assistant action) with an optional global
  hotkey. Icons can be SF Symbols or Material Design Icons (`mdi:name`).
- **Quick input fields:** "Go to folder" and "Connect to server" tiles open a Spotlight-style
  input field, also via a hotkey. Tab completes paths, and the arrow keys pick a recent place.
- **Desktops (Spaces):** every desktop can have its own theme and hide apps (Settings > General,
  or right-click an app > "Hide on this desktop").
- **Themes as files:** JSON in `~/.config/dokko/themes`, handy for your dotfiles.
- **Tips:** the key help and explanations in settings and the overview can be switched off
  (Settings > General > Show tips).
- **Hooks:** scripts in `~/.config/dokko/hooks` run on every theme change, with the colors as
  environment variables.
- **Home Assistant:** lights, switches and scenes as dock icons, and lights that follow the theme
  color.

## Build and run

Requires macOS 13 or later and the full **Xcode** (not just the Command Line Tools).

```
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
swift run              # quick try
./build-app.sh         # builds Dokko.app (menu bar app)
```

Or open `Package.swift` in Xcode and press Run.

Releases are built by GitHub Actions when a tag is pushed (`git tag v1.0 && git push origin v1.0`).
Version numbers are compared per part as whole numbers, so `0.17` comes after `0.5`.

## Permissions

- **Accessibility:** needed for keeping space free and smart hide. Full-screen detection also
  works without it. With `swift run`, grant it to Terminal; with `Dokko.app`, to Dokko.
- **Coming from v0.36 or older:** the app id changed to `nl.doorkoppen.dokko`, so macOS asks for
  Accessibility again. Your settings and tokens are taken over automatically. You can remove the
  old "Dokko" entry from the Accessibility list.
- **Local network:** for Home Assistant.
- **Keychain:** Home Assistant and tile tokens are stored there, never in a file or in git.

## Settings file (backup and sync)

All settings are mirrored to `~/.config/dokko/settings.json` (readable JSON), so you can back
them up, keep them in a dotfiles repo or sync them between Macs (git, iCloud Drive, Syncthing).
The folder can be changed in Settings > General > Settings file (Dokko copies your settings there
and restarts).

- Dokko rewrites the file after every change and reads it at launch: the file wins.
- When another program changes the file while Dokko runs, Dokko asks whether to load it
  (and restarts) or keep its own settings.
- Not in the file: tokens (Keychain), and per-Mac state such as the selected theme, recent apps
  and whether the welcome tour was done.
- A broken (half-written) file is ignored until it is valid JSON again.

## Theme file

```json
{
  "name": "My theme",
  "style": "neon",
  "palette": {
    "background": "#282828",
    "foreground": "#ebdbb2",
    "accent": "#fabd2f"
  }
}
```

`style` is `glass`, `solid`, `neon` or `iconsOnly`. `surface` and `secondary` are optional.

## Hooks

Executable scripts (`chmod +x`) in `~/.config/dokko/hooks` get these variables:
`DOKKO_THEME`, `DOKKO_BG`, `DOKKO_SURFACE`, `DOKKO_FG`,
`DOKKO_ACCENT`, `DOKKO_SECONDARY`, `DOKKO_WALLPAPER`. The old `DOCKSTUDIO_*` names still work.
Older versions used `~/.config/dockstudio`; Dokko moves that folder to `~/.config/dokko` once.

## If the real Dock stays hidden (e.g. after a crash)

This should not happen: when Dokko starts, a small watchdog starts with it. If Dokko stops without
putting the real Dock back (a crash, Force Quit, or the app deleted while running), the watchdog
restores the Dock within a few seconds, unless a new Dokko is already running. If the Dock still
stays hidden, choose "Restore real Dock" from the menu bar icon, or run in Terminal:

```
defaults delete com.apple.dock autohide-delay
defaults delete com.apple.dock autohide-time-modifier
defaults delete com.apple.dock autohide
killall Dock
```

## Limitations

- macOS doesn't reserve screen space for Dokko; windows are adjusted via the Accessibility API
  (about 3 times per second), so you may see a brief "jump".
- Works on the main display. Dynamic wallpapers can't be read for the palette.
- Material Design Icons are downloaded on first use (jsDelivr, with GitHub as fallback) and cached.

## License

Dokko is free software, licensed under the [GNU General Public License v3.0](LICENSE).
