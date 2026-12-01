<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/hero-dark.svg">
  <img alt="macpad: an iPad as the only display of a Mac, over Sidecar or RustDesk" src="docs/assets/hero-light.svg" width="100%">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/badges-dark.svg">
  <img alt="macOS 27 · Swift 6 · Apple Silicon · 440 tests passing · no dependencies" src="docs/assets/badges-light.svg">
</picture>

</div>

**macpad** makes an iPad the only display of a Mac. It builds a small macOS tool called **ipadmode** with two modes:

- **Sidecar mode**, for the desk. One click and the iPad becomes the Mac's only screen over Sidecar, wireless or by cable. Both monitors go dark, and every window, menu and dialog lands on the iPad.
- **Remote mode**, for when I'm away. The Mac gets a virtual display shaped exactly like the iPad and the physical monitors switch off, so RustDesk on the iPad shows a sharp, full-screen Mac instead of a tiny letterboxed ultrawide.

The installer puts three buttons in the Dock:

<table align="center">
  <tr>
    <td align="center" width="200"><img src="docs/assets/icon-sidecar.png" width="96" alt="iPad Sidecar icon"><br><b>iPad Sidecar</b><br><sub>the iPad as the only screen</sub></td>
    <td align="center" width="200"><img src="docs/assets/icon-remote.png" width="96" alt="iPad Remote icon"><br><b>iPad Remote</b><br><sub>an iPad-sized Mac over RustDesk</sub></td>
    <td align="center" width="200"><img src="docs/assets/icon-normal.png" width="96" alt="Layar Normal icon"><br><b>Layar Normal</b><br><sub>the monitors back as they were</sub></td>
  </tr>
</table>

Click **Layar Normal** ("normal display") or press ⌃⌥⌘N and the monitors come back where they were. Switching displays is the easy part. Most of the code makes sure the Mac never ends up without a working screen, whatever happens: the daemon crashes or hangs, the Mac locks, the iPad drops off, the power goes out, or a macOS update removes a private API.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/measured-dark.svg">
  <img alt="Measured: 2 to 3 s into Sidecar mode, 3.4 s into Remote mode, monitors back about 1 s after leaving Sidecar and 0.23 s after a daemon kill in Remote mode, 440 tests" src="docs/assets/measured-light.svg" width="100%">
</picture>

## Why

My Mac mini drives a 3440×1440 ultrawide and a portrait 1080p monitor. Using it from an 11-inch iPad is miserable either way:

- With plain Sidecar the iPad is a third screen. Windows, menus and dialogs keep opening on monitors I'm not looking at, and macOS tears Sidecar down if it ever becomes the last display.
- Over RustDesk the picture is the whole ultrawide, letterboxed and unreadable. Changing the real monitors' resolution leaves the desk in a mess for later.

macpad turns either into "the iPad is the Mac's screen" with one click, and undoes it just as cleanly.

## Features

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/features-dark.svg">
  <img alt="Feature overview" src="docs/assets/features-light.svg" width="100%">
</picture>

## How a switch works

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/flow-dark.svg">
  <img alt="Enter Sidecar, Enter Remote and Back to Normal, step by step" src="docs/assets/flow-light.svg" width="100%">
</picture>

Sidecar mode asks macOS for an *exclusive* Sidecar session. While it lasts, the Sidecar agent itself keeps every other display off, and it turns them back on whenever the session ends: on purpose, through a dropped Wi-Fi link, a pulled cable or a crash of the agent. ipadmode never disables a monitor in this mode. It checks that the iPad is the only display left, sets its HiDPI mode and asks for a confirmation on the iPad. On the way back it ends the session, checks that the monitors are lit and in their old places, and then brings the iPad back as an extra display, the way I use Sidecar most days.

Remote mode creates the virtual display, makes it main, gives RustDesk a second to follow, and only then turns the monitors off. The way back turns the monitors on and waits for them before the virtual display goes away, so there is never a moment with no active display.

Either mode is refused, with a message and nothing changed, when the Mac is locked, a switch is already running, a needed API is missing, or the tool is in safe mode. Sidecar mode is also refused when no iPad is visible to Sidecar, and Remote mode while Sidecar is active.

## Requirements

For both modes:

- An **Apple Silicon Mac** with **macOS 14 or later**. I develop and test on a Mac mini M4 with macOS 27.0.1; older systems are untested.
- The **Command Line Tools with Swift 6** (Xcode is not needed). Install them with `xcode-select --install`, then keep them current through Software Update.
- Admin rights are not needed. Everything installs into your user account.
- ipadmode needs no privacy permissions: no Accessibility, no Screen Recording, no Automation. The hotkey is a Carbon hotkey.

