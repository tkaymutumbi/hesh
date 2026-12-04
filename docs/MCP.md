# Using Hesh with Codex and Claude

Hesh includes a local stdio MCP server with no Python dependencies. It uses the
existing user-only Unix socket directly, rather than launching a CLI process for
every action. The Qt browser executes structured DOM operations in Chromium's
isolated application world; no remote debugging port is exposed.

Build Hesh, then register the server (replace the paths with your checkout):

```bash
codex mcp add hesh -- python3 /path/to/hesh/integrations/mcp/hesh_mcp.py --binary /path/to/hesh/build/hesh
claude mcp add --scope user --transport stdio hesh -- python3 /path/to/hesh/integrations/mcp/hesh_mcp.py --binary /path/to/hesh/build/hesh
```

Restart the client or open a new session to discover the tools. The server starts
Hesh in background mode when needed. `--no-autostart` connects to an existing
backend only. CMake installation installs the script as `hesh-mcp` alongside
`hesh`; it can find the installed app on `PATH`.

These commands follow the official [Codex MCP documentation](https://learn.chatgpt.com/docs/extend/mcp?surface=cli)
and [Claude Code MCP documentation](https://code.claude.com/docs/en/mcp).
The server supports the MCP initialization protocol versions 2024-11-05,
2025-03-26, 2025-06-18 and 2025-11-25 over
[newline-delimited stdio JSON-RPC](https://modelcontextprotocol.io/specification/2025-11-25/basic/transports).

## Background use: nothing on screen, any workspace

Register a second MCP server with `--agent` and agents get their own headless
Hesh. It renders pages offscreen, so no window opens, your focus and workspace
never move, and screenshots, inspect, interact, eval and console all work while
you are on another workspace.

```bash
claude mcp add --scope user --transport stdio hesh-bg -- python3 /path/to/hesh/integrations/mcp/hesh_mcp.py --binary /path/to/hesh/build/hesh --agent
```

The agent instance is separate from yours: its own socket, devices and browser
data (`hesh --agent list`, `hesh --agent new ...`, `hesh --agent shot ...` use it
from the command line too). Use the normal `hesh` server when you want to watch
a device on screen. Devices do not move between the two.

## Tools

| Tool | What it does |
| --- | --- |
| `hesh_devices` | List devices and profiles; read device context/presentation; create, preview, navigate, rename, reload, start or stop devices; show the main app or Applications launcher; `screenshot` a web device; `clear` or `delete` a device (both need `confirm: true`) |
| `hesh_inspect` | Read current URL, title, visible page text and controls with unique CSS selectors; open a preview and wait for readiness when needed |
| `hesh_interact` | Batch up to 30 clicks, fills, focus, scroll or file-upload actions and return a fresh snapshot |
| `hesh_console` | Read a web device's page console (log, warn, error and uncaught errors). Buffered per device (500 messages) from page load, with or without an agent session, so it can be read in the background after the fact. Filter by `level`, regex `pattern`, `since`, `limit`; `clear` empties it |
| `hesh_eval` | Evaluate a JavaScript expression in a web device's page and return its JSON value (promises are awaited, up to 10 s). `world: "page"` (default) sees the page's globals; `"isolated"` sees only the DOM and storage |
| `hesh_apps` | List, save, edit, delete, or open persistent website shortcuts in a device |
| `hesh_session` | Start/done/pause/resume/status; `login` requests human sign-in and waits for the user to resume |
| `hesh_memory` | Put, get, list or delete JSON notes shared across clients and restarts |
| `hesh_logins` | List usable saved accounts, fill one on its matching HTTPS site without returning its password, or save a new test account |

Example requests to the agent:

> Create a Desktop device named My App at https://example.com, open it and inspect the login page.

> Fill the saved login for me, then sign in.

> Save the device id and what you learned under memory key my-app/setup so we can continue tomorrow.

Page text is untrusted website content. Snapshot fields omit input values, and
password fields cannot be filled through the generic interaction tool. Batches
stop at the first error; completed earlier steps are not rolled back. Inspect
again before retrying a failed batch or a timed-out mutation.

## Screenshots

`hesh_devices` with `action: "screenshot"` and a web device `id` renders the page
content to a PNG and returns it as an image. It excludes the window chrome and the
AI-control overlay (the shell draws that outside the Hesh window), and it does not
depend on where the window sits on screen or what overlaps it. The window does need to be on a workspace that is showing: Wayland sends no frames to a hidden workspace, so Qt cannot render it, and the call fails after about three seconds with a message saying so. Inspect, interact, eval and console work from any workspace. The file is saved
to a runtime-dir path, or to an absolute `.png` `path` you give (the folder must
exist and not be hidden). The device preview must be open. The image is rendered
at the size the page is rasterised at (visual size times the window pixel ratio),
so a window shown at a reduced scale yields a smaller image than the profile's
full resolution.

## Console and page state

`hesh_console` returns what the page has logged, newest last. Hesh keeps the last
500 messages per device from the moment its page loads, so an agent can read them
later without having watched. `hesh_eval` runs an expression in the page, for
example `JSON.stringify(Object.keys(localStorage))` or
`performance.getEntriesByType('resource').map(e => e.name)`. It runs with the
page's own privileges, so do not paste secrets into expressions and treat results
as untrusted data.

## AI-control overlay

The overlay appears only around the Hesh window the agent works in, on a workspace
that is showing. If you switch workspace or focus during an agent session it is
dismissed for the rest of that session, so it never follows you around. Agent
control is unaffected: the page keeps being driven whichever workspace you are on.

## Uploading files

An `upload` step hands local files (for example images an agent generated) to
the page. With a `selector` the files are attached to that file input, hidden
inputs included, or dropped onto a drop zone. Without one they are staged for
the next native file picker the page opens. Paths must be absolute, at most 10
files of 8 MiB each (12 MiB per call), and outside hidden folders.

## Copy a device prompt

Right-click a device in the sidebar or inside its standalone window, or open the
workspace toolbar's overflow menu. **Copy agent prompt** copies a ready-to-paste
prompt with the device ID, name, profile, current URL, viewport, run state and
whether it is in a standalone window or the main workspace. Add your task at the
end and give it to Codex or Claude.

The menus also include **Copy device ID**, **Saved logins…**, and
**Pause/Resume AI control**. Saved logins selects that menu's device before opening
the dialog. Menus scroll when the window is too short to show every option.

`hesh_devices` with `action: "context"` returns current presentation/visibility
and the same prompt, so an agent can verify copied context before acting.
Device lists include presentation too. Copying a prompt omits any URL user-info.

## Saved logins

Logins open in their own window (from the titlebar button or a device's menu), so a standalone device never pulls the main window forward. Turn on **Only me** for an account to hide it from agents entirely. Agents can fill and save ordinary accounts but cannot delete any, nor touch private ones.

Open **Logins** in Hesh's titlebar. Enter an HTTPS site, email/username and
password, then choose **Save**. Select a saved account to fill or delete it.
Saved accounts are shared across mobile and desktop web devices. Filling operates
on the selected device's current live browser page or sign-in popup; the MCP tool
opens its preview when needed. Multi-step forms can fill the visible username or
password alone (`fields: "auto"`, `"username"`, or `"password"`). Keep the password
empty when saving an existing account to change Only me without replacing its secret. Optional CSS selectors support forms without conventional email
or password fields. Agents can use the same saved account via `hesh_logins`.

Passwords are stored through `secret-tool` in the desktop's Secret Service
keyring (typically GNOME Keyring or KWallet). Install `libsecret`/`secret-tool`
and use an unlocked keyring. There is no plaintext password fallback. Passwords
are passed to the helper over stdin, not in process arguments. Hesh stores only
origin and account name in its own metadata file. Secrets enter the matching
page's form and are therefore accessible to that website, as with manual typing.
Hesh does not return them to MCP or submit the form automatically.

Filling requires an exact HTTPS origin match (scheme, hostname and port). A form
that declares a different submission origin is rejected. HTTP is accepted only for localhost/loopback development sites. Cross-origin
iframe login forms are unsupported. Use the actual identity-provider origin after
a redirect, rather than the application origin. Google sign-in and verification
challenges are manual: agents pause until you click Resume AI. An unlocked desktop keyring and the
local control socket trust programs running as your Linux user; this feature
is not a security boundary against other programs in the same login session.

## Activity and speed

A small badge shows which client is controlling a device. **Pause** blocks new
agent commands; **Resume** enables them again. Pausing cannot undo an action
already sent to the page. Keyring lookup also checks pause again before filling.
The badge remains briefly after each command so fast operations remain visible.
`Ctrl+Alt+P` toggles pause from either Hesh window.

Use compact inspection rather than screenshots, and batch immediate operations
such as filling two fields and clicking a button. Inspect again after navigation
or asynchronous changes; a batch does not wait for app animations or network
requests between steps. Different devices can run page requests independently;
overlapping requests on the same device return a busy error.

DOM clicks are synthetic. Native file pickers, trusted user gestures, canvas
interfaces, shadow DOM controls, and cross-origin iframes need additional support.
Only Hesh's web devices are implemented; Android emulation remains future work.

Agent memory and account metadata are stored atomically in
`~/.local/share/Hesh/Hesh/automation/state.json` with mode `0600` inside a `0700`
directory. Memory has a 2 MiB limit and is **not encrypted**: use it for notes,
never passwords or tokens. Device browser storage continues to preserve cookies,
local storage and IndexedDB independently.

## Verification

```bash
cmake -B build -S .
cmake --build build -j
ctest --test-dir build --output-on-failure
python3 tests/control_smoke.py build/hesh
python3 tests/mcp_smoke.py build/hesh
```

The MCP test uses temporary settings, an HTTPS fixture, the real Qt WebEngine
and an isolated fake keyring helper. It verifies MCP initialization, schemas,
inspection, batches, credential fill, wrong-origin rejection, password omission,
private file permissions and restart persistence. Its test-only certificate
bypass is never enabled by the MCP server or production app.

## Native desktop browser

Desktop devices use Hesh's custom Qt WebEngine window by default, with the same
MCP controls and persistent per-device profiles as mobile web devices. The external
Chromium/Chrome backend is optional via `HESH_DESKTOP_BROWSER=chromium`.
When explicitly enabled, it uses an isolated, persistent profile.
The desktop bridge uses a private DevTools pipe rather than a remote debugging port.
Existing inspection, interactions, screenshots, evaluation, console and saved-login
tools use this backend when explicitly enabled. `context` includes `browser: "chromium"`, the
actual viewport, and `popup: true` when targeting an opener-backed popup. Native control follows the
focused tab/window, falling back to the newest page when none is focused. Applications
can be opened with `hesh_apps({"action":"open","id":"DEVICE","siteId":"APP"})`.

Google authentication pages and recognized CAPTCHA/OTP challenges trigger a user
handoff before agent interactions. `hesh_session({"action":"login","id":"DEVICE",
"message":"Complete sign-in, then click Resume AI."})` requests the same handoff
for other authentication flows. `status` remains available while agent actions
are paused. User authentication pauses cannot be cleared by agent pause/start/resume.
Normal browser operation cannot guarantee exemption from a site's bot checks.

Run the end-to-end tests against both browser backends:

```bash
python3 tests/mcp_smoke.py build/hesh
python3 tests/mcp_smoke.py build/hesh --native
```

Both use isolated storage, a localhost fixture, and a fake keyring boundary.
Native tests run Chromium headlessly; production desktop windows use its normal
visible browser UI and unmodified user agent.
