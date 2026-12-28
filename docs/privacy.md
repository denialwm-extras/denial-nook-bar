# Privacy and network of Nook Bar for Denial

[Back to the README](../README.md)

This page describes what the code of the sidebar does. There is no account, telemetry,
analytics or update check in it.

## What goes to the internet

There are two cases, both about music.

### Lyrics

**Off until you turn it on**, and only for the Spotify application. For a browser that
plays Spotify, or any other player, nothing is asked.

| Request, over HTTPS | What it sends |
| --- | --- |
| `lrclib.net/api/get` | Title, artist, album and length of the track |
| `lrclib.net/api/search`, only if the first has no time for each word | Title and artist |

- Like any web request, it also shows your IP address to the service.
- The request names the program: `LicoriceNookBar/0.0.0`, with the address
  `github.com/licorice-plugins/licorice_nook_bar`, an earlier name of this repository. It has nothing that identifies you.
- Requests are made only while the sidebar is open.
- The answers of the last 20 songs are kept in memory, and are never written to disk.
- When the service asks to wait, the sidebar waits.

To stop it, turn off **Online lyrics** in Sidebar preferences or on the player.

### Album art

A player gives the address of its cover. If that is a file, it is read from your
computer. If it is an `https` address, the picture is downloaded from there, which shows
your IP address to that server. The address is chosen by the player. Addresses with plain
`http` are not used.

This is **not** covered by the lyrics setting, and there is no switch for it.

## What stays on your computer

- Notifications are Denial's own. The sidebar shows them and does not save or send them.
- Captures go only to the folder you chose.
- Banner videos are read by `ffmpeg` with only local files allowed. Playlists and streams
  are refused, so that a file cannot make it use the network.
- A Wi-Fi password is handed to Denial's network service. The sidebar does not save it.

Wi-Fi, Bluetooth, sound and power go through Denial's public SDK. What those parts of the
system do is not up to the sidebar.

## Files it reads

| File | Why |
| --- | --- |
| Denial's settings | Its own options, the theme and the dashboard edge |
| `~/.config/denial/plugins/denial_desktop/profile/` | Your name and photo. Never written |
| `~/.config/user-dirs.dirs` | Where Pictures and Videos are |
| `/proc/uptime` | How long the computer has been on |
| The folder open in the banner picker | Names, and small pictures of the files |
| The banner, photo and cover files | To show them |

## Files it writes

- its options, through Denial;
- a still frame of a video banner, in `~/.cache/denial/licorice_nook_bar/banner/`;
- your screenshots and recordings. While a screenshot is being made, there is a hidden
  file `.licorice-nook-bar-….part` in the same folder.

## Programs it runs

| Program | When |
| --- | --- |
| `/usr/bin/grim`, `/usr/bin/slurp` | You take a screenshot or choose a region |
| `/usr/bin/gpu-screen-recorder` | You record, or the recording page lists the audio sources |
| `/usr/bin/ffmpeg`, `/usr/bin/ffprobe` | You use a video banner, or the picker shows videos |
| `/usr/bin/xdg-open` | You press Open folder |
| `/usr/bin/env`, `/bin/sh` | To start the recorder and the file manager with normal signals |

It also talks to the desktop portal (folder dialog), the notification service (saved and
failed captures) and NetworkManager (state of the cable, read only) over D-Bus.

## Recording

- Nothing is recorded until you press the button, and system audio and microphone are off
  at first.
- There is always a control on the screen when a recording begins. If the monitor it is on
  goes away and no other is left, the recording stops.
- Recording goes on while the session is locked, until you stop it.
- Notifications that appear on the monitor are in the video.

## The install script

`tool/install.sh` is optional. If `screen-record` is missing, it downloads Phonewave from
GitHub at one fixed commit and lets `cargo` download its libraries. It lists all this and
asks before it starts.
