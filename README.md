# Hesh

Hesh is a headless device tool for Linux. There is no main window: a small
background service owns the devices, and you (or an AI agent over MCP) drive it
with the `hesh` command. Every device is one floating window at actual size
(1 CSS pixel per logical pixel) that the compositor can place and move.

```bash
hesh new "My app" localhost:3000 -p "Pixel 7"   # create and open a device window
hesh list                                       # devices and status
hesh open my                                    # focus a window (name or id prefix)
hesh shot my -o /tmp/my.png                     # screenshot the page
hesh rm my -y                                   # close and delete, wiping its data
hesh help
```

The service starts itself on first use. Add `--agent` (for example `hesh --agent new ...`) to use a separate headless service that renders offscreen: nothing opens on screen and it works from any workspace. Agents use a service through
`integrations/mcp/hesh_mcp.py` (see `docs/MCP.md`). Mango and Hyprland window
rules that float device windows live in `config/`.

Every web device is a real Chromium profile with its own cookies, local storage,
IndexedDB, and disk cache.

Current version: **0.1.6** (pre-release)

## Status

Working today:

- `hesh` command line (list, new, open, rm, reload, shot, ...) over the control socket
- Web devices with built-in viewport profiles: Pixel 7, Pixel 8, iPhone 14,
  Galaxy S24, iPad, Desktop, and a Custom profile
- Embedded Qt WebEngine preview with explicit states: animated loading with
  progress, classified connection errors with retry, and a stopped state
- Per-device isolated browser storage, persistent across restarts
- Hardware-accelerated rendering at native physical resolution on fractional
  HiDPI scales
- Standalone device windows that Hyprland can tile, float, resize, and move
  between workspaces
- Embedded Chromium DevTools with a persistent dark appearance
- Device lifecycle: start/stop per device, with run state persisted per device
- Per-device accent (six presets or "Follow App Accent") and per-device web
  content theme (System or Dark)
- Local MCP server for Codex and Claude with device control, compact page inspection, batched actions and persistent agent memory
- Saved logins backed by the Linux desktop keyring, with matching-origin fill and AI activity/pause overlays
- Core model coverage in `tests/device_tests.cpp`, run through CTest

Not implemented yet:

- Android devices: no QEMU, KVM, ADB, APK installation, images, or snapshots
- Back and forward controls in the embedded workspace toolbar (standalone
  windows have them in their right-click menu), and advanced DevTools hosting
  controls
- Project-local configuration or remote device management

## Requirements

- Linux
- CMake 3.24 or newer
- A C++20 compiler
- Qt 6.5 or newer with these modules:
  - Core
  - Gui
  - Quick
  - QuickControls2
  - WebEngineQuick (and `WebEngineCore`, pulled in by it)
  - Test

## Build and run

```bash
cmake -B build -S .
cmake --build build -j
./build/hesh
```

The `./hesh` script in the repository root does the same thing: it configures
`build/` on first use, builds, and launches the binary with any arguments you
pass it.

Run the core tests with:

```bash
ctest --test-dir build --output-on-failure
```

`--maximized` starts the main window maximized. `cmake --install build` installs
the `hesh` binary to `bin/` under the chosen prefix.

## Using Hesh

### Creating a device

**New Device** in the titlebar opens the create dialog with a name, a device
profile, and a starting URL; the sidebar's **+ Add Device** and the empty state's
**+ Create Device** open the same dialog. The profile supplies the viewport size,
device pixel ratio, and user agent. The name, URL, and profile the dialog opens
with are configurable in Settings → Devices.

### The device preview

The workspace shows the selected device inside a device frame with a toolbar
under it. The URL field and **Go** point the device at a new address, and the
toolbar reloads the page, toggles DevTools, and opens or focuses the standalone
window. On narrow windows those buttons collapse into an `⋯` overflow menu.

