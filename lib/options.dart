// SPDX-License-Identifier: GPL-3.0-only
/// Everything this plugin saves, except the original dashboard hover.
library;

import 'dart:async';

import 'package:denial_flutter_sdk/applications.dart';
import 'package:denial_flutter_sdk/plugin_settings.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'banner_media.dart';

const hideFullscreen = SwitchOption('licorice_nook_bar.hideFullscreen');
const edgeOpens = SwitchOption('licorice_nook_bar.edgeOpens', initial: true);
const onlineLyrics = SwitchOption('licorice_nook_bar.onlineLyrics');
const avatar = TextOption('licorice_nook_bar.avatar');
const banner = TextOption('licorice_nook_bar.banner');
const bannerStyle = TextOption('licorice_nook_bar.bannerStyle');

/// Where the tabs of the banner picker start: pictures, wallpapers, videos.
/// Empty for the usual folder.
const bannerFolders = [
  TextOption('licorice_nook_bar.bannerPicturesFolder'),
  TextOption('licorice_nook_bar.bannerWallpapersFolder'),
  TextOption('licorice_nook_bar.bannerVideosFolder'),
];
const profileName = TextOption('licorice_nook_bar.name');

/// Empty for the system's own folder.
const screenshotFolder = TextOption('licorice_nook_bar.screenshotFolder');
const screenshotArea = ChoiceOption(
  'licorice_nook_bar.screenshotArea',
  initial: 'full',
);
const screenshotNotice = SwitchOption(
  'licorice_nook_bar.screenshotNotice',
  initial: true,
);

/// Empty for the system's own folder.
const recordingFolder = TextOption('licorice_nook_bar.recordingFolder');
const recordingArea = ChoiceOption(
  'licorice_nook_bar.recordingArea',
  initial: 'full',
);

/// Where the recording control was dragged to and how large it is, for each
/// monitor. Empty for its usual place and size.
const recordingControlPlace = TextOption(
  'licorice_nook_bar.recordingControlPlace',
);

/// The name of a monitor, or empty for the one the sidebar is on.
const recordingDisplay = TextOption('licorice_nook_bar.recordingDisplay');

/// The sources are the recorder's own ids, or empty for the system's default.
const recordSystem = SwitchOption('licorice_nook_bar.recordSystem');
const recordSystemSource = TextOption('licorice_nook_bar.recordSystemSource');
const recordMicrophone = SwitchOption('licorice_nook_bar.recordMicrophone');
const recordMicrophoneSource = TextOption(
  'licorice_nook_bar.recordMicrophoneSource',
);
const recordPointer = SwitchOption(
  'licorice_nook_bar.recordPointer',
  initial: true,
);

/// How much of the panel is see-through. Read it with [ownTransparency]: until
/// the user picks a value, the panel follows the system. `initial` is only what
/// Denial Settings shows until then, the default of the system's glass.
const transparency = SliderOption(
  'licorice_nook_bar.transparency',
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
  'licorice_nook_bar.blur',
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
