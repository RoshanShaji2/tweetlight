# MyIsland

A Dynamic Island for the Mac, written in Swift. Music, timers, files, calendar, to-dos
and more around the notch, with themes and features you can add yourself.

Needs macOS 14 or newer and Apple's free Command Line Tools.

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
| Music, Radio, Sound System, Car Dashboard, Timer, File Shelf, Downloads, Headphone Battery, Stocks and Crypto, Calendar, To-do, Battery, Volume and Headphones | Weather, System Stats, Clipboard, Quick Note, Mirror, Keep Awake, Colour Picker, Counter |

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

## If the build fails

Nothing installed is changed. The details are in `build-log.txt`.

After each rebuild, macOS may ask again for permission for Calendar, Camera, Spotify or Music.
