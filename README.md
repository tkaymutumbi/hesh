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

## Interface

Hesh is CLI-only. There is no application dashboard, workspace or main window.
The background service opens standalone device windows when requested. Device
menus provide navigation, DevTools, saved logins and saved website shortcuts.
Run `hesh help` for commands and `hesh profiles` for viewport profiles.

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

`cmake --install build` installs the binary under the chosen prefix.

## Standalone devices

`hesh new` creates and opens a device; `hesh open` focuses its existing window
or opens it again. Closing a window releases its browser surface without
removing the saved device. `hesh stop` stops a device and `hesh start` starts it.
Each web device has isolated persistent browser storage.

Right-click a device for navigation, reload, screenshots, DevTools and window
controls. Desktop devices resize their viewport with the window; phone profiles
preserve their logical viewport and scale down to fit the screen.

Shortcuts: `Ctrl+R` reloads, `Ctrl+Shift+R` bypasses cache, `Ctrl+Shift+S`
saves a screenshot, and `Ctrl+L` opens desktop browser options.

Saved applications and logins open from a device's menu in utility windows.
Google sign-in, two-factor prompts and CAPTCHA challenges require human input.
Hesh does not bypass website authentication restrictions.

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
collection. `src/android/` supports connected physical phones through adb and scrcpy.

## Documentation

- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — ownership, persistence,
  logical viewport scaling, presentation hosts, and the planned Android runtime
  boundary
- [docs/QUALITY.md](docs/QUALITY.md) — how previews stay sharp and colour
  accurate across profiles and HiDPI scales, plus the checklist for adding a
  viewport profile

## Omarchy bar plugin

`integrations/omarchy/inkay.hesh` contains the Hesh Devices bar widget. Copy this
folder to `~/.config/omarchy/plugins/inkay.hesh`, install the current Hesh binary
at `~/.local/bin/hesh`, and run:

```bash
omarchy plugin enable inkay.hesh --section right
```

Click the Hesh icon to manage saved devices in a compact popup. **Preview** opens
only that device window; **URL** expands its address field; **+** reveals the new
device form. The plugin starts the CLI background service; there is no app window.

Hesh uses a user-only local socket and one backend per login session. Commands
are JSON objects, for example:

```bash
hesh --control '{"action":"list"}'
hesh --control '{"action":"preview","id":"DEVICE_ID"}'
```

Available actions: `list`, `create` (`name`, `profile`, `url`), `start`, `stop`,
`preview`, `reload`, `url`, and `background`. Device actions require `id`.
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

Add one through the control socket below or the bar plugin's **+** (**My phone**).
To pair over Wi-Fi, open Developer options, Wireless debugging, **Pair device with
QR code** on the phone and scan the code Hesh shows (needs `qrencode`). Typing a
pairing code instead is optional: use **Use a pairing code instead**. From the shell:

```bash
hesh --control '{"action":"pair_qr_start"}'                              # writes a QR image; poll pair_qr_status
hesh --control '{"action":"phones"}'                                   # connected phones and pairing offers
hesh --control '{"action":"pair","address":"192.168.1.20:37099","code":"123456"}'
hesh --control '{"action":"create","type":"android","name":"My phone","serial":"SERIAL"}'
```

Screen modes (control socket: `{"action":"android_mode","id":"…","mode":"mirror|dark"}`):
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
script on your PATH (`~/.local/bin`). Agents use
`hesh_android` (`ui`, `tap`, `type`, `key`, `swipe`, `scroll`, `launch`,
`install`, `screenshot`, `packages`).

## Performance

See [measured performance changes](docs/performance/README.md) for the benchmark and bar graph.
