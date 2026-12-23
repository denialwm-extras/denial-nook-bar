# Features of Denial Nook Bar

[Back to the README](../README.md)

- [Opening and closing](#opening-and-closing)
- [Header and profile](#header-and-profile)
- [Banner](#banner)
- [Brightness, volume and microphone](#brightness-volume-and-microphone)
- [Quick buttons](#quick-buttons)
- [Connections](#connections)
- [Sound](#sound)
- [Notifications](#notifications)
- [Media](#media)
- [Lyrics](#lyrics)
- [Calendar, tasks and timer](#calendar-tasks-and-timer)
- [Screenshots](#screenshots)
- [Screen recording](#screen-recording)
- [Power](#power)
- [Sidebar preferences](#sidebar-preferences)
- [Theme and look](#theme-and-look)

## Opening and closing

| Way | What happens |
| --- | --- |
| Mouse at the left edge | Opens after the pointer rests there for 0.18 s |
| Finger from the left edge | Opens after a swipe of 40 px inward |
| Shortcut | Opens or closes, on the monitor you are using |
| Escape, or a click outside | Closes |

- The strip at the edge is invisible, 8 px wide and covers the middle half of the
  height. It leaves the corners alone and starts after a bar on the left.
- A pointer that was already at the edge has to leave it once before it can open the
  sidebar. Dragging something to the edge does not open it either.
- Opening from the edge leaves the keyboard with your window until you press inside
  the sidebar. Opening with a shortcut gives it the keyboard at once.
- The sidebar is not shown while the session is locked.
- With **Hide in fullscreen** on, it stays away while any window, on any monitor, is
  fullscreen.

The actions for shortcuts are `denial_sidebar.toggle`, `denial_sidebar.open` and
`denial_sidebar.close`.

### The dashboard edge

Denial's dashboard can open from a hover edge too. On first use, if the sidebar opens
from the left edge, it turns off that hover once and remembers what it was. It does
not touch the dashboard's place, size or margin. After that only you change it:
Sidebar preferences has **Turn off dashboard edge** and **Restore dashboard edge**. If
the hover is on again and the two edges meet, the sidebar offers to turn it off, with
Undo.

## Header and profile

The first card shows the banner, your photo, your name and how long the computer has
been on. Beside them, from left to right:

1. the camera, which takes the screenshot or starts the recording you chose;
2. an arrow with the capture options;
3. Capture settings;
4. Sidebar preferences;
5. Denial Settings;
6. Power.

Name and photo come from your Denial profile. Settings → Sidebar has **Your name** and
**Avatar file** to replace them only here. Without a profile, your account name and an
icon are shown.

## Banner

<img src="../test/goldens/first-page-light-banner.png" width="360" alt="The banner picker">

Click the banner, or **Change** in Sidebar preferences. Nothing is saved before the
last button.

### 1. Choose a file

There are three tabs, each with a folder of its own:

| Tab | Usual folder |
| --- | --- |
| Pictures | Your Pictures folder, from `user-dirs.dirs` |
| Wallpapers | Denial's wallpaper folder |
| Videos | Your Videos folder, from `user-dirs.dirs` |

- **Choose folder** opens the folder dialog of the system. The sidebar makes room for
  it and comes back to the same place. Your choice is saved for that tab only. Cancel
  changes nothing.
- **Use default folder**, the round arrow, appears once a tab has a folder of its own.
  It goes back to the usual one.
- Folders open in place. The arrow above the list goes back.
- One folder is read at a time, up to 2000 files. Hidden files and folders are left
  out.
- If a chosen folder is gone, the picker says so and the choice is kept until you
  change it.

| Kind | Names that are listed |
| --- | --- |
| Pictures | `png` `jpg` `jpeg` `gif` `webp` `bmp` |
| Videos | `mp4` `m4v` `mkv` `webm` `mov` `avi` `ogv` `mpg` `mpeg` `ts` `flv` `wmv` |

What a file really is gets read from its content, not from its name.

### 2. Fit it

**Next** shows the file on the real header:

| Choice | Result |
| --- | --- |
| Fill | Fills the banner and crops the rest. Drag to move it, or press Center |
| Fit | Shows the whole picture. Empty space uses the theme color |
| Stretch | Stretches the picture to the banner |

**Play animation** or **Play video** decides if it moves. **Use banner** saves.
**Remove**, in the first step, goes back to the current wallpaper.

### Limits

- Animations and videos run only while the sidebar is open, without sound, and not
  while Reduce motion is on in Denial.
- Videos play at up to 30 frames a second. They need `ffmpeg` and `ffprobe`.
- An animation with more pixels than 1920 x 1080 shows its first frame only.
- Pictures over 16384 px on a side, or 200 megapixels, are refused.
- AVIF and HEIC are not supported.

## Brightness, volume and microphone

Three sliders. Drag them, scroll over them, or focus one and use the arrow keys, Page
Up, Page Down, Home and End. A level that the system does not offer is shown as
unavailable.

## Quick buttons

| Button | Press | Arrow or right click |
| --- | --- | --- |
| Wi-Fi or Ethernet | Turns Wi-Fi on or off | [Connections](#connections), Network |
| Bluetooth | Turns it on or off | Connections, Bluetooth |
| Do not disturb | Turns it on or off | |
| Sound | Mutes or unmutes the output | [Sound](#sound), Output |
| Microphone | Mutes or unmutes the input | Sound, Input |
| Dark mode | Switches Denial between light and dark | |
| Airplane mode | Turns it on or off | |
| Power profile | Next profile | Power saver, Balanced, Performance |

When a network cable is in use, the first button shows Ethernet and opens Connections.
Below the buttons is the **Hide in fullscreen** switch.

## Connections

- **Network.** The state of a cable, a switch for Wi-Fi, and the networks in reach.
  You can connect, type a password, disconnect and forget a saved network. A kind of
  security that Denial does not support is marked as such. The cable is only shown;
  the sidebar never changes it.
- **Bluetooth.** Your devices and those nearby. Connect, disconnect, pair and remove.
  When a device asks for a code, the question is shown here.

**Scan** looks for networks or devices again.

## Sound

- **Output.** Which device plays, the volume of everything, and the volume of each app
  that plays now. Each app can use an output of its own.
- **Input.** Which microphone records, and its volume.

**Sound settings** opens the page in Denial Settings.

## Notifications

They are Denial's own notifications, grouped by app.

- Drag one sideways, or focus it and press Delete, to dismiss it.
- Open a notification for its whole text, its actions, Copy and Dismiss.
- A pin and **Kept by the app** mark one that its app does not let you clear.
- The bell silences notifications. It is the same switch as Do not disturb.
- The button on the right is **Clear all**.

On a short screen, or with the bottom card open, the list gives way to its count.
Press it to see the notifications on a screen of their own.

## Media

The card shows the cover, title and artist of what plays, with Previous, Play or
Pause, Next, and a bar to move in the track, as far as the player allows.

With more than one player, **Switch player** lists them. The sidebar prefers the
Spotify application until you pick another. Your pick holds while that player runs, and
Denial's own media controls follow it.

## Lyrics

<img src="../test/goldens/lyrics-960-dark-text1.0.png" width="360" alt="Lyrics that follow the music, with the sung word larger and glowing. The lyrics are invented for the test">

Lyrics are **off at first** and only work with the Spotify application. The sidebar
says what is sent before you turn them on. See [Privacy](privacy.md#lyrics).

- With a time for each word, the sung word grows and glows.
- With a time for each line only, the lines follow the music and the time of each word is
  estimated from its length, so the highlight is close to the voice but not exact.
- Without times, the text is shown with "Not synced. Scroll to read."
- Scroll to read ahead. After 4 seconds, or with **Follow lyrics**, the view follows the
  music again.
- The sidebar also says when a song is instrumental, when nothing was found, and when
  LRCLIB could not be reached, with Retry.

Lyrics come from [LRCLIB](https://lrclib.net). Which songs it has, and how well they are
timed, is not up to the sidebar.

## Calendar, tasks and timer

<img src="../test/goldens/page-footer-calendar.png" width="360" alt="The bottom card open at the calendar">

The last card shows the date and how many tasks are open. Its arrow opens three tabs:

- **Calendar.** Any month, with a way back to today. The first day of the week follows
  the country of your system language.
- **Tasks.** To do and Done. Add, tick and delete, with Undo after a delete. Tasks stay
  after a restart. They have no dates or reminders.
- **Timer.** Focus (25 minutes), Break (5 minutes) and a Stopwatch. A timer goes on while
  the sidebar is closed. It is lost when Denial restarts, and it makes no sound when it
  ends.

## Screenshots

Needs `grim`, and `slurp` for a region.

1. Press the arrow beside the camera and choose **Screenshot**, then **Full screen** or
   **Region**. This captures nothing yet.
2. Press the camera. The sidebar leaves the screen first.
3. For a region, drag over what you want.

- **Full screen** is the monitor that the sidebar is on.
- A region may cross monitors.
- Files are PNG, named `Screenshot_YYYY-MM-DD_HH-MM-SS.png`, in `Screenshots` inside your
  Pictures folder.
- If the name is taken, `-2`, `-3` and so on are added. An existing file is never
  replaced.
- A file gets its name only once it is complete.
- A notification with **Open folder** tells you that it was saved. You can turn it off.

## Screen recording

<img src="../test/goldens/recording/tab-dark.png" width="360" alt="The Recording tab of the Capture page">

Needs `gpu-screen-recorder`, and `slurp` for a region.

Choose **Record** in the capture options and press the camera. Capture settings,
**Recording**, has:

| Setting | At first |
| --- | --- |
| Save recordings to | `Recordings` in your Videos folder |
| Display | The one the sidebar is on |
| System audio | Off. When on: the default output, or one you choose |
| Microphone / headset | Off. When on: the default input, or one you choose |
| Capture area | Full screen |
| Show pointer | On |

- Videos are MP4 at 60 fps, named `Recording_YYYY-MM-DD_HH-MM-SS.mp4`.
- If a source you turned on is missing, nothing is recorded. If it goes away while you
  record, the recording stops.
- A region has to be on one monitor.
- While it records, only the folder can be changed, for the next recording.

### The control

<img src="../test/goldens/recording/chip-dark-1280.png" width="720" alt="The recording control with the time and Stop, beside the open sidebar">

A small control with the time and **Stop** stays on the monitor. Drag it to move it and
drag an edge to resize it; its place is kept for each monitor. Recording does not start
if the control cannot be shown.

**The control is in the video** when you record the whole monitor, and so is the sidebar
if you open it.

After Stop, the recorder finishes the file. If that takes more than ten seconds, you can
keep waiting or press **Force stop**. A file that was forced to end may not open.

## Power

Lock, Sleep, Hibernate, Log out, Restart, Shut down and Restart Denial. When Denial asks
for a confirmation, it is shown here: open apps will close and unsaved work may be lost.
An action that the system does not offer is disabled, with the reason below.

## Sidebar preferences

<img src="../test/goldens/first-page-dark-preferences.png" width="360" alt="Sidebar preferences">

Every change applies and is saved at once.

- **Look.** Transparency, Blur, Banner.
- **Behavior.** Open from the left edge, Hide in fullscreen, the dashboard edge and a
  shortcut.
- **Capture.** Opens the Capture page.
- **Lyrics.** Online lyrics.

**Suggest a free shortcut** looks at Super+S, Super+D, Super+B and Super+Shift+B, in this
order. It saves one only when you press Add, and never replaces a shortcut in use.

**Reset** asks first. [What it resets and what it keeps](configuration.md#reset).

## Theme and look

- Colors, corner sizes, light and dark all come from Denial's theme.
- Until you move the **Transparency** slider, the sidebar is as see-through as Denial's
  own panels. The slider goes from 0 to 60%.
- **Blur** is a share of the blur that Denial uses. When blur is off in Denial, only
  transparency applies.
- Cards get more solid as the panel gets clearer, so that text stays readable.
- With Reduce motion on in Denial, the sidebar shows fewer animations.
- Larger text sizes are respected. The page rearranges itself and scrolls when it has to.