For **Sidecar mode**:

- An iPad that supports Sidecar (any iPad Pro, iPad Air 3rd generation or later, iPad 6th generation or later, iPad mini 5th generation or later).
- The Mac and the iPad signed in to the **same Apple Account**, with two-factor authentication.
- For wireless Sidecar: **Wi-Fi, Bluetooth and Handoff on** on both devices, and the two within about 10 metres. Or use a USB cable, and tap **Trust** on the iPad the first time.
- The iPad awake and unlocked when you click **iPad Sidecar**.

For **Remote mode**:

- A remote desktop app on the iPad that follows the Mac's main display. I use **RustDesk 1.5 or later**; on the Mac use the **arm64** build, since the Intel build under Rosetta has no hardware encoder. RustDesk needs its own Screen Recording and Accessibility permissions on the Mac.
- An iPad Air with a 2360×1640 screen for a pixel-perfect picture: the virtual display sizes are cut for its 1.44:1 panel. Other iPads work but get thin bars.

## Install

```bash
git clone https://github.com/Lywannn/macpad.git
```

```bash
cd macpad && ./scripts/install.sh --dock
```

The installer first checks the Mac (Apple Silicon, macOS version, Swift 6) and stops with the fix if something is missing. Then it builds a release binary, puts `iPadMode.app` and three Dock applets in `~/Applications/iPadMode/`, writes a default config, loads two LaunchAgents and runs `ipadmode doctor`. `--dock` adds **iPad Sidecar**, **iPad Remote** and **Layar Normal** to the Dock. `--dry-run` prints what it would do. macOS may show a "Background Items Added" notice for the two agents; that is expected.

If an older copy is installed, the installer refuses to run unless that copy is in Normal mode.

Optionally, put the CLI on your `PATH`:

```bash
sudo ln -sf "$HOME/Applications/iPadMode/iPadMode.app/Contents/MacOS/ipadmode" /usr/local/bin/ipadmode
```

To update, `git pull` and run `./scripts/install.sh` again. To remove everything, run `./scripts/uninstall.sh` (`--purge` also deletes state and logs). It disables the tool first, so the monitors are back before anything is removed. The Dock buttons stay until you drag them out.

## First-time setup

1. **Run the doctor** and read every line that isn't `OK`:

   ```bash
   ~/Applications/iPadMode/iPadMode.app/Contents/MacOS/ipadmode doctor
   ```

   A `GAGAL` (failed) line means an API the tool needs is missing, and the mode that needs it will be refused. `PERINGATAN` (warning) lines are advice; several only matter if you use the Mac remotely.

2. **Use Sidecar once by hand.** Open Control Center › Screen Mirroring and pick the iPad, then disconnect again. This settles pairing, Handoff and the cable trust prompt before ipadmode needs them.

3. **Try each mode while you are at the Mac.** Click **iPad Sidecar**, tap **Pertahankan** ("keep") on the iPad, then click **Layar Normal** in the iPad's Dock. Do the same with **iPad Remote** from the RustDesk app. If you don't tap anything within 20 seconds, the Mac goes back on its own.

4. **Learn the way out.** ⌃⌥⌘N returns to Normal from any mode. On a PC keyboard that is Ctrl + Alt + Windows + N. Locking the Mac (⌃⌘Q) also ends any mode, and the lock screen appears on the real monitors.

5. **If you will use Remote mode away from home**, set up a second way in before you leave, because a remote Mac you can't reach is the real failure:
   - System Settings › General › Sharing: turn on **Remote Login** (SSH) and **Screen Sharing**. `ipadmode normal` and `ipadmode disable` work over SSH, and `status --offline` works even when the daemon is down.
   - Keep the Mac awake for the network: System Settings › Energy (or Battery › Options), turn on **Prevent automatic sleeping when the display is off** and **Wake for network access**.
   - If you want the Mac back after a power cut, run `sudo pmset -a autorestart 1`. With FileVault on, it will still wait at the FileVault screen until someone unlocks it.
   - Consider turning off automatic macOS updates (Software Update › Automatic Updates), so the Mac doesn't restart into the FileVault screen while you are away.

The UI text (panels, notices, CLI output) is in Indonesian. The Dock buttons are **iPad Sidecar**, **iPad Remote** and **Layar Normal** ("normal display"); the confirmation buttons are **Pertahankan** ("keep") and **Kembalikan** ("revert").

