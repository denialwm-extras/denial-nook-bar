# Troubleshooting Nook Bar for Denial

[Back to the README](../README.md)

## Installing

| Problem | What to do |
| --- | --- |
| The sidebar is not there after `add` | `add` only selects it. Run `denial-plugins apply` |
| `remove licorice_nook_bar` finds nothing | That is the name of the repository. The plugin is `licorice_nook_bar` |
| `apply` stops | Nothing is switched. `denial-plugins status` says why and what to do next |
| Something is wrong after `apply` | `denial-plugins undo` goes back to the plugins that ran before |
| The desktop does not work well | `denial-plugins off` uses the standard desktop and keeps your selection |

The sidebar is made for Denial v0.7.7. Another version may not build it.

## Opening

**The left edge does nothing.** Check that:

- **Open from the left edge** is on, in Settings → Nook Bar for Denial;
- you are in the middle half of the height, and rest there for a moment;
- no window is fullscreen while **Hide in fullscreen** is on;
- a launcher or dashboard is not at the same edge.

**The dashboard opens too.** Press **Turn off dashboard edge** in Sidebar preferences. If
it is a finger that opens it, move the dashboard to another edge in Denial Settings.

**The dashboard no longer opens from its edge.** Press **Restore dashboard edge** in Sidebar
preferences, or turn on its hover trigger in Denial Settings.

**No shortcut was suggested.** All four that the sidebar tries are in use. Choose one for
**Toggle sidebar** in Denial Settings.

## Banner

| Message | What it means |
| --- | --- |
| Banner not found | The file was moved or deleted. Choose it again |
| Can't open banner | The file is damaged, too large or of a kind that is not supported |
| Video unavailable | `ffmpeg` or `ffprobe` is not in `/usr/bin`, or could not run |
| Could not open folder picker. Try again. | No desktop portal answered. Check that `xdg-desktop-portal` runs and has a backend with a file dialog |
| The folder "…" does not exist | Choose another one, or press **Use default folder** |
| Too large to animate. Shows the first frame. | It has more pixels than 1920 x 1080 |

**A file is not in the list.** Check the tab, the ending of its name and that it is not
hidden. The Pictures tab does not list videos. At most 2000 files of a folder are shown.

**The banner does not move.** Check **Play animation** or **Play video** in the second step,
and that Reduce motion is off in Denial.

**A folder I chose came back after Reset.** Reset keeps those folders. Press **Use default
folder**.

## Captures

| Message | What to do |
| --- | --- |
| Screenshots unavailable | Install `grim`, and `slurp` for regions |
| Screen recording unavailable | Install `gpu-screen-recorder`, and `slurp` for regions |
| Folder unavailable | The folder is missing or cannot be written to. Choose another |
| Storage is full | Free some space or choose another folder |
| Could not take screenshot | The sidebar did not leave the screen, or the screen could not be read. Try again |
| Could not start recording | The text below it says why. If it names `env`, GNU coreutils 8.31 or later is needed |
| Screen permission denied | Try again using the permission dialog of the system |
| Display unavailable | The monitor you chose is not there. Choose another |
| Could not record region | The region has to be on a single monitor |
| Audio source unavailable | A source you turned on is missing. Choose one or turn it off |
| Microphone disconnected, System audio source disconnected | The recording stopped there. Choose a source before you start again |
| Recording stopped | The recorder ended by itself, or no monitor was left for the control |
| Could not finish recording | The file may be incomplete and may not open |
| Your screen may still be recording | The recorder has not ended after ten seconds. Wait, or press Force stop |

**The programs are installed but not found.** They have to be in `/usr/bin`.

**A recording has no sound.** Sound is off at first. Turn on **System audio** or
**Microphone / headset** in Capture settings.

**The control is in my video.** It is on the screen, so a recording of the whole monitor
has it. Move it, or record a region without it.

**The recording control is lost or too small.** Press **Reset recording control** in Capture
settings, Recording.

**The folder dialog does not open for captures.** **Enter path** lets you type the folder.

## Music and lyrics

**There is no lyrics button.** Lyrics only work with the Spotify application, not with
Spotify in a browser.

**"No lyrics found for this song."** LRCLIB does not have it under that title and artist.

**"Could not reach LRCLIB".** Check the connection and press Retry. If the service is busy,
wait a little.

**The lyrics are early or late.** They follow the position that the player reports and the
times in LRCLIB. The sidebar has no setting to shift them.

**The wrong player is shown.** Press **Switch player** and pick one.

## Look

**The blur slider does nothing.** Blur is off in Denial Settings.

**Transparency no longer follows Denial.** It has a value of its own once you move the slider.
Reset goes back to following Denial, together with [everything else it
resets](configuration.md#reset).

**Rounded corners are smooth here and jagged elsewhere.** Denial v0.7.7 draws them without
smoothing. The sidebar can only smooth its own.

**An icon instead of my photo.** Set a photo in your Denial profile, or an **Avatar file** in
Settings → Nook Bar for Denial.

## Reporting a problem

Open an issue with your Denial version, what you did, what you saw and what
`denial-plugins status` says. Remove anything private from texts and pictures first:
network names, notifications, names and folders.
