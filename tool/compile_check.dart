// SPDX-License-Identifier: GPL-3.0-only
// Headless compiler entry point. Does not mount a shell or perform any action.
import 'package:licorice_nook_bar/licorice_nook_bar.dart';

void main() {
  const surface = SidebarSurface();
  assert(surface.id == 'licorice_nook_bar.surface');
}