## Command line

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/terminal-dark.svg">
  <img alt="Terminal running ipadmode sidecar, status and doctor, next to the confirmation panel" src="docs/assets/terminal-light.svg" width="100%">
</picture>

```text
ipadmode sidecar [--confirm-seconds N]  enter Sidecar mode (N = 0..600, 0 skips the confirmation)
ipadmode remote [--confirm-seconds N]   enter Remote mode
ipadmode normal                         back to the monitors
ipadmode status [--json] [--offline]    mode, displays and processes; --offline needs no daemon
ipadmode resolution WxH                 Remote size: 1180x820, 1321x918, 1416x984, 1534x1066 or 1652x1148
ipadmode doctor                         health check; exit code 2 if anything critical fails
ipadmode logs                           last 50 lines of the daemon and watchdog logs
ipadmode disable | enable               stop everything and restore Normal (safe over SSH), and back
```

Exit codes: `0` ok, `1` refused by the daemon, `2` failed, `3` daemon not running, `4` unsupported, `5` daemon busy, `6` invalid reply, `64` usage.

## Configuration

`~/Library/Application Support/ipadmode/config.json`. Every key is optional; these are the defaults.

```json
{
  "sidecar": { "deviceId": null, "transport": "auto", "disconnectOnNormal": false, "confirmSeconds": 20 },
  "remote": { "resolution": "1180x820", "confirmSeconds": 20 },
  "hotkey": "ctrl+opt+cmd+n",
  "watchdog": { "intervalMs": 500, "heartbeatStaleSeconds": 5 }
}
```

- `sidecar.transport`: `auto` tries the cable first when an iPad is on USB, then wireless; `wired` and `wireless` force one.
- `sidecar.disconnectOnNormal`: `false` brings the iPad back as an extra display after you leave Sidecar mode on purpose. It is never brought back after a lock, a lost iPad or a timeout.
- `sidecar.deviceId`: only needed with more than one iPad. Without it, the first iPad Sidecar offers is used. To read the IDs, build the probe in `spikes/` and run its read-only `devices` command:

  ```bash
  clang -fobjc-arc -framework Foundation -framework CoreGraphics spikes/sidecar-spike/sidecar-spike.m -o /tmp/sidecar-spike && /tmp/sidecar-spike devices
  ```

Invalid values fall back to the defaults, and `doctor` reports a warning. The daemon reads the file when it starts, so restart it after editing, from Normal mode: `launchctl kickstart -k gui/$(id -u)/local.ipadmode.daemon`. `ipadmode resolution` saves and applies at once.

## Architecture

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/architecture-dark.svg">
  <img alt="Architecture: entry points, daemon, vdisplay child, watchdog, CoreGraphics, the private API shim and SidecarCore" src="docs/assets/architecture-light.svg" width="100%">
</picture>

| Component | Role |
|---|---|
| `ipadmode daemon` | The only process that changes the display configuration in normal operation. Runs the coordinator state machine for both modes, starts and ends Sidecar sessions, shows the panels, owns the hotkey, lock detection, the command socket and a 1 s heartbeat. LaunchAgent `local.ipadmode.daemon`. |
| `ipadmode vdisplay` | Child of the daemon that owns Remote mode's virtual display. The display disappears when this process exits, so if the daemon dies it turns the monitors back on first. |
| `ipadmode watchdog` | A separate LaunchAgent. Every 0.5 s it checks the daemon. If the heartbeat is 5 s old while the monitors are off, it turns them on and stops the hung daemon. |
| CLI | Talks to the daemon over a `0600` Unix socket, one JSON line per request. `status --offline` reads the state files directly. |
| Dock applets | **iPad Sidecar**, **iPad Remote** and **Layar Normal**, AppleScript applets that call the CLI by absolute path. |

The Swift package is split so the logic can be tested without touching a display:

- `IPadModeCore` is pure logic in Swift 6 strict concurrency: state machine, restore planner, watchdog policy, IPC router, config and parsers.
- `IPadModeSystem` is the AppKit, CoreGraphics, Carbon and POSIX glue, plus the SidecarCore controller.
- `CPrivateDisplay` is an Objective-C shim around the private display and Sidecar APIs. Everything in it is resolved at runtime (`NSClassFromString`, `dlsym`, `dlopen`) with no static references, so a macOS update that removes a symbol can't stop the binary from launching. The mode is refused and the Mac stays normal.

