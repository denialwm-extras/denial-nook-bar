// SPDX-License-Identifier: GPL-3.0-only
/// What to capture and where to, and a screenshot from start to end. It lives
/// outside of the panel, which has to be gone before anything is captured.
library;

import 'dart:async';
import 'dart:io';

import 'package:denial_flutter_sdk/applications.dart'
    show RuntimePaths, runtimePathsProvider;
import 'package:denial_flutter_sdk/plugin_settings.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'capture_files.dart';
import 'capture_notice.dart';
import 'capture_tools.dart';
import 'folder_portal.dart';
import 'options.dart';
import 'panel_presence.dart';
import 'recorder.dart' show recorderProgram;
import 'state.dart';
import 'wayland_socket.dart';

enum CaptureMode {
  screenshot,
  record;

  TextOption get folder => this == record ? recordingFolder : screenshotFolder;
  ChoiceOption get area => this == record ? recordingArea : screenshotArea;
}

enum CaptureArea {
  full('Full screen'),
  region('Region');

  const CaptureArea(this.label);
  final String label;
}

/// What a capture is doing.
enum CaptureStep {
  idle,

  /// The panel leaves.
  preparing,

  /// The user drags an area.
  selecting,

  /// The picture is read and saved.
  saving,
}

class CaptureState {
  const CaptureState({
    this.mode = CaptureMode.screenshot,
    this.area,
    this.step = CaptureStep.idle,
    this.picking = false,
    this.portalFailed = false,
    this.problem,
    this.detail,
    this.about = CaptureMode.screenshot,
  });

  /// Chosen since the shell started.
  final CaptureMode mode;

  /// Chosen since the shell started, or null for the default.
  final CaptureArea? area;
  final CaptureStep step;

  /// The folder dialog is open.
  final bool picking;

  /// The folder dialog did not work, so a path may be typed.
  final bool portalFailed;
  final CaptureProblem? problem;

  /// More than [problem] says by itself.
  final String? detail;

  /// What the folder dialog and the problem belong to.
  final CaptureMode about;

  bool get busy => step != CaptureStep.idle;

  CaptureState copy({
    CaptureMode? mode,
    CaptureArea? Function()? area,
    CaptureStep? step,
    bool? picking,
    bool? portalFailed,
    CaptureProblem? Function()? problem,
    String? detail,
    CaptureMode? about,
  }) => CaptureState(
    mode: mode ?? this.mode,
    area: area == null ? this.area : area(),
    step: step ?? this.step,
    picking: picking ?? this.picking,
    portalFailed: portalFailed ?? this.portalFailed,
    problem: problem == null ? this.problem : problem(),
    detail: problem == null ? this.detail : detail,
    about: about ?? this.about,
  );
}

typedef CapturePrograms = ({bool grim, bool slurp, bool recorder});

final captureProgramsProvider = FutureProvider.autoDispose<CapturePrograms>(
  (_) async => (
    grim: await File('/usr/bin/grim').exists(),
    slurp: await File('/usr/bin/slurp').exists(),
    recorder: await File(recorderProgram).exists(),
  ),
);

/// Why a screenshot of [area] cannot be taken here, or null.
String? screenshotUnavailable(CapturePrograms? programs, CaptureArea area) {
  if (programs == null) return null;
  if (!programs.grim) return 'Install grim to take screenshots';
  if (area == CaptureArea.region && !programs.slurp) {
    return 'Install slurp to capture a region';
  }
  return null;
}

/// Why [area] cannot be recorded here, or null.
String? recordingUnavailable(CapturePrograms? programs, CaptureArea area) {
  if (programs == null) return null;
  if (!programs.recorder) return 'Install gpu-screen-recorder to record';
  if (area == CaptureArea.region && !programs.slurp) {
    return 'Install slurp to record a region';
  }
  return null;
}

final captureToolsProvider = Provider<CaptureTools>((ref) {
  final tools = ScreenshotTools(ref.watch(runtimePathsProvider).environment);
  ref.onDispose(tools.dispose);
  return tools;
});
final folderPickerProvider = Provider<FolderPicker>((ref) {
  final picker = PortalFolderPicker();
  ref.onDispose(picker.cancel);
  return picker;
});
final captureNoticesProvider = Provider<CaptureNotices>(
  (_) => DesktopCaptureNotices(),
);
final folderOpenerProvider = Provider<Future<bool> Function(String)>((ref) {
  final environment = ref.watch(runtimePathsProvider).environment;
  return (folder) async =>
      openFolder(folder, display: await waylandDisplay(environment));
});

