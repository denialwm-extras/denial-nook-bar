// SPDX-License-Identifier: GPL-3.0-only
/// Everything this plugin saves, except the original dashboard hover.
library;

import 'dart:async';

import 'package:denial_flutter_sdk/applications.dart';
import 'package:denial_flutter_sdk/plugin_settings.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'banner_media.dart';

const hideFullscreen = SwitchOption('denial_sidebar.hideFullscreen');
const edgeOpens = SwitchOption('denial_sidebar.edgeOpens', initial: true);
const onlineLyrics = SwitchOption('denial_sidebar.onlineLyrics');
const avatar = TextOption('denial_sidebar.avatar');
const banner = TextOption('denial_sidebar.banner');
const bannerStyle = TextOption('denial_sidebar.bannerStyle');

/// Where the tabs of the banner picker start: pictures, wallpapers, videos.
/// Empty for the usual folder.
const bannerFolders = [
  TextOption('denial_sidebar.bannerPicturesFolder'),
  TextOption('denial_sidebar.bannerWallpapersFolder'),
  TextOption('denial_sidebar.bannerVideosFolder'),
];
const profileName = TextOption('denial_sidebar.name');

/// Empty for the system's own folder.
const screenshotFolder = TextOption('denial_sidebar.screenshotFolder');
const screenshotArea = ChoiceOption(
  'denial_sidebar.screenshotArea',
  initial: 'full',
);
const screenshotNotice = SwitchOption(
  'denial_sidebar.screenshotNotice',
  initial: true,
);

/// Empty for the system's own folder.
const recordingFolder = TextOption('denial_sidebar.recordingFolder');
const recordingArea = ChoiceOption(
  'denial_sidebar.recordingArea',
  initial: 'full',
);

/// Where the recording control was dragged to and how large it is, for each
/// monitor. Empty for its usual place and size.
const recordingControlPlace = TextOption(
  'denial_sidebar.recordingControlPlace',
);

/// The name of a monitor, or empty for the one the sidebar is on.
const recordingDisplay = TextOption('denial_sidebar.recordingDisplay');

/// The sources are the recorder's own ids, or empty for the system's default.
const recordSystem = SwitchOption('denial_sidebar.recordSystem');
const recordSystemSource = TextOption('denial_sidebar.recordSystemSource');
const recordMicrophone = SwitchOption('denial_sidebar.recordMicrophone');
const recordMicrophoneSource = TextOption(
  'denial_sidebar.recordMicrophoneSource',
);
const recordPointer = SwitchOption(
  'denial_sidebar.recordPointer',
  initial: true,
);

/// How much of the panel is see-through. Read it with [ownTransparency]: until
/// the user picks a value, the panel follows the system. `initial` is only what
/// Denial Settings shows until then, the default of the system's glass.
const transparency = SliderOption(
  'denial_sidebar.transparency',
  initial: 60,
  min: 0,
  max: 60,
  step: 1,
  unit: '%',
);

/// What the user picked, or null to follow the system.
double? ownTransparency(ShellSettings settings) =>
    transparency.accept(settings.plugins.values[transparency.id]);

/// A share of the blur that the system allows.
const blur = SliderOption(
  'denial_sidebar.blur',
  initial: 100,
  min: 0,
  max: 100,
  step: 1,
  unit: '%',
);

/// The defaults of what Sidebar preferences shows. The name and the avatar
/// are set in Denial Settings and stay, like tasks, the Capture page and the
/// folders of the banner picker.
void resetPreferences(WidgetRef ref) {
  recordingControlPlace.save(ref, recordingControlPlace.initial);
  // Denial has no call that removes a value. A text is none to a slider, so
  // this reads the same as nothing saved, here and in Denial Settings.
  ref.read(shellSettingsProvider.notifier).setPluginOption(transparency.id, '');
  blur.save(ref, blur.initial);
  banner.save(ref, banner.initial);
  bannerStyle.save(ref, bannerStyle.initial);
  unawaited(removeBannerFrames(ref.read(runtimePathsProvider).cacheHome));
  edgeOpens.save(ref, edgeOpens.initial);
  hideFullscreen.save(ref, hideFullscreen.initial);
  onlineLyrics.save(ref, onlineLyrics.initial);
}
