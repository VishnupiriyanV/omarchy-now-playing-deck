# Now Playing Deck

A music control plugin for the [Omarchy](https://omarchy.org/) shell. It adds a
now-playing widget to the bar, a rich popup (seek, volume, shuffle/repeat, synced
lyrics, visualizer, queue), a settings page, and a full-screen player.

It controls whatever you already play. Any player that exposes **MPRIS** works
(Spotify, mpv, VLC, browsers, and so on). It never plays music itself.

- Plugin id: `vishnupiriyanv.now-playing-deck`
- Kinds: `service`, `bar-widget`, `overlay`
- Based on the built-in `omarchy.media` plugin (it was created with
  `omarchy plugin clone omarchy.media`)

## Screenshots

![Full-screen player](preview.png)

| Popup | Settings page |
|---|---|
| ![Popup](screenshots/popup.png) | ![Settings page](screenshots/settings.png) |

## Features

**In the bar**
- Play/pause icon plus a scrolling "title · artist" label.
- Left click: play/pause. Middle click: next. Right click: open the popup.
- Mouse wheel: previous/next track, change volume, switch player, or nothing
  (setting `scrollAction`).
- Optional thin progress line under the widget (`barProgress`).
- The title hides as soon as playback is paused (`marqueeIdleSeconds`,
  `hideTitleWhenIdle`), leaving only the play/pause icon.

**In the popup** (right-click the widget)
- Cover art, title, artist, album (or the website for browser tabs).
- Transport row: back/forward N seconds, previous, play/pause, next.
- Seek bar with elapsed and total time.
- Shuffle and repeat (off / playlist / track).
- Volume slider. Click the speaker icon to mute.
- Visualizer (animated, or a real `cava` spectrum).
- Synced lyrics from [LRCLIB](https://lrclib.net).
- Queue, for players that expose an MPRIS TrackList.
- Player list when more than one player is running, with the website shown for
  browser sources.
- Colours taken from the album art and a blurred art backdrop (both on by default).
- Buttons for **full screen** and **settings** (the gear).

**Full-screen player**
- Large cover, title, artist, album, synced lyrics, visualizer, seek bar,
  transport, shuffle/repeat and volume.
- With no lyrics (or lyrics hidden) the cover is centred with the text below it.
- Keyboard control, listed below.

## Requirements

- Omarchy with the Quickshell-based shell (the `omarchy plugin` command exists).
- An MPRIS-capable player.
- Optional: `cava` for the real spectrum. Install with `omarchy pkg add cava`.
- Optional: network access for lyrics (LRCLIB) and for cover art that a player reports as a web link. Nothing else is fetched. See [Network use](#network-use).
- `curl` and `file` (both part of a standard Omarchy install) for the bounded lyric and cover downloads and the cover checks.

## Network use

Both downloads are made by `curl` with hard limits, never by the shell's own HTTP code, and are cancelled when the track changes or the popup or full-screen view closes.

| What | Where from | Limits |
|---|---|---|
| Synced lyrics | `https://lrclib.net` only, sending the track title, first artist and duration | https only, no redirects, 8 seconds, 256 KB |
| Cover art | Only when the player reports an `http(s)` image link; that download is the only network use besides lyrics | http or https, at most 3 redirects, 8 seconds, 5 MB |

Every cover reference a player reports (`http(s)`, `file://` or `data:image/;base64`) goes through the same checks before the image toolkit sees it. Other schemes are ignored. The bytes are staged in a private directory created with `mktemp -d` (mode 0700, random name) under `$XDG_RUNTIME_DIR`, and are shown only if all of these hold: at most 5 MB, a real PNG, JPEG, GIF or WebP judged from the bytes with `file` (not from the file name), and at most 4096 pixels per side and 16 million pixels in total. SVG, anything else, and anything that cannot be measured is refused. One staging directory exists per view (`now-playing-deck-art-popup.*` and `now-playing-deck-art-full.*`); it is replaced when the track changes and swept when the shell starts. The server hosting a remote cover can see your IP address, as with any player. Lyrics can be turned off with the `showLyrics` setting, and the blurred backdrop and cover colours with `blurBackdrop` and `coverColors`.

The `cava` visualizer reads a configuration that is created with `mktemp`, opened and deleted immediately, so no config file is left on disk.

## Install

```bash
omarchy plugin add https://github.com/VishnupiriyanV/omarchy-now-playing-deck.git --enable
omarchy restart shell
```

`omarchy plugin add` clones the repo into
`~/.config/omarchy/plugins/vishnupiriyanv.now-playing-deck/`. It only copies files and never
runs plugin code, and new plugins start disabled until you enable them. Update with
`omarchy plugin update vishnupiriyanv.now-playing-deck`.

To put the widget in your bar, enable it and move it where you like:

```bash
omarchy plugin enable vishnupiriyanv.now-playing-deck
omarchy bar move vishnupiriyanv.now-playing-deck --section left
```

## Remove

```bash
omarchy plugin remove vishnupiriyanv.now-playing-deck
```

This removes the plugin and its bar entry. Omarchy keeps a backup copy in a hidden
folder next to it, which you can delete. The only other files the plugin creates are
small `cava` config files in `$XDG_RUNTIME_DIR` (temporary, cleared at logout).

Overlay and service code is kept loaded by the shell, so after editing any file in
this folder run `omarchy restart shell`. Saving alone does not always reload it.

## Settings

Open the popup and click the **gear**. The page is grouped (Bar, Controls, Extras,
Look, Behaviour), has a **Back** button, and a **Reset** button that restores every
default. Changes are saved on the widget's entry in `~/.config/omarchy/shell.json`.

You can also set them by hand or from the command line:

```json
{ "id": "vishnupiriyanv.now-playing-deck", "scrollAction": "volume", "barProgress": "underline" }
```

```bash
omarchy bar set vishnupiriyanv.now-playing-deck scrollAction volume
```

| Key | Default | Values | What it does |
|---|---|---|---|
| `scrollAction` | `track` | `track`, `volume`, `source`, `none` | What the mouse wheel does over the bar widget |
| `volumeStep` | `5` | 1 to 25 | Percent per wheel step when `scrollAction` is `volume` |
| `barProgress` | `none` | `none`, `underline` | Thin progress line under the widget |
| `maxLabelWidth` | `180` | 60 to 600 | Width of the title area in the bar (px) |
| `marqueeIdleSeconds` | `0` | 0 to 300 | Seconds after pausing before the title is hidden (0 = immediately) |
| `hideTitleWhenIdle` | `true` | on/off | Hide the title when idle. Off = keep it and only stop scrolling |
| `skipSeconds` | `10` | 0 to 60 | Back/forward buttons. 0 hides them |
| `showProgress` | `true` | on/off | Seek bar in the popup |
| `showVolume` | `true` | on/off | Volume slider in the popup |
| `showMute` | `true` | on/off | Click the speaker icon to mute |
| `showShuffleRepeat` | `true` | on/off | Shuffle and repeat buttons |
| `visualizer` | `animated` | `animated`, `cava`, `off` | Popup visualizer (see Notes) |
| `showLyrics` | `true` | on/off | Synced lyrics in the popup |
| `showQueue` | `true` | on/off | Queue, only shown for players that have a TrackList |
| `showFullscreen` | `true` | on/off | Full-screen button in the popup |
| `coverColors` | `true` | on/off | Tint sliders, bars and queue highlight from the cover |
| `blurBackdrop` | `true` | on/off | Blurred cover behind the popup |
| `trackToast` | `false` | on/off | Show the shell OSD with the title when the track changes |
| `toastSeconds` | `3` | 1 to 10 | How long the toast stays |
| `pauseOthers` | `false` | on/off | Pause other players when one starts |
| `siteAware` | `true` | on/off | Show the website (YouTube, Netflix, ...) for browser tabs |

## Full screen

Open it with any of these:

- The **⛶** button in the popup.
- The key binding **`SUPER + CTRL + M`** (added to `~/.config/hypr/bindings.lua`).
- `omarchy-shell shell toggle vishnupiriyanv.now-playing-deck`

Close it with **Esc**, **Q**, the **×** button, or the same toggle again.

| Key | Action |
|---|---|
| `Space` | Play / pause |
| `←` / `→` | Back / forward 10 seconds |
| `Shift` + `←` / `→` | Previous / next track |
| `N` / `P` | Next / previous track |
| `↑` / `↓` | Volume up / down (5%) |
| `M` | Mute |
| `S` | Shuffle |
| `R` | Repeat |
| `L` | Show or hide lyrics |
| `V` | Cycle the visualizer: `cava`, `animated`, `off` |

The Lyrics and Visualizer buttons bottom-left do the same as `L` and `V`. These
two choices are not saved. Full screen opens on the default monitor.

## Commands (IPC)

Bind these to keys, or call them from scripts:

```bash
omarchy-shell vishnupiriyanv.now-playing-deck <command>
```

| Command | Action |
|---|---|
| `volumeUp` / `volumeDown` | Change player volume by `volumeStep` |
| `mute` | Mute or restore volume |
| `seekForward` / `seekBack` | Skip by `skipSeconds` (10 if hidden) |
| `shuffle` | Toggle shuffle (`unsupported` if the player has none) |
| `repeat` | Cycle repeat |
| `popup` | Open or close the popup |
| `settings` | Open the popup on its settings page (run again to go back) |
| `fullscreen` | Toggle the full-screen player |

Play/pause, next and previous come from the shell's own `media` target
(`omarchy-shell media playPause`) and your keyboard media keys.

Example binding for `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + CTRL + M", "Fullscreen player", "omarchy-shell shell toggle vishnupiriyanv.now-playing-deck")
```

## Notes and limitations

- **`cava` and the microphone icon.** `cava` records your output device (what is
  playing), never the microphone. Omarchy's stock Microphone widget still turns red
  while any program records, so the icon lights up while `cava` runs. That is why the
  popup visualizer defaults to `animated` (no audio capture). Full screen uses `cava`
  by default. The "Microphone access started" notification from the Advanced Audio
  Control plugin is avoided by naming the stream like the shell's own.
- **Do not mute `cava`'s stream.** PipeWire remembers mute per application name, so
  every later `cava` stream starts silent and the bars stay flat. If that happens, run
  `cava`, then `pactl set-source-output-mute <id> 0`.
- **Queue** needs a player with an MPRIS TrackList. It only asks a player for its
  TrackList after the player reports `HasTrackList`.
- **Site names** come from the track URL a browser reports. Firefox and Zen report no
  position or length, so seek and lyric sync do not work for them.
- **Lyrics** come from LRCLIB and some tracks have none ("No synced lyrics found").
- **Cover colours** are an average of the cover, brightened if too dark. If the image
  cannot be read, the theme accent is used.
- `quickshell` crashed twice during shell startup while I was developing this (a Qt
  render-thread crash). The cause is not known.

## Files

| File | Purpose |
|---|---|
| `manifest.json` | Plugin id, kinds, settings schema |
| `BarWidget.qml` | Bar widget, popup, settings page, IPC |
| `Fullscreen.qml` | Full-screen overlay |
| `Service.qml`, `MediaModel.js` | MPRIS service (from `omarchy.media`) |
| `Lyrics.js` | LRC parsing |
| `LyricsLoader.qml` | Bounded LRCLIB download |
| `ArtLoader.qml` | Bounded cover-art download |
| `Queue.js` | MPRIS TrackList parsing |
| `LICENSE` | MIT licence |

## Credits

Built on Omarchy's `omarchy.media` plugin (MIT, Copyright (c) David Heinemeier Hansson). This plugin is also MIT licensed, see `LICENSE`. Lyrics by [LRCLIB](https://lrclib.net).
