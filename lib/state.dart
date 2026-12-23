// SPDX-License-Identifier: GPL-3.0-only
/// Whether the sidebar is open, and where.
library;

import 'package:flutter/foundation.dart';

class SidebarState extends ChangeNotifier {
  bool opened = false;
  int? monitor;

  /// Whether the panel holds the keyboard. Touching the edge does not take it
  /// from the window in use; a shortcut or a press inside the panel does.
  bool typing = false;

  /// Whether a shortcut opened the panel, so the focus should show.
  bool byShortcut = false;

  /// Whether the panel is leaving to be out of a capture, which is faster.
  bool forCapture = false;

  /// Whether the panel must stay closed, because the screen is being read.
  bool held = false;

  /// Whether the panel should show its Capture page when it next can.
  bool atCapture = false;

  /// The same for the banner picker.
  bool atBanner = false;

  /// Opens the panel at its Capture page.
  void openCapture(int? id) {
    if (held) return;
    atCapture = true;
    atBanner = false;
    open(id);
  }

  /// Opens the panel at the banner picker.
  void openBanner(int? id) {
    if (held) return;
    atBanner = true;
    atCapture = false;
    open(id);
  }

  void open(int? id, {bool byEdge = false}) {
    if (held) return;
    forCapture = false;
    // A second request must not take back what the panel already has.
    typing = (opened && typing) || !byEdge;
    byShortcut = !byEdge;
    opened = true;
    monitor = id;
    notifyListeners();
  }

  void takeKeyboard() {
    if (!opened || typing) return;
    typing = true;
    notifyListeners();
  }

  void close({bool forCapture = false}) {
    this.forCapture = forCapture;
    atCapture = atBanner = false;
    opened = false;
    notifyListeners();
  }

  void toggle(int? id) {
    if (opened) {
      close();
    } else {
      open(id);
    }
  }
}

final sidebar = SidebarState();

/// [fullscreen] is whether any app is, on any monitor.
bool sidebarVisible({
  required bool opened,
  required bool locked,
  required bool hide,
  required bool fullscreen,
}) => opened && !locked && !(hide && fullscreen);