/// Closes the panel, and says whether it has really left.
final panelHiderProvider = Provider<Future<bool> Function()>((_) => hidePanel);
final captureClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

Future<String> _folderOf(CaptureMode mode, String chosen, RuntimePaths paths) {
  if (chosen.isNotEmpty) return Future.value(chosen);
  return mode == CaptureMode.record
      ? defaultRecordingFolder(paths)
      : defaultScreenshotFolder(paths);
}

/// The folder in use: the one that was chosen, or the system's own.
final captureFolderProvider = FutureProvider.autoDispose
    .family<String, CaptureMode>(
      (ref, mode) => _folderOf(
        mode,
        ref.watch(shellSettingsProvider.select(mode.folder.read)),
        ref.watch(runtimePathsProvider),
      ),
    );

final captureProvider = NotifierProvider<CaptureController, CaptureState>(
  CaptureController.new,
);

class CaptureController extends Notifier<CaptureState> {
  /// Of the capture that is not saved yet. Each one removes only its own.
  final _unsaved = <File>{};

  @override
  CaptureState build() {
    ref.onDispose(() {
      sidebar.held = false;
      for (final file in _unsaved) {
        unawaited(discard(file));
      }
    });
    return const CaptureState();
  }

  Future<CapturePrograms> programs() async {
    // Without a listener it could go away before it answers.
    final kept = ref.listen(captureProgramsProvider, (_, _) {});
    try {
      return await ref.read(captureProgramsProvider.future);
    } finally {
      kept.close();
    }
  }

  Future<String> folder(CaptureMode mode) => _folderOf(
    mode,
    mode.folder.read(_settings),
    ref.read(runtimePathsProvider),
  );

  ShellSettings get _settings => ref.read(shellSettingsProvider);

  CaptureArea areaOf(CaptureMode mode) =>
      state.area ?? defaultCaptureArea(_settings, mode);

  /// Only remembers it. Nothing is captured by choosing.
  void choose(CaptureArea area) => state = state.copy(area: () => area);

  void chooseMode(CaptureMode mode) => state = state.copy(mode: mode);

  void chooseDefault(CaptureMode mode, CaptureArea area) {
    ref
        .read(shellSettingsProvider.notifier)
        .setPluginOption(mode.area.id, area.name);
    state = state.copy(area: () => null);
  }

  void forgetProblem() => state = state.copy(problem: () => null);

  /// The panel says it itself, and a notification too once it is [hidden].
  Future<void> report(
    CaptureMode about,
    CaptureProblem problem, {
    required bool hidden,
    String? detail,
    void Function()? again,
  }) async {
    state = state.copy(problem: () => problem, detail: detail, about: about);
    if (!hidden) return;
    final monitor = sidebar.monitor;
    final retry = problem.retry && again != null;
    await ref
        .read(captureNoticesProvider)
        .show(
          title: problem.title,
          detail: detail ?? problem.detail,
          length: const Duration(seconds: 8),
          failed: true,
          action: problem.retry && !retry ? null : problem.action,
          onAction: retry ? again : () => sidebar.openCapture(monitor),
        );
  }

