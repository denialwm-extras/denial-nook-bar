# Architecture and tests of Nook Bar for Denial

[Back to the README](../README.md)

The sidebar is one Dart package, `licorice_nook_bar`, with a Denial plugin entry point. Denial compiles it into
its shell together with the other plugins you selected.

## What it provides

`lib/licorice_nook_bar.dart` declares everything that Denial sees:

| Contract | Provided |
| --- | --- |
| `ShellSurface` | `licorice_nook_bar.surface`, the panel; `licorice_nook_bar.edge`, the strip; `licorice_nook_bar.recording`, the recording control |
| `ShellAction` | `licorice_nook_bar.toggle`, `licorice_nook_bar.open`, `licorice_nook_bar.close` |
| `ShellSettingsPage` | Settings → Nook Bar for Denial |

The surfaces are above windows and are hidden while the session is locked. Only the
public `denial_sdk` and `denial_flutter_sdk` are used, without private imports.

```mermaid
flowchart LR
    edge["Edge strip"] --> state["SidebarState<br/>open, and where"]
    action["Shortcut actions"] --> state
    state --> panel["Panel<br/>page and screens"]
    panel --> sdk["Denial SDK<br/>sound, network, media,<br/>notifications, power, settings"]
    panel --> capture["Capture and recording<br/>controllers"]
    capture --> tools["grim, slurp,<br/>gpu-screen-recorder"]
    capture --> chip["Recording control"]
    panel --> banner["Banner"]
    banner --> ffmpeg["ffmpeg"]
    panel --> lyrics["Lyrics, opt-in"]
    lyrics --> lrclib["lrclib.net"]
```

## Map of the code

**Panel and page**

| File | What it does |
| --- | --- |
| `state.dart` | Whether the sidebar is open, and on which monitor |
| `panel.dart` | Theme, page and the screens over it |
| `page_layout.dart` | How the cards share the height |
| `panel_area.dart` | Where the panel and the strip go, beside bars and reservations |
| `slide.dart`, `panel_presence.dart` | The slide in and out, and when the panel has really left |
| `edge_strip.dart` | The strip at the edge |
| `header.dart`, `levels.dart`, `quick_buttons.dart`, `notifications.dart`, `media_section.dart`, `footer.dart` | The cards, from top to bottom |

**Screens**

| File | What it does |
| --- | --- |
| `connections_screen.dart`, `cable.dart` | Network and Bluetooth; the cable from NetworkManager |
| `sound_screen.dart` | Devices and the volume of each app |
| `power.dart` | Power actions and their confirmation |
| `preferences.dart`, `options.dart` | Sidebar preferences, and every saved option |
| `dashboard_hover.dart`, `dashboard_offer.dart`, `shortcut_offer.dart` | The dashboard edge and the shortcut |
| `tasks.dart` | Tasks and the timer |
| `denial_profile.dart` | Name and photo of the Denial profile, read only |

**Banner**

| File | What it does |
| --- | --- |
| `banner.dart` | What the header shows |
| `banner_picker.dart`, `banner_folder.dart`, `banner_fit.dart` | Choosing a file, its folders, and how it fits |
| `banner_media.dart`, `banner_video.dart` | What a file is, its frames, and `ffmpeg` |
| `folder_portal.dart` | The folder dialog of the system |

**Captures**

| File | What it does |
| --- | --- |
| `capture_control.dart`, `capture_screen.dart`, `capture_parts.dart`, `recording_tab.dart` | Buttons, menu and settings |
| `capture_controller.dart`, `capture_tools.dart` | A screenshot from start to end; `grim` and `slurp` |
| `capture_files.dart`, `capture_notice.dart` | Folders, names, problems and notifications |
| `recording_controller.dart`, `recorder.dart` | A recording from start to end; `gpu-screen-recorder` |
| `recording_chip.dart`, `recording_frame.dart`, `recording_geometry.dart` | The control on the screen |
| `wayland_socket.dart` | The Wayland display that the shell runs |

**Music**

| File | What it does |
| --- | --- |
| `player_choice.dart`, `media_position.dart` | Which player is followed, and seeking |
| `lyrics.dart` | Asking LRCLIB and reading its answers |
| `lyrics_scene.dart`, `lyrics_view.dart` | Where each word is at an instant, and drawing it |