## Safety

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/safety-dark.svg">
  <img alt="Nine safety layers and what each protects against" src="docs/assets/safety-light.svg" width="100%">
</picture>

A Mac carried somewhere without monitors is a special case: in Sidecar mode the iPad is then the only display there is, so ipadmode keeps the session instead of ending it, and Normal is refused with a message.

## Development

```bash
scripts/sw build
```

```bash
scripts/sw test
```

`scripts/sw` wraps SwiftPM. Build products go to `~/Library/Caches/ipadmode-build`, because the repo can live on an exFAT drive where SwiftPM is unreliable, and it retries the known TestingMacros plugin flake under Command Line Tools. Pass a filter as usual, e.g. `scripts/sw test --filter CoordinatorSidecarTests`.

- Unit tests use fakes for the display backend, the virtual display host, SidecarCore, the clock and storage. The fakes reproduce what macOS actually does on hardware: late notifications, monitors that take seconds to wake, refused enables, an exclusive Sidecar session that holds the monitors off, and a Sidecar agent that ends a session whose display would be the last one online.
- Lifecycle tests run the real binary in dry-run mode (`IPADMODE_VDISPLAY_DRY_RUN=1`) without creating a display.
- Tests that touch real hardware are gated: `IPADMODE_HW_TESTS=1` for read-only checks (display list, private APIs, SidecarCore), plus `IPADMODE_DISPLAY_TESTS=1` for tests that change the displays. Only run those at the Mac, with a way to get the monitors back.

Contributions are welcome. Please keep display-changing code behind the coordinator and its fakes, add a test for each new failure path, and include the output of `ipadmode status --json` and `ipadmode logs` in bug reports.

### Things the hardware taught me

Field notes from the spikes and the acceptance runs are in [`docs/research/`](docs/research) (in Indonesian). The findings that shaped the design:

- SidecarCore accepts a connect from an ad-hoc signed CLI with no entitlements, and an *exclusive* session makes the Sidecar display the only one: the Sidecar agent turns every other display off and gives them back however the session ends. That replaced the "anchor display" I had planned.
- While an exclusive session lasts, enabling a monitor returns success and does nothing. And the agent ends a normal (non-exclusive) session whose display becomes the last online one, so reconnecting the iPad right after the monitors wake from standby fails: ipadmode waits until they have been lit for 2 s.
- The Sidecar display gets a new ID every session, and a gone display's ID lingers in the display lists for a while as vendor 0xFFFFFFFF. ipadmode recognises Sidecar by vendor and product and drops such phantom entries.
- On macOS 27, a `.forAppOnly` display configuration does **not** revert when the process dies. Everything uses session scope, and crash recovery is the job of the watchdog and the child process.
- A process that has made its own display-configuration transaction stops seeing changes made by other processes unless it runs an AppKit event loop. All three processes run `NSApplication`, not a bare run loop.
- Monitors waking from standby can flap between online and offline and briefly vanish from the display list. CoreGraphics also reports changes 0.05 to 0.31 s late, so every check after a transaction polls for a moment instead of reading once.

## Project layout

```text
Sources/
  CPrivateDisplay/   Objective-C shim for the private display and Sidecar APIs
  IPadModeCore/      state machine, planners, policies, IPC and config (pure Swift)
  IPadModeSystem/    CoreGraphics backend, SidecarCore controller, panels, hotkey, socket, daemon, watchdog
  ipadmode/          CLI entry point
Tests/               Swift Testing suites for Core and System
applets/             the three Dock buttons (AppleScript)
launchd/             LaunchAgent property lists
scripts/             build, install, uninstall, the SwiftPM wrapper, icons
spikes/              hardware probes used during research (displays and Sidecar)
docs/research/       spike results and acceptance notes
```

## Roadmap

- [x] Remote mode: virtual display and RustDesk, in daily use
- [x] Sidecar mode: exclusive Sidecar session, tested on hardware
- [ ] Verify Sidecar mode over the cable end to end (so far tested in the spike only)
- [ ] Headless fallback display for a Mac with no monitor and no iPad
- [ ] Remote sizes for other iPad screens
- [ ] English UI text
- [ ] `ipadmode setup` to pick the iPad instead of editing `deviceId`

## A note on private APIs

ipadmode depends on undocumented macOS APIs (`CGVirtualDisplay`, `CGSConfigureDisplayEnabled`, SidecarCore and a few others). They can change with any update. The tool is built to fail safe when that happens, but keep it on a machine you can reach physically, at least until you've watched it recover once.

## License

[MIT](LICENSE)
