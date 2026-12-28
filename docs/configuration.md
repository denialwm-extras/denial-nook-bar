# Configuration of Nook Bar for Denial

[Back to the README](../README.md)

Settings are in three places:

- **Sidebar preferences**, the sliders icon beside your name;
- **Capture settings**, the camera with a gear;
- **Settings → Nook Bar for Denial**, in Denial Settings.

## All settings

These are plugin options of Denial. All names start with `licorice_nook_bar.`, the ID of the
plugin.

### Look and profile

| Option | Default | What it is |
| --- | --- | --- |
| `transparency` | Follows Denial | 0 to 60% |
| `blur` | 100 | 0 to 100% of Denial's blur |
| `banner` | Empty: the wallpaper | The banner file |
| `bannerStyle` | Empty | How the banner is placed, and whether it plays |
| `bannerPicturesFolder` | Empty: your Pictures folder | Where the Pictures tab starts |
| `bannerWallpapersFolder` | Empty: Denial's wallpapers | Where the Wallpapers tab starts |
| `bannerVideosFolder` | Empty: your Videos folder | Where the Videos tab starts |
| `name` | Empty: your Denial profile | The name in the header |
| `avatar` | Empty: your Denial profile | The photo file |

### Behavior

| Option | Default | What it is |
| --- | --- | --- |
| `edgeOpens` | On | Open from the left edge |
| `hideFullscreen` | Off | Hide in fullscreen |
| `onlineLyrics` | Off | Online lyrics from LRCLIB |
| `dashboardHoverOriginal` | Empty | What the dashboard's hover edge was before the sidebar changed it |
| `dashboardOfferDismissed` | Off | You dismissed the offer to turn off the dashboard edge |

### Captures

| Option | Default | What it is |
| --- | --- | --- |
| `screenshotFolder` | Empty: `Pictures/Screenshots` | Where screenshots go |
| `screenshotArea` | `full` | Full screen or region |
| `screenshotNotice` | On | The notification after a screenshot |
| `recordingFolder` | Empty: `Videos/Recordings` | Where recordings go |
| `recordingArea` | `full` | Full screen or region |
| `recordingDisplay` | Empty: the sidebar's | Which monitor is recorded |
| `recordSystem` | Off | Record the system audio |
| `recordSystemSource` | Empty: the default output | Which output |
| `recordMicrophone` | Off | Record a microphone |
| `recordMicrophoneSource` | Empty: the default input | Which microphone |
| `recordPointer` | On | Show the pointer in recordings |
| `recordingControlPlace` | Empty: the usual place | Place and size of the recording control, for each monitor |

### Tasks

| Option | Default | What it is |
| --- | --- | --- |
| `tasks` | Empty | Your tasks, as text |

`Pictures` and `Videos` stand for the folders in `~/.config/user-dirs.dirs`. They follow
the language of your system. Without that file, `~/Pictures` and `~/Videos` are used.

## Where things are saved

`~/.config` and `~/.cache` stand for your configuration and cache folders. They are
different if you set `XDG_CONFIG_HOME` or `XDG_CACHE_HOME`.

| What | Where |
| --- | --- |
| All settings above, tasks included | `~/.config/denial/settings.json`, written by Denial |
| The shortcut, if you add one | Denial's shortcuts, like any other |
| A still frame of a video banner | `~/.cache/denial/licorice_nook_bar/banner/` |
| Screenshots and recordings | The folders you chose |

The settings hold the paths of the files and folders you chose, not copies. If you move
a banner file, the sidebar shows "Banner not found" and the wallpaper.

Not saved: lyrics, album art, timers and the player you picked. They are gone when
Denial restarts.

## Reset

**Reset** in Sidebar preferences asks first and then puts these back:

- transparency and blur;
- the banner, how it is placed, and the still frame of a video;
- Open from the left edge and Hide in fullscreen;
- online lyrics, which are off again;
- the place and size of the recording control.

It **keeps**:

- the folders of the banner picker. Press **Use default folder** in each tab to clear
  them;
- your name, photo and tasks;
- the Capture settings;
- the dashboard edge. Use **Restore dashboard edge**;
- your shortcut.

Reset never deletes your pictures, videos, screenshots or recordings.

## What stays after removal

Removing the plugin does not delete:

- the `licorice_nook_bar.` settings, so they are back if you install it again;
- `~/.cache/denial/licorice_nook_bar`, which you can delete;
- the `denial_sidebar.` settings and `~/.cache/denial/denial_sidebar`, if you had it under
  that name. The settings are copied to the new name. A video banner chosen then uses its
  still frame there until you change the banner;
- your captures;
- a shortcut you added. Remove it in Denial Settings;
- the dashboard edge as it is. Restore it first, or turn the hover trigger on in Denial
  Settings;
- `screen-record`, if `tool/install.sh` installed it.