**Shared parts**

| File | What it does |
| --- | --- |
| `look.dart` | Colors, opacities and corners from Denial's theme |
| `controls.dart`, `level_slider.dart` | Buttons, switches, tabs and sliders |
| `smooth.dart` | Rounded shapes with a soft edge |

## Choices worth knowing

- **Captures live outside of the panel.** The panel has to be gone before the screen is
  read, and closing it must not end a recording.
- **Programs run as separate processes**, with their arguments passed as a list. A broken
  video cannot take the shell down. Where `sh` is used, to
  start the recorder and the file manager, it gets these as arguments too, never as part of
  a command.
- **Files are never replaced.** Names are reserved before use, and a screenshot gets its
  name in one step when it is complete.
- **Work follows what is seen.** Lyrics and animated banners stop when the sidebar closes,
  and each slider rebuilds only itself.
- **Soft edges.** Denial v0.7.7 draws panels without multisampling. `smooth.dart` draws
  shapes as a mesh whose edge fades over one device pixel. Use `SmoothBox` in place of
  `BoxDecoration`, and `SmoothClip` to cut pictures. It changes only this plugin.
- **The dashboard's hover** is changed once. The original is saved in the same settings
  write.

## Working on it

You need the plugin build kit of the installed Denial v0.7.7, with its Flutter, Dart and
engine.

1. Clone this repository.
2. Create `pubspec_overrides.yaml`, which Git ignores, with the packages of your kit:

   ```yaml
   dependency_overrides:
     denial_sdk:
       path: <kit>/runtime/packages/denial_sdk
     denial_flutter_sdk:
       path: <kit>/runtime/packages/denial_flutter_sdk
   ```

3. Run `flutter pub get`.
4. Run the checks:

   ```sh
   dart analyze --fatal-infos
   dart format --output=none --set-exit-if-changed lib test tool
   flutter test --enable-impeller
   ```

5. To try it in your own session, add the folder and apply:

   ```sh
   denial-plugins add /path/to/licorice_nook_bar && denial-plugins apply
   ```

`tool/compile_check.dart` is an entry point to compile the plugin without a shell.

## Tests

The tests use no real hardware, network, screen or sound. Denial's services, the desktop
portal and LRCLIB are replaced by stand-ins. Some banner tests run `ffmpeg` on videos that
they make themselves.

| Files in `test` | What they cover |
| --- | --- |
| `sidebar_test`, `panel_test`, `page_test`, `first_page_test` | The panel, its page and its screens |
| `edge_test`, `edge_padding_test`, `gesture_end_test` | The edge, bars and gestures |
| `banner_test`, `banner_folders_test`, `banner_video_test` | The banner, its folders and videos |
| `capture_test`, `capture_page_test`, `capture_race_test` | Screenshots |
| `recording_test`, `recording_page_test`, `recording_frame_test`, `recording_geometry_test`, `recording_notice_race_test`, `recorder_test` | Recording and its control |
| `media_test`, `lyrics_page_test`, `lyrics_file_test`, `lyrics_transport_test` | Player and lyrics |
| `sound_identity_test`, `cable_test`, `profile_test`, `dark_mode_test`, `dashboard_offer_test` | Sound, network cable, profile, dark mode and the dashboard edge |
| `smooth_test`, `polish_test`, `performance_test` | Drawing, details and how little is rebuilt |
| `install_test` | `tool/install.sh`, with stand-ins for every command |

The pictures in `test/goldens` are compared pixel by pixel and match the engine of the
v0.7.7 kit only. With another engine, differences are expected. `SIDEBAR_FONT_ROOT` can name
the folder with the `material_fonts` of the kit, if they are not found.

After a change that should look different, check the new pictures before you keep them:

```sh
flutter test --enable-impeller --update-goldens
```

## Rules for changes

- Keep the SPDX line at the top of every Dart file.
- Say in [PROVENANCE.md](../PROVENANCE.md) where an idea or a picture came from.
- Use invented names and content in tests and pictures.
- A new request to the internet has to be off at first, and described in
  [Privacy and network](privacy.md).
