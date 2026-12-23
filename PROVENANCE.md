# Provenance

License: GPL-3.0-only. The full text is in LICENSE. New Dart code was written for
this plugin. Public Denial contracts were checked against tag v0.7.6, commit
15b033b19335647808d19df7a75ace4fd48e8fa0. No private SDK imports.

Visual inspiration: end-4/dots-hyprland, reference commit
cbd6bd02f80547431d0e68b095f1d3ae4aeab201 (GPL-3.0). No QML, wallpapers, avatars,
fonts, artwork or other end-4 files were copied into the package.

The seek gesture follows the behavior of Denial's `mobile_media_card.dart`, and the
profile checks repeat the rules of its `desktop_profile_store.dart` (both v0.7.7,
GPL-3.0). Both were written anew here; no code was copied.

The slide from the edge, the thick panel layers, the folder tabs of the picture
picker and the session buttons follow the behavior of end-4's `SidebarRight.qml`,
`WallpaperSelectorContent.qml` and `SessionActionButton.qml` at the commit above.
The files were read for behavior only; this Dart code is new.

The thick sliders, the grid of quick buttons, the notification groups that are
dragged away, the Sound, Wi-Fi and Bluetooth dialogs, and the bottom card with
calendar, tasks and timers follow the behavior of end-4's `sidebarRight` files and
shared widgets at the same commit, read for behavior only. That a cable takes the
place of Wi-Fi on the network button follows its `services/Network.qml`, read the
same way.

Panel width, margins and corner sizes follow the numbers in `Appearance.qml`,
`SidebarRight.qml` and `SidebarRightContent.qml`; the buttons follow
`AndroidQuickPanel.qml` and `AndroidQuickToggleButton.qml`; the network parts follow
`NetworkToggle.qml`, `WifiDialog.qml` and `Icons.qml`. Also read: `QuickSliders.qml`
and `NotificationGroup.qml`. All at the same commit, for sizes and behavior only.
The glass is Denial's own `ShellBackdropBlur`, used through the public SDK.

The plugin uses the public Denial application theme and Material UI components.
Material Icons (Apache-2.0) are supplied by Flutter's standard material font
mechanism; its upstream font notices remain with the Flutter distribution. No
external font file is committed to this plugin. Test captures load local kit fonts
only.

Many pictures in `test/goldens/banner`, and those named `lyrics-` and `page-`
directly in `test/goldens`, show part of Denial's default wallpaper behind the
profile photo. It is "Trails — Accent 9 Dark" by Gixo (GixoXYZ),
https://github.com/GixoXYZ/Plasma6Wallpapers , licensed under CC BY-SA 4.0,
https://creativecommons.org/licenses/by-sa/4.0/ . The Denial project resized and
cropped it; the tests scale and crop it again, and some dim it. That part of those
pictures stays under CC BY-SA 4.0. The wallpaper file itself is not in this package.

LRCLIB API: https://lrclib.net/docs . Runtime lyrics and player artwork are
third-party content, not relicensed as plugin source. No real lyrics are included in
fixtures. Synthetic lyric strings exist solely to test timestamp parsing.
User-selected profile images remain the user's files, not distributed assets.

lyrics.dart, lyrics_scene.dart, lyrics_view.dart and media_section.dart are new Dart
implementations. No code copied or translated from Spicy Lyrics, AMLL or end-4. Read
again at cbd6bd02f80547431d0e68b095f1d3ae4aeab201:
modules/ii/mediaControls/PlayerControl.qml (player controls and seek),
modules/ii/mediaControls/MediaControls.qml (player list),
services/MprisController.qml (player tracking),
modules/common/widgets/StyledSlider.qml (gesture appearance), NotificationGroup.qml
(dismissal animation) and NotificationListView.qml (groups).

banner_media.dart, banner_video.dart, banner_fit.dart, banner.dart and
banner_picker.dart are new Dart implementations; no end-4 code was copied. Read for
behavior at the same commit: modules/ii/overlay/floatingImage/FloatingImage.qml (an
animated image plays only while visible) and modules/ii/background/Background.qml (a
still thumbnail stands for a video), and for the folders in the picker
modules/ii/wallpaperSelector/WallpaperSelectorContent.qml,
WallpaperDirectoryItem.qml, services/Wallpapers.qml and modules/common:
widgets/AddressBar.qml, widgets/AddressBreadcrumb.qml,
models/FolderListModelWithHistory.qml (a folder opens in place, and the way back is
kept; the selector closes for the system's own dialog). ffmpeg and ffprobe are programs of the system, started as separate processes.
They are not linked, bundled or downloaded. Test videos and pictures are made by
ffmpeg or drawn by the tests, with no third-party content.

The capture and recording files, folder_portal.dart, wayland_socket.dart and
tool/install.sh are new; no code was copied. grim, slurp, gpu-screen-recorder and
xdg-open are programs of the system, started as separate processes. They are not
linked, bundled or downloaded. tool/install.sh can download and build Phonewave's
screen-record on the user's machine; no part of it is in this package. The dbus
package is a normal dependency. Test captures and recordings are made by the tests,
with no third-party content.
