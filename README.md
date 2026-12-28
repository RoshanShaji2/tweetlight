# Tweetlight

**A Dynamic Island for the Mac.** Music, timers, AirDrop, calendar, system stats and 20+ other
live activities around the MacBook notch, with a full theme editor and a plug-in system for
new features.

![Swift](https://img.shields.io/badge/Swift-5-F05138?logo=swift&logoColor=white)
![SwiftUI](https://img.shields.io/badge/SwiftUI%20%2B%20AppKit-blue)
![macOS](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)
![Dependencies](https://img.shields.io/badge/dependencies-none-brightgreen)

## Highlights

- **Native and dependency-free:** about 12,000 lines of Swift (SwiftUI and AppKit), built
  with Apple's command-line compiler. No Xcode project and no third-party packages.
- **Plug-in architecture:** every feature subclasses one `Feature` base class and registers
  in a single list. A `FeatureHub` orders them, decides which one owns the notch, and only
  runs the tab you are looking at, so the island opens fast.
- **Deep macOS integration:** CoreAudio (volume, outputs, which app is recording), AppleScript
  (Spotify and Music), EventKit (calendar), AVFoundation (camera, radio), a `CGEventTap`
  for the brightness and volume keys, `NSSharingService` (AirDrop) and `Progress` (downloads).
- **Live theme editor:** 53 theme values, each with a control, previewed on the real island
  as you edit. 24 built-in themes, 12 volume-control styles and 3 brightness-control styles.
- **Security and privacy by design:** hardened runtime, no tracking, HTTPS only, API keys kept
  out of settings and git, clipboard history that skips passwords, and imported settings
  that can't run anything until you switch it on. See [Privacy and security](#privacy-and-security).

## Architecture

```mermaid
flowchart LR
    subgraph Features
        M[Music] --- T[Timer] --- A[AirDrop] --- X[24 more]
    end
    Features -->|compact item, peek, page| H[FeatureHub]
    S[SettingsStore<br/>themes and settings] --> H
    H --> I[IslandState]
    I --> V[IslandView<br/>SwiftUI]
    V --> P[Notch panel<br/>AppKit]
    E[Pointer, keys,<br/>file drags] --> P
```

| Part | Role |
|---|---|
| `Sources/Features/` | One file per feature, each a `Feature` subclass |
| `Feature.swift` | Base class and `FeatureHub`: ordering, notch priority, which tab is live |
| `IslandView.swift` | The island's shape, closed and open views, shared controls |
| `App.swift` | The notch panel, pointer and key handling, menus, Settings window |
| `Settings*.swift` | Settings window, theme gallery and editor, live preview |
| `Themes.swift`, `Background.swift`, `Trim.swift` | Built-in themes and how they are drawn |

## Install

Needs macOS 14 or newer and Apple's free Command Line Tools (the script offers to install them).

```bash
git clone https://github.com/RoshanShaji2/tweetlight.git
cd tweetlight
bash build.sh
```

| Task | Command |
|---|---|
| Install or update | `bash build.sh` |
| Remove | `bash build.sh --uninstall` |

Open Settings from the gear in the island, or the capsule icon in the menu bar.

## Using it

- Point at the notch to open it, or set it to open on a click in Settings > General.
- Swipe sideways with two fingers to change tabs. Escape closes it.
- Click into a text field to type. Your current app stays active.
- Two things at once? The second one gets its own small bubble.

## Features

| On from the start | Off until you switch it on |
|---|---|
| Music, Radio, Sound System, Car Dashboard, Timer, File Shelf, AirDrop, Downloads, Headphone Battery, Camera and Mic Light, Stocks and Crypto, Calendar, To-do, Battery, Volume and Headphones | Brightness and Volume on the Notch, World Clocks, Network Speed, Weather, System Stats, Clipboard, Quick Note, Mirror, Keep Awake, Colour Picker, Counter |

**Arranging**: in Settings > Features, the ones in use come first: drag them to order the tabs. Each
feature's menu chooses where it shows: as a tab, beside the notch, or both, and whether it
goes first or gives way when two want the notch. Right-click a tab in the island to move or
hide it.

**Car Dashboard** shows real numbers: the rev meter is the processor, the speedometer is the
download speed, fuel is the battery and temperature is memory use.

**Radio** has six presets. Press an empty one to search. Stations come from
radio-browser.info, which also gets a count each time you play one.

**Music** can look like a cassette, a record player or a car stereo: Appearance > Music.
The moving bars follow play and pause, they don't measure the sound.

**Sound System** has twelve volume controls, from a brushed metal knob to a mixer fader.
Choose one under Appearance > Volume, or right-click the control. Scroll over it to change
the volume, and double-click a knob to mute.

**File Shelf** also catches new screenshots. Turn that off under its Options.

**Timer** has a dial: drag around it to set the time (one turn is an hour), or scroll over
it. You can turn it while the timer runs too. The middle button starts and pauses. It also
has a stopwatch with laps, and focus sessions with breaks and a long break every fourth
round. Choose the sound, a label and the focus lengths under its Options.

**AirDrop**: drag files over the island, then let go on the right half to send them with
AirDrop, or on the left half to keep them on the shelf.

**Brightness and Volume on the Notch** shows the keys' changes on the island instead of the
grey macOS box. It needs Accessibility permission to catch those keys, and nothing else is
read. Brightness works on the built-in screen. Hold Option and Shift for smaller steps. The
app is signed fresh each build, so after a rebuild switch Tweetlight off and on again in
System Settings > Privacy & Security > Accessibility.

**Brightness and Keyboard Light** has sliders for the built-in screen and the keyboard
backlight, quick Night, Day and Full buttons, Keys off, and Auto keys (follow the room's
light). It has three looks: Bars (like Control Centre on a Mac), iPhone (tall sliders and
round buttons) and Rings. Pick one under Appearance > Lights, or right-click the tab. macOS has no public way to set either, so it uses the system library that Control
Centre uses, and hides a slider this Mac doesn't support. Keyboards with light keys show
their changes on the notch when Brightness and Volume on the Notch is on.

**Camera and Mic Light** shows a green light while another app uses the camera and orange
for the microphone, and names the app that is recording sound.

**World Clocks** shows your time and up to three cities. **Network Speed** shows download
and upload speed with a one-minute graph, and can sit beside the notch.

**Downloads** and **Headphone Battery** only get a tab while there is something to show.

**Stocks and Crypto** shows prices and nothing more. Crypto is from CoinGecko and needs no
key. US stocks need your own free Finnhub key, for personal use. The key stays in a file on
your Mac and is not part of exported settings.

Weather sends your city name to open-meteo.com and nothing else. Clipboard history
stays in memory and is gone when the app quits.

## Themes

Settings > Themes has 13 essentials, 8 car themes and 3 old music players. Details include
racing stripes, carbon fibre, a rev counter, a cabin light strip, a starry roof and wood
grain. Any theme can use them: pick one under Appearance > Detail.

The top of Settings shows the real island, live: every change appears there as you make it.
Click its tabs to look around, or switch it to Closed or New song.

Appearance is a full theme editor. It covers background, detail, text,
buttons, tabs, corners, outline, shadow, music player, volume control, sound bars, glow, gauges, screens and
motion. Undo your changes, update your own theme, or save the result as a new one. Built-in themes live in `Sources/Themes.swift`.

## Add a feature without code

Settings > Features > Add Your Own. Three types:

- **Command**: shows what a shell command prints, refreshed on a schedule. Test it before saving.
- **Buttons**: open websites, apps, files or Apple Shortcuts.
- **Note**: text you want in view.

## Add a feature in Swift

1. Copy `Sources/Features/CounterFeature.swift` and rename the types inside.
2. Give it its own `id`, `name`, `icon` (an SF Symbol name), `summary` and `tint`.
3. Add it to the list in `Sources/Features/AllFeatures.swift`.
4. Run `bash build.sh`.

What a feature can set:

| Member | Use |
|---|---|
| `page()` | The view when the island is open, about 100 pt tall |
| `compact` | Icon and text beside the notch when it is closed |
| `showPeek(_:)` | Message that drops down from the closed island |
| `options()`, `hasOptions` | Adds an Options button in Settings |
| `badge()`, `hasBadge` | Small view at the top right |
| `acceptsFiles`, `receive(files:)` | Take files dropped on the island |
| `start()`, `stop()` | Feature switched on or off |
| `islandOpened()`, `islandClosed()` | Start and stop work, so nothing runs unseen |

Use `@Environment(\.ink)` and `@Environment(\.accent)` for colours, so the feature
stays readable on any background. Ready-made parts are in `IslandView.swift`:
`MessagePage`, `PillButton`, `CircleButton`, `RoundButton`, `WaveBars`, `IslandField`, `CountdownText`, `ProgressRing`,
`LevelBar` and `Artwork`.

## Privacy and security

- No accounts, no server and no tracking. It only contacts open-meteo.com (your city name),
  radio-browser.info, CoinGecko, Finnhub (if you add a key) and Spotify's artwork server,
  always over HTTPS, plus whatever your own features open or fetch.
- Your Finnhub key is kept in a file only your Mac account can read, never in settings or here.
- Clipboard history stays in memory and skips anything password managers mark as secret.
- Brightness and Volume on the Notch only listens to the media keys, never to typing.
- Your own features in an imported settings file start switched off.
- The app is signed with the hardened runtime, so other programs can't load code into it.

## If the build fails

Nothing installed is changed. The details are in `build-log.txt`.

After each rebuild, macOS may ask again for permission for Calendar, Camera, Spotify or Music.

## Copyright

© 2026 Roshan Shaji. All rights reserved. The code is published to read and build for evaluation; no licence is granted to copy, modify or redistribute it.
