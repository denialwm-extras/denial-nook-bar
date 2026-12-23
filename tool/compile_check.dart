// SPDX-License-Identifier: GPL-3.0-only
// Headless compiler entry point. Does not mount a shell or perform any action.
import 'package:denial_sidebar/denial_sidebar.dart';

void main() {
  const surface = SidebarSurface();
  assert(surface.id == 'denial_sidebar.surface');
}
