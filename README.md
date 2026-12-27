# Holdpad

An open-source (MIT) macOS menu-bar app that turns your trackpad into a customizable control surface while you hold a modifier key.

Hold the activation key (default **Right Command**) and one finger on your trackpad controls volume, brightness, media playback, quick-action buttons, corner taps, and drawn gestures. Release the key and your trackpad returns to normal immediately.

- **Fully local**: zero network access, zero telemetry, zero keystroke logging.
- **Fail-safe**: never leaves pointer input blocked if the app crashes, loses Accessibility permission, sleeps, or you release the key.
- **SwiftPM only**: builds cleanly with just Xcode Command Line Tools (`./scripts/build-app.sh` / `./scripts/test.sh`) — no full Xcode installation required.
- **Hardware support**: works with MacBook built-in trackpads and external Magic Trackpads (including hot-plugging). On Macs without a trackpad (e.g. a Mac mini), Holdpad stays cleanly idle until a Magic Trackpad is connected.

## Control Surface Layout

```
┌──────────────────────────────────────────────────────────┐
│ [ Notes ] [ Screenshot ] [ Show Desktop ] [ ▶⏸ ] [ Mute ]│  Top edge: 1–8 buttons
├──────┬────────────────────────────────────────────┬──────┤  (slide to highlight, lift to run)
│      │                                            │      │
│ Left │                Center Area                 │Right │
│ Edge │           Draw a shape to run              │ Edge │
│      │           its assigned action              │      │
│ ☀︎    │      (built-in + custom recorded)          │  🔊  │
│Bright│                                            │Volume│
│      │                                            │      │
├──────┴────────────────────────────────────────────┴──────┤
│ (Corner)        ◀◀  Slide for Media Skip  ▶▶    (Corner) │  Bottom edge: media prev/next
└──────────────────────────────────────────────────────────┘  Corners: quick tap (e.g. Mute)
```

### Features

- **Configurable activation key**: Right Command (default), Left Command, Left/Right Option, Left/Right Control, Left/Right Shift, or Fn/Globe.
- **Right edge**: Slide up/down to adjust system volume (CoreAudio) with haptic step ticks.
- **Left edge**: Slide up/down to adjust display brightness (`DisplayServices`, with media-key fallback for external displays) with haptic step ticks.
- **Top edge**: Configurable row of **1–8 buttons**. Slide across to highlight and lift your finger to run. Defaults: **Notes**, **Screenshot**, **Show Desktop**, **Play/Pause**, **Mute**. Slide downward out of the top bar to cancel.
- **Bottom edge**: Slide left/right to skip backward/forward in media.
- **Corner taps**: Assign any action to any of the four corners (Bottom-Right defaults to **Mute**; Bottom-Left defaults to **Play/Pause**). Dragging out of a corner smoothly promotes into the adjacent edge slider instead of firing a tap.
- **Center shape gestures**: Draw a continuous stroke in the center area to trigger an action. Includes built-in shapes (`Circle`, `Checkmark`, `Caret ^`, `V`, `Z`, `L`) plus an interactive **Record Custom Shape** pad in Settings.
- **Two-or-more-finger passthrough**: While active, Holdpad keeps the pointer anchored and suppresses 1-finger move/click, while letting 2+ finger scrolls, secondary clicks, pinches, and Mission Control swipes pass straight through.
- **Actions**: Keyboard shortcut (with interactive recorder), Open App, Open File, Open URL, Media Controls, System Actions (Show Desktop, Mission Control, App Exposé, Launchpad, Screenshot, Spotlight, Lock Screen, Sleep Display, Brightness), and Run macOS Shortcut.
- **On-screen HUD & Haptics**: Translucent floating overlay showing the active bar, live sliders, media scrub, and real-time drawn stroke, paired with Force Touch / Magic Trackpad haptic ticks.
- **Per-app layouts**: Optionally override buttons, corners, and shapes per frontmost application, or disable Holdpad for specific apps.
- **Launch at Login**: Native `SMAppService.mainApp` toggle in Settings.

## Requirements

- **macOS 14.0+** (targeted at macOS 27 on Apple Silicon; compatible with macOS 14–27)
- **Xcode Command Line Tools** (`xcode-select --install`) — full Xcode is not required

## Build & Install

```bash
# 1. Run unit tests (simulated touch suite)
./scripts/test.sh

# 2. Build and ad-hoc sign dist/Holdpad.app
./scripts/build-app.sh

# 3. Install into ~/Applications/Holdpad.app and launch
./scripts/install.sh
```