  /// Takes a screenshot of [monitor], or of an area on any of them.
  Future<void> screenshot({
    required String? monitor,
    required RegionColors colors,
  }) async {
    if (state.busy || state.picking) return;
    final area = areaOf(CaptureMode.screenshot);
    // Read now: a provider may not be asked after this one is gone.
    final tools = ref.read(captureToolsProvider);
    final notices = ref.read(captureNoticesProvider);
    final hide = ref.read(panelHiderProvider);
    final clock = ref.read(captureClockProvider);
    void step(CaptureStep step) {
      if (!ref.mounted) return;
      // The panel must not come back into the picture.
      sidebar.held =
          step == CaptureStep.preparing || step == CaptureStep.saving;
      state = state.copy(step: step);
    }

    state = state.copy(problem: () => null);
    step(CaptureStep.preparing);
    var hidden = false;
    File? temporary;
    CaptureProblem? problem;
    String? saved;
    try {
      final programs = await this.programs();
      if (screenshotUnavailable(programs, area) != null) {
        throw const CaptureException(CaptureProblem.missing);
      }
      final file = await reserveTemporary(
        await folder(CaptureMode.screenshot),
        create: screenshotFolder.read(_settings).isEmpty,
      );
      temporary = file;
      _unsaved.add(file);
      if (!ref.mounted) return;
      // The notice of the last one must not be in this one.
      await notices.clear();
      hidden = true;
      if (!await hide()) throw const CaptureException(CaptureProblem.panel);
      final ScreenPart part;
      if (area == CaptureArea.region) {
        step(CaptureStep.selecting);
        final dragged = await tools.selectRegion(colors);
        if (dragged == null || !ref.mounted) return;
        step(CaptureStep.saving);
        // It could be opened again meanwhile.
        if (!await hide()) throw const CaptureException(CaptureProblem.panel);
        part = ScreenPart.region(dragged);
      } else {
        if (monitor == null) {
          throw const CaptureException(CaptureProblem.screen);
        }
        step(CaptureStep.saving);
        part = ScreenPart.monitor(monitor);
      }
      if (!ref.mounted) return;
      await tools.shoot(part, file);
      if (!ref.mounted) return;
      saved = await publish(
        file,
        stem: 'Screenshot_${captureName(clock())}',
        extension: 'png',
      );
    } on CaptureException catch (e) {
      problem = e.problem;
    } on Object {
      problem = CaptureProblem.screen;
    } finally {
      if (temporary != null) {
        if (saved == null) await discard(temporary);
        _unsaved.remove(temporary);
      }
      step(CaptureStep.idle);
    }
    // From here on another capture may be running. Telling can take a while,
    // so nothing after this touches the step, the files or the panel.
    if (!ref.mounted) return;
    if (problem != null) {
      await report(CaptureMode.screenshot, problem, hidden: hidden);
    } else if (saved != null && screenshotNotice.read(_settings)) {
      await _tell(saved);
    }
  }

  void cancelSelection() => ref.read(captureToolsProvider).cancelSelection();

  Future<void> _tell(String path) =>
      tellSaved('Screenshot saved', path, const Duration(seconds: 3));

  Future<void> tellSaved(String title, String path, Duration length) {
    final slash = path.lastIndexOf('/');
    final open = ref.read(folderOpenerProvider);
    return ref
        .read(captureNoticesProvider)
        .show(
          title: title,
          detail: path.substring(slash + 1),
          length: length,
          action: 'Open folder',
          onAction: () => unawaited(open(path.substring(0, slash))),
        );
  }

  /// Opens the system's folder dialog. The panel makes room for it and comes
  /// back with the answer.
  Future<void> chooseFolder([CaptureMode mode = CaptureMode.screenshot]) async {
    if (state.busy || state.picking) return;
    final picker = ref.read(folderPickerProvider);
    final monitor = sidebar.monitor;
    state = state.copy(picking: true, portalFailed: false, about: mode);
    var closed = false;
    try {
      final chosen = await picker.pick(
        current: await folder(mode),
        onAsked: () {
          closed = true;
          sidebar.close();
        },
      );
      if (!ref.mounted) return;
      if (chosen != null) await saveFolder(chosen, mode);
    } on PortalException {
      if (ref.mounted) state = state.copy(portalFailed: true);
    } finally {
      if (ref.mounted) {
        state = state.copy(picking: false);
        if (closed) sidebar.openCapture(monitor);
      }
    }
  }

  void cancelPicker() => ref.read(folderPickerProvider).cancel();

  /// Saves [path] if it can be used, or keeps the folder there was.
  Future<bool> saveFolder(
    String path, [
    CaptureMode mode = CaptureMode.screenshot,
  ]) async {
    var folder = path.trim();
    if (folder.startsWith('~/')) {
      folder =
          '${ref.read(runtimePathsProvider).homeDir}${folder.substring(1)}';
    }
    while (folder.length > 1 && folder.endsWith('/')) {
      folder = folder.substring(0, folder.length - 1);
    }
    final works = await folderWorks(folder);
    if (!ref.mounted) return false;
    if (!works) {
      state = state.copy(problem: () => CaptureProblem.folder, about: mode);
      return false;
    }
    ref
        .read(shellSettingsProvider.notifier)
        .setPluginOption(mode.folder.id, folder);
    state = state.copy(portalFailed: false, problem: () => null);
    return true;
  }
}

final captureDefaultAreaProvider = Provider.family<CaptureArea, CaptureMode>(
  (ref, mode) => ref.watch(
    shellSettingsProvider.select((s) => defaultCaptureArea(s, mode)),
  ),
);

CaptureArea defaultCaptureArea(ShellSettings settings, CaptureMode mode) =>
    mode.area.read(settings) == CaptureArea.region.name
    ? CaptureArea.region
    : CaptureArea.full;