The toolbar also reports viewport metrics when Settings → Preview enables them:
logical viewport size, device pixel ratio, fit mode, and zoom level. Previews
scale down to fit the available space but never upscale unless Settings →
Preview allows it; upscaling softens text and can band colours.

The preview never renders a blank black surface: a stopped, loading, or failed
device shows that state inside the frame. Loading keeps a progress indicator
running until the page finishes, connection failures are classified with a
retry action, and a stopped device can be started again from there.

### Controlling devices

Click a sidebar card to select that device, or right-click it for the
per-device actions:

- **Accent** — six presets, or "Follow App Accent" to inherit the application
  accent
- **Theme** — System follows the desktop colour scheme; Dark applies Chromium's
  per-view force-dark rendering to that device only. There is no per-device
  Light: Qt WebEngine exposes no per-view light override
- **Start Device** / **Stop Device** — stopping keeps the device stopped across
  restarts; Hesh only starts devices that were running when state was last
  written
- **Open in Window** / **Focus Window** — detaches the device into its own
  frameless window
- **Clear Data** — wipes that device's cookies, local storage, IndexedDB, and
  cached files, then reloads it with a fresh session (confirmed)
- **Remove Device** — deletes the device record (confirmed)

Dragging a sidebar card reorders the list; the drop line marks where the card
will land, and the order is persisted with the device records.

### Desktop browser devices and applications

The **Desktop** profile uses Hesh's custom browser interface. **Open in Window**
opens an independent window filled by the website. Right-click and choose
**Browser options…** to open navigation, Applications, saved logins, and window
controls in a separate window. Ctrl+L also opens that options window. Its viewport responds to resizing
and its initial dimensions leave room for screen panels and browser controls.
Each device has a persistent Qt WebEngine profile; cookies and website sessions
stay specific to that device and survive closing Hesh.

Use **Applications** in the Hesh titlebar or a web device's context menu to open
its separate saved-site launcher. Save, edit, delete, and open website shortcuts.
The applications list and saved-login vault are shared across web devices.

The same MCP tools inspect and control desktop and mobile web previews. Sign-in
popups share the originating device's profile; inspection targets the popup until
it closes. Google sign-in, two-factor prompts, and recognized CAPTCHA challenges
require you to finish authentication yourself, then choose **Resume AI**.
Google may reject embedded-browser sign-in, and website verification checks can
still occur. Hesh does not bypass these restrictions. Qt WebEngine itself uses
the Chromium rendering engine, but the default Desktop interface is Hesh's own.

An external Chromium/Chrome window is available only by explicitly setting
`HESH_DESKTOP_BROWSER=chromium`. It uses separate storage under the device's
`chromium/` directory; its cookies are not transferred into the custom browser.
Existing profiles in both locations are retained when switching interfaces.

### Standalone windows

**Open in Window** detaches a device into its own frameless window, sized to the
logical viewport and scaled down only if it would not fit the work area. The
embedded preview is released at the same time, so a device never holds two live
browser surfaces. Closing the window returns the device to the workspace; while
it is detached, the workspace shows a placeholder with a **Focus Window**
button.

Right-click inside a standalone window for its own menu: **Reload**, **Back**,
**Forward**, **Open in Browser**, **Main Window**, and **Close Window**.

Embedded window placement and open state are session-only: reopening Hesh does not
restore standalone windows. Whether a device is *running*, however, does persist.

### Keyboard and window shortcuts

| Shortcut | Action |
| --- | --- |
| `Ctrl+R` | Reload the device page |
| `Ctrl+Shift+R` | Hard reload, bypassing the profile's disk cache |
| Double-click the titlebar | Maximize or restore the window |

These work in the main window and in standalone device windows.

### Settings

- **Devices** — name, URL, and profile the Create Device dialog starts from
- **Preview** — show DevTools on open, open new devices in a standalone window,
  allow upscaling, show viewport metrics