To sign with a specific developer identity instead of ad-hoc (`-`):

```bash
CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./scripts/build-app.sh
```

### Uninstall

```bash
# Quit Holdpad and remove ~/Applications/Holdpad.app (keeps config.json)
./scripts/uninstall.sh

# Also delete ~/Library/Application Support/Holdpad
./scripts/uninstall.sh --purge
```

## Required Permissions

1. **Accessibility** (*Required*):
   - Go to **System Settings → Privacy & Security → Accessibility** and enable **Holdpad**.
   - **Why**: Used exclusively to (a) detect when your chosen activation modifier key is held/released via `CGEventTap`, (b) suppress 1-finger pointer move/click while active, and (c) synthesize configured keyboard shortcuts.
   - **Privacy**: Holdpad does **not** subscribe to `.keyDown` or `.keyUp` events — it observes only `.flagsChanged` for your chosen modifier key and never logs keystrokes or accesses the network.
   - *Note for ad-hoc signed builds*: Rebuilding with ad-hoc signing changes the app's CDHash; if Accessibility stops working after rebuilding, remove and re-add `Holdpad` (or toggle it off and on) in System Settings → Accessibility.
2. **Shortcuts / Automation** (*Optional*):
   - Only prompted by macOS if you bind a button, corner, or shape to **Run Shortcut** (`/usr/bin/shortcuts run <name>`).

## Configuration

All settings are saved as human-readable JSON at:

```
~/Library/Application Support/Holdpad/config.json
```

You can edit settings via the menu-bar **Settings…** window or inspect/back up `config.json` directly.

## How It Works

Holdpad is structured into two SwiftPM targets:

1. **`HoldpadCore`** (pure Swift library, platform-UI-independent, fully unit tested):
   - `GestureEngine`: Deterministic state machine translating modifier transitions and normalized `TouchFrame` snapshots into edge slider deltas, haptic step ticks, top-button highlights/triggers, media skips, corner taps vs. edge promotions, center shape strokes, and 2+ finger passthrough with post-lift cooldown.
   - `ShapeRecognizer`: Orientation-preserving `$1` Unistroke Recognizer (64-point resampling, uniform scaling, centroid translation, ±30° golden-section angular search) so directional shapes like `V` and `^` stay distinct while tolerating hand tilt.
   - `Config` / `LayoutResolver` / `ConfigStore`: Codable schema, per-app layout resolution, and atomic JSON storage.
2. **`Holdpad`** (macOS menu-bar app):
   - `MultitouchManager`: Dynamically loads `MultitouchSupport.framework` via `dlopen` (no private link flags), enumerates built-in MacBook trackpads and Magic Trackpads (filtering out Touch Bar / Magic Mouse by sensor dimensions), watches `AppleMultitouchDevice` via IOKit for hot-plugging, handles sleep/wake safely, and triggers direct trackpad haptics via `MTActuator` (with `NSHapticFeedbackManager` fallback).
   - `EventInterceptor`: Fail-safe `CGEventTap` observing only `.flagsChanged` and 1-finger mouse events (`mouseMoved`, `leftMouse*`). Never detaches mouse-cursor association (`CGAssociateMouseAndMouseCursorPosition`) so a crash can never freeze the pointer, and runs a 150ms watchdog while active to verify both Accessibility trust and live modifier state.
   - `AudioController` / `BrightnessController` / `ActionExecutor`: CoreAudio output volume & mute, `dlopen` of `DisplayServices.framework` for built-in brightness (with media-key fallback), CoreDock notifications (`Show Desktop`, `Mission Control`, `App Exposé`, `Launchpad`), `SACLockScreenImmediate`, `screencapture`, and `/usr/bin/shortcuts`.

## License & Acknowledgments

Released under the [MIT License](LICENSE).

Parts of the trackpad, event tap, audio, brightness and shortcut code are adapted from the MIT-licensed projects [SlideSense](https://github.com/shashvat1965/slidesense), [Macropad](https://github.com/irfanabdulhameed/Macropad) (which builds on [HoldPad by Razgas](https://github.com/Razgas/HoldPad)) and [TrackpadMod-Mac](https://github.com/harshv-iit/TrackpadMod-Mac), with [OpenMultitouchSupport](https://github.com/Kyome22/OpenMultitouchSupport) as a reference for the touch data layout. Their license notices are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md), which is also included in the app bundle.
