// SPDX-License-Identifier: GPL-3.0-only
/// Tells when the panel has really left the screen, so that it is not in a
/// capture.
library;

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'state.dart';

/// The slides that still draw a panel, on any monitor.
class PanelPresence extends ChangeNotifier {
  final _shown = <Object>{};
  bool get isEmpty => _shown.isEmpty;

  void set(Object slide, {required bool shown}) {
    if (shown ? _shown.add(slide) : _shown.remove(slide)) notifyListeners();
  }

  Future<void> get empty {
    if (isEmpty) return Future.value();
    final done = Completer<void>();
    void check() {
      if (!isEmpty) return;
      removeListener(check);
      done.complete();
    }

    addListener(check);
    return done.future;
  }
}

final panelPresence = PanelPresence();

/// Comes back after the raster thread is done with every frame before it.
///
/// In a release build the engine reports frame timings about once a second,
/// which is too slow to wait for. This goes through the same queue as they do.
Future<void> rasterBarrier() async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 1, 1), Paint());
  final picture = recorder.endRecording();
  try {
    (await picture.toImage(1, 1)).dispose();
  } finally {
    picture.dispose();
  }
}

/// Closes the panel. True once its way out is over and two frames without it
/// were drawn; false when that did not happen within [limit].
Future<bool> hidePanel({
  Future<void> Function() barrier = rasterBarrier,
  Duration limit = const Duration(seconds: 2),
}) async {
  var late = false;
  Future<void> gone() async {
    do {
      await panelPresence.empty;
      for (var i = 0; i < 2 && !late; i++) {
        await WidgetsBinding.instance.endOfFrame;
      }
    } while (!panelPresence.isEmpty && !late);
    if (!late) await barrier();
  }

  sidebar.close(forCapture: true);
  try {
    await gone().timeout(limit);
    return panelPresence.isEmpty;
  } on Object {
    late = true;
    return false;
  }
}
