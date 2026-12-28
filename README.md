# Nook Bar for Denial

A sidebar for the [Denial](https://github.com/denialwm/denial) desktop, from
[Licorice Plugins](https://github.com/licorice-plugins). It slides in from the left
edge of the screen and holds, on one page:

- your banner, photo and name, with buttons for captures, settings and power;
- brightness, volume and microphone;
- buttons for the network, Bluetooth, Do not disturb, sound, microphone, dark mode,
  airplane mode and the power profile;
- your notifications;
- the music that plays, with lyrics if you want them;
- a calendar, tasks and timers;
- screenshots and screen recording.

The plugin's package and ID is `licorice_nook_bar`. Use it in commands, shortcuts and
settings.

<p align="center">
  <img src="docs/screenshots/first-page.png" width="38%" alt="The first page of the sidebar: banner, sliders, quick buttons, notifications, player and date">
  <img src="docs/screenshots/settings.png" width="58%" alt="The settings page of the plugin: left edge, fullscreen, online lyrics, transparency and blur">
</p>

Real captures: the first page of the sidebar, and its settings page in
[Desktop Settings for Denial](https://github.com/licorice-plugins/licorice_desktop_settings).

## Contents

- [Requirements](#requirements)
- [Install](#install)
- [Update](#update)
- [Go back or remove](#go-back-or-remove)
- [Use](#use)
- [Privacy](#privacy)
- [Known limits](#known-limits)
- [Development](#development)
- [License](#license)

More in `docs`:

| Page | What it covers |
| --- | --- |
| [Features](docs/features.md) | Every part of the sidebar, one by one |
| [Configuration](docs/configuration.md) | Every setting, its default, where it is saved and what Reset does |
| [Privacy and network](docs/privacy.md) | What the code reads, writes, runs and sends |
| [Troubleshooting](docs/troubleshooting.md) | Messages the sidebar shows, and what to do |
| [Architecture and tests](docs/architecture.md) | How the code is laid out and how to check a change |

## Requirements

- Denial v0.7.7. The sidebar is built against its SDK, with Dart 3.14.
- The `denial-plugins` command, which comes with Denial.

The programs below are optional. Without one of them only its own feature is
missing, and the sidebar says so. They are looked for in `/usr/bin` and are never
downloaded.

| Program | Used for |
| --- | --- |
| `grim` | Screenshots |
| `slurp` | Choosing a region, for screenshots and recordings |
| `gpu-screen-recorder` | Screen recording |
| `ffmpeg`, `ffprobe` | A video as the banner |
| `xdg-open` | **Open folder**, after a capture |

Some parts also use services of the system:

- **A desktop portal** with a folder dialog (`xdg-desktop-portal` and a backend for
  it) for **Choose folder**.
- **NetworkManager** for the state of a network cable.
- **An `env` with `--default-signal`** (GNU coreutils 8.31 or later) for recording.
  Without it Stop would not work, so nothing is recorded.

## Install

With Denial running, paste this line in a terminal:

```sh
denial-plugins add https://github.com/licorice-plugins/licorice_nook_bar.git && denial-plugins apply
```

`apply` builds all the plugins you selected and switches the desktop to them.

### If you had it as `denial_sidebar`

The package was renamed, so Denial sees a new plugin. Swap the two in one go;
your settings and shortcuts are kept, and [this stays behind](docs/configuration.md#what-stays-after-removal):

```sh
denial-plugins remove denial_sidebar && denial-plugins add https://github.com/licorice-plugins/licorice_nook_bar.git && denial-plugins apply
```

### First use

To open the sidebar, rest the mouse on the left edge for a moment, or swipe in from
it with a finger. Escape or a click outside closes it.

**The dashboard.** On first use the sidebar turns off the hover edge of Denial's
own dashboard, so that the two do not open together. It does that once, and changes
nothing else about the dashboard. The bar button and the touch swipe still open it.
[Give the edge back](#go-back-or-remove) before you remove the sidebar.

### With Denial's own recording tile

Denial has a recording tile of its own, which needs another program,
`screen-record`. The sidebar does not use it. If you want both, clone this
repository, keep the folder, and run `tool/install.sh` in it instead of the line
above. The script builds `screen-record` from
[Phonewave](https://github.com/denialwm/phonewave) with `git`, `cargo` and `make`,
then adds the plugin. It says what it will do and asks first.

## Update

```sh
denial-plugins apply --update
```

This moves every plugin that you added from Git to its newest revision, not only
this one. If you installed from a cloned folder, run `git pull` in it and then
`denial-plugins apply`.

Settings are kept.

## Go back or remove

1. Open Sidebar preferences and press **Restore dashboard edge**. None of the
   commands below does that. If the sidebar is already gone, turn the dashboard's
   hover trigger on in Denial Settings.
2. Run one of these:

| Command | What it does |
| --- | --- |
| `denial-plugins undo` | Goes back to the plugins that ran before |
| `denial-plugins remove licorice_nook_bar && denial-plugins apply` | Removes only this plugin |

Your settings, screenshots and recordings stay. If `tool/install.sh` installed
`screen-record`, it stays too, as `/usr/bin/screen-record`. See
[what is left behind](docs/configuration.md#what-stays-after-removal).

## Use

- **Shortcut.** There is none at first. Sidebar preferences suggests a free one and
  saves it only when you press Add. The actions are `licorice_nook_bar.toggle`,
  `licorice_nook_bar.open` and `licorice_nook_bar.close`.
- **The icons beside your name** take a screenshot, choose what to capture, open
  Capture settings, Sidebar preferences, Denial Settings and the power controls.
- **Sliders.** Drag, scroll, or use the arrow keys, Page Up, Page Down, Home and End.
- **Buttons.** Those with an arrow open a screen with details, also with a right click.
- **Notifications** are Denial's own. Drag one sideways, or press Delete, to
  dismiss it.
- **Bottom card.** The arrow opens the calendar, tasks and timers. A timer goes on
  while the sidebar is closed, but not after Denial restarts. It makes no sound.
- **Banner.** A picture, GIF, animated WebP or video. Without one, the wallpaper is
  shown. Click the banner to change it. Each tab of the picker, Pictures, Wallpapers
  and Videos, has a folder of its own: **Choose folder** sets where it starts, and the
  round arrow, **Use default folder**, returns to the usual one.
- **Look.** Sidebar preferences has transparency and blur. Colors come from Denial's
  theme.
- **Name and photo** come from your Denial profile. Settings → Nook Bar for Denial can
  replace them.
- **Fullscreen.** Hide in fullscreen keeps the sidebar away while any window, on any
  monitor, is fullscreen.

[Features](docs/features.md) goes through each of these in detail.

### Captures

- Choosing in the menu captures nothing; only the camera button does. The sidebar
  leaves the screen first.
- Screenshots are PNG, in `Pictures/Screenshots`. Recordings are MP4 at 60 fps, in
  `Videos/Recordings`. Capture settings changes the folders, the display and whether
  the pointer shows. An existing file is never replaced.
- Sound is off at first. You can record the system audio, a microphone, or both. If
  a chosen source is missing, nothing is recorded; no other one takes its place.
- While it records, a small control with the time and **Stop** stays on the monitor.
  Drag it to move it, drag an edge to resize it. **It is part of the video** when you
  record the whole monitor, and so is the sidebar if you open it.
- If the recorder does not stop within ten seconds, the control offers **Force
  stop**. The video may then be incomplete.

## Privacy

- **Lyrics are off until you allow them.** Then the title, artist, album and length
  of the track go to [LRCLIB](https://lrclib.net). This is only for the Spotify
  application. Turn it off in Sidebar preferences. Lyrics are kept in memory only.
- **Album art** is read from the address that the player gives, which may be on the
  internet. This does not depend on the lyrics setting.
- The sidebar itself sends nothing else. Your photo, banner, screenshots and
  recordings are not uploaded. There is no telemetry.
- The profile is read from Denial's own profile folder and never written.

[Privacy and network](docs/privacy.md) lists each request, file and program.

## Known limits

- **Reset does not clear the banner picker's folders.** Press **Use default folder**
  in each tab for that. Reset also keeps your name, photo, tasks, Capture settings,
  dashboard edge and shortcut, and it never deletes a picture, video or capture.
- **Smooth edges are only the sidebar's.** Denial v0.7.7 draws rounded shapes without
  smoothing. The sidebar draws its own shapes with a soft edge. Nothing changes in the
  rest of the desktop, so other panels can still show hard steps.
- The strip at the left edge is 8 px wide and covers the middle half of the height.
  Clicks there do not reach a window below. You can turn it off in Sidebar preferences.
- Denial's touch swipe for the dashboard starts at the same edge, so a finger may
  open the dashboard. Moving the dashboard to another edge avoids that.
- A launcher or dashboard at the left edge overlaps the strip.
- A recording stays on one monitor. A screenshot region may cross monitors.
- With more than one player the sidebar prefers Spotify, and Denial's own media
  controls follow. Pick another in the list to change that.
- Lyrics are as well timed as the positions that the player reports.
- An animated banner with more pixels than 1920 x 1080 shows its first frame only.
- AVIF and HEIC pictures cannot be a banner.
- Bluetooth battery levels are not shown; Denial's public API does not have them.
- The format of the Denial profile is internal to Denial. If it changes, your account
  name and an icon are shown.
- The sidebar is in English only.

### Not tried live

The sidebar was installed and used on one computer, with one monitor at 150%.
Everything else rests on automated tests with stand-ins. Not tried live:

- more than one monitor, rotated monitors and other scales;
- Force stop, and a sound source that is unplugged while recording;
- the recording control by touch;
- plugging a network cable in and out, and a cable together with Wi-Fi;
- `tool/install.sh`, including the build of `screen-record`.

## Development

Point `pubspec_overrides.yaml` at the `denial_sdk` and `denial_flutter_sdk` of the
installed Denial kit, and use the Flutter and engine of that kit:

```sh
dart analyze --fatal-infos
dart format --output=none --set-exit-if-changed lib test tool
flutter test --enable-impeller
```

The pictures in `test/goldens` match that engine only. The tests use no real
hardware, network, screen or sound. [Architecture and tests](docs/architecture.md)
has the steps in full and a map of the code.

Found a problem? Open an issue in this repository. Leave out private things that a
screenshot or log may show, such as network names and notifications.

## Trademarks

Licorice Plugins is not affiliated with the Denial project. Denial™ and the
Denial logo are trademarks of Doctor Logix. See the
[trademark policy](https://github.com/denialwm/denial/blob/main/TRADEMARKS.md).

## License

GPL-3.0-only. See [LICENSE](LICENSE). Credits, and the license of the wallpaper in
some test pictures, are in [PROVENANCE.md](PROVENANCE.md).