- **Appearance** — six accent presets that retint the interface live
- **Storage** — the device data and cache directories, Open Data Folder, and a
  confirmed Clear All Device Data action
- **Advanced** — extra Chromium flags with an explicit restart-required state
  and a relaunch action, plus read-only diagnostics (Hesh, Qt, and Chromium
  versions, HiDPI rounding policy, the flags this process runs with)

Everything applies immediately and persists. **Restore Defaults** clears the
preference group only, so devices and their browser data survive.

## Where Hesh stores data

Paths follow Qt's standard locations, so `XDG_CONFIG_HOME`, `XDG_DATA_HOME`, and
`XDG_CACHE_HOME` are honoured:

| What | Path |
| --- | --- |
| Preferences and device records | `~/.config/Hesh/Hesh.conf` |
| Device browser data | `~/.local/share/Hesh/Hesh/web-devices/<device-id>` |
| Device cache | `~/.cache/Hesh/Hesh/web-devices/<device-id>` |

Device records live in one JSON value in the settings file, next to the
`preferences` group. Browser state is isolated by device id and is never written
into the source tree. **Clear Data** removes the browser data but keeps the
device; **Clear All Device Data** does the same for every device.

**Remove Device** deletes the device record only; the browser data directories
above stay on disk, and once the device is gone there is no UI left to clear
them. Use **Clear Data** first if you want the browsing state erased, or delete
the directory by hand.

## AI control and saved logins

See [docs/MCP.md](docs/MCP.md) for Codex/Claude setup, tool usage, keyring-backed
login storage, activity overlays, and performance guidance. Open **Logins** in
the titlebar to save an account; agents can fill it without receiving its password.

## Hyprland integration

The standalone-window rule is kept in
[config/hypr/hesh.lua](config/hypr/hesh.lua) so it can be versioned with Hesh.
Install it into Omarchy/Hyprland with:

```bash
mkdir -p ~/.config/hypr
cp config/hypr/hesh.lua ~/.config/hypr/hesh.lua
```

Then add `require("hypr.hesh")` once to `~/.config/hypr/hyprland.lua` and reload
the compositor with `hyprctl reload`. The rule floats and centers standalone
device windows, keeps them opaque, and leaves compositor borders and shadows
available.

On Wayland the application uses a frameless Qt Quick window and calls the
compositor's system move operation for titlebar dragging. XWayland keeps working
through Qt's normal platform handling.

## Architecture

```text
QML UI
   ↓
Application
   ├── Settings
   ├── Preferences
   └── DeviceManager
          ↓
       Device
        ├── WebDevice
        └── AndroidDevice [future]
```

`Hesh::Application` owns one `Settings`, one `Preferences`, and one
`DeviceManager`; the manager owns the `Device` objects and exposes them as a
`QAbstractListModel`. QML reads that model and never owns the canonical device
collection. `src/android/` is documentation only for now.

## Documentation

- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — ownership, persistence,
  logical viewport scaling, presentation hosts, and the planned Android runtime
  boundary
- [docs/QUALITY.md](docs/QUALITY.md) — how previews stay sharp and colour
  accurate across profiles and HiDPI scales, plus the checklist for adding a
  viewport profile

## Roadmap

### Phase 2 — Web Device runtime and host controls

The standalone host is in place without changes to `DeviceManager`. Remaining
work is proving the browser runtime boundary further and adding navigation and
advanced host controls.

### Phase 3 — QEMU/KVM Android runtime prototype

Once the device and presentation abstractions are proven, add a small Android
runtime prototype around QEMU/KVM. That phase establishes process lifecycle and
image contracts before ADB, APK, and snapshot features expand the scope.

## Omarchy bar plugin

`integrations/omarchy/inkay.hesh` contains the Hesh Devices bar widget. Copy this
folder to `~/.config/omarchy/plugins/inkay.hesh`, install the current Hesh binary
at `~/.local/bin/hesh`, and run:

```bash
omarchy plugin enable inkay.hesh --section right
```

Click the Hesh icon to manage saved devices in a compact popup. **Preview** opens
only that device window; **URL** expands its address field; **+** reveals the new
device form. **App** explicitly opens the main workspace. The plugin starts Hesh
with `--background`, and closing the main workspace in this mode hides it while
the backend and previews keep running.

Hesh uses a user-only local socket and one backend per login session. Commands
are JSON objects, for example:

```bash
hesh --control '{"action":"list"}'
hesh --control '{"action":"preview","id":"DEVICE_ID"}'
```

Available actions: `list`, `create` (`name`, `profile`, `url`), `start`, `stop`,
`preview`, `reload`, `url`, `show`, and `background`. Device actions require `id`.
Device management does not launch the main workspace. Run the isolated socket
smoke test with `python3 tests/control_smoke.py build/hesh`.

## AI control overlay

Windows and mirrors opened for an agent do not take focus or move your pointer.
Agents mark their work with `hesh_session` (`start` before the first action,
`done` when finished). While a session is active, or AI control is paused, the
`inkay.hesh` Omarchy plugin (its service half) shows a rainbow glow around the device window and a small circle on its side
edge; click it for a box with Pause/Resume and End session. Everything else
stays click-through. The
agent can pause and resume itself, but a pause made by you (the ribbon or
`Ctrl+Alt+P`) can only be lifted by you. Sessions end on their own after a few
minutes of silence. It loads together with the bar widget, so enabling `inkay.hesh` is enough.

The backend mirrors its state to `$XDG_RUNTIME_DIR/hesh-agent.json`. Control
actions: `agent_start`, `agent_done`, `agent_pause`, `agent_resume`, `agent_status`.

## Android phones

Hesh adds a real Android phone as a device and mirrors it with scrcpy in a
300x600 floating window titled `<name> — Hesh`, so it gets the same overlay as
web devices. The phone is reached through adb, over USB or wireless debugging,
and is never rebooted, stopped or reconfigured: stopping the device only closes
the mirror. Requires `adb` and `scrcpy`.

Add one from Create Device (**My phone**) or the bar plugin's **+** (**My phone**).
To pair over Wi-Fi, open Developer options, Wireless debugging, **Pair device with
QR code** on the phone and scan the code Hesh shows (needs `qrencode`). Typing a
pairing code instead is optional: use **Use a pairing code instead**. From the shell:

```bash
hesh --control '{"action":"pair_qr_start"}'                              # writes a QR image; poll pair_qr_status
hesh --control '{"action":"phones"}'                                   # connected phones and pairing offers
hesh --control '{"action":"pair","address":"192.168.1.20:37099","code":"123456"}'
hesh --control '{"action":"create","type":"android","name":"My phone","serial":"SERIAL"}'
```

Screen modes (workspace panel or `{"action":"android_mode","id":"…","mode":"mirror|dark"}`):
**Mirror** shows the phone's screen; **Phone screen off** turns the phone's own
display off while Hesh keeps controlling it. With the screen off Android cannot
list on-screen elements, so agents tap by position and take screenshots. The
mirror window is tied to Hesh and closes with it. scrcpy's separate virtual
display is not offered: TECNO's Android 14 sends apps started there back to the
phone's own screen.

On the mirror window: drag to swipe, scroll wheel to scroll, middle-click is
Home, Ctrl+drag pinches. Right-click opens Hesh's phone menu (Back, Home,
Recents, Notifications, volume, Power, Screenshot, screen off, Stop). The menu
needs the Hyprland rules in `config/hypr/hesh.lua` and the `hesh-phone-menu`
script on your PATH (`~/.local/bin`). The workspace panel has the same buttons. Agents use
`hesh_android` (`ui`, `tap`, `type`, `key`, `swipe`, `scroll`, `launch`,
`install`, `screenshot`, `packages`).
