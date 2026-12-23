// SPDX-License-Identifier: GPL-3.0-only
/// Chooses the banner from the user's own files, inside the panel. Nothing is
/// saved before the last button.
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:denial_flutter_sdk/applications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'banner_fit.dart';
import 'banner_folder.dart';
import 'banner_media.dart';
import 'banner_video.dart';
import 'controls.dart';
import 'look.dart';
import 'options.dart';
import 'smooth.dart';

/// The folder named by `XDG_[name]_DIR`, else [usual] in the home folder.
String userDirectory(
  RuntimePaths paths,
  String userDirs,
  String name,
  String usual,
) {
  final home = paths.homeDir;
  for (final line in userDirs.split('\n')) {
    final match = RegExp('^\\s*XDG_${name}_DIR\\s*=\\s*"([^"]*)"')
        .firstMatch(line);
    if (match == null) continue;
    var path = match[1]!;
    if (path == r'$HOME' || path.startsWith(r'$HOME/')) {
      path = home + path.substring(5);
    }
    // The home folder itself means that the user has no such folder.
    if (path.startsWith('/') && path != home && path != '$home/') return path;
  }
  return '$home/$usual';
}

String picturesDirectory(RuntimePaths paths, String userDirs) =>
    userDirectory(paths, userDirs, 'PICTURES', 'Pictures');

/// The usual folders of the picker: pictures, wallpapers, videos.
final bannerFoldersProvider = FutureProvider.autoDispose<List<String>>((
  ref,
) async {
  final paths = ref.watch(runtimePathsProvider);
  var userDirs = '';
  try {
    userDirs = await File('${paths.configHome}/user-dirs.dirs').readAsString();
  } on Object {
    // The usual folders are used instead.
  }
  return [
    picturesDirectory(paths, userDirs),
    paths.wallpaperDirectory,
    userDirectory(paths, userDirs, 'VIDEOS', 'Videos'),
  ];
});

const _pictureNames = {'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp'};
const _videoNames = {
  'mp4', 'm4v', 'mkv', 'webm', 'mov', 'avi', 'ogv', 'mpg', 'mpeg', 'ts', //
  'flv', 'wmv',
};

typedef BannerFile = ({String path, String name, bool video});

/// What one folder has: the paths of its folders, and its files that look like
/// a banner by name.
typedef BannerFolder = ({List<String> folders, List<BannerFile> files});

/// Reads the names in one folder only, never in the folders inside it. What a
/// file really is is read for each tile, only when it comes into view. Throws a
/// [FileSystemException] when there is no such folder or it cannot be read.
final bannerFolderProvider = FutureProvider.autoDispose
    .family<BannerFolder, String>((ref, folder) async {
      final folders = <String>[];
      final files = <BannerFile>[];
      await for (final found in Directory(folder).list()) {
        // Another folder was opened.
        if (!ref.mounted) break;
        final name = fileName(found.path);
        if (name.startsWith('.')) continue;
        if (found is Directory) {
          folders.add(found.path);
        } else if (found is File) {
          final type = name.toLowerCase().split('.').last;
          final video = _videoNames.contains(type);
          if (video || _pictureNames.contains(type)) {
            files.add((path: found.path, name: name, video: video));
          }
        }
      }
      folders.sort((a, b) => _byName(fileName(a), fileName(b)));
      files.sort((a, b) => _byName(a.name, b.name));
      return (folders: folders, files: files);
    }, retry: (_, _) => null);

int _byName(String a, String b) {
  final order = a.toLowerCase().compareTo(b.toLowerCase());
  return order == 0 ? a.compareTo(b) : order;
}

/// Files shown of one folder. Its folders are always all there.
const _mostFiles = 2000;

/// The last name in a path, which may end in a slash.
String fileName(String path) =>
    path.split('/').lastWhere((name) => name.isNotEmpty, orElse: () => path);

class BannerPicker extends ConsumerStatefulWidget {
  const BannerPicker({
    super.key,
    required this.current,
    required this.header,
    required this.onChoose,
    required this.onCancel,
  });
  final BannerChoice current;

  /// The page's own header around a banner, for the previews.
  final Widget Function(Widget banner, double height) header;

  /// With an empty path to remove the banner.
  final ValueChanged<BannerChoice> onChoose;
  final VoidCallback onCancel;
  @override
  ConsumerState<BannerPicker> createState() => _BannerPickerState();
}

class _BannerPickerState extends ConsumerState<BannerPicker> {
  int tab = 0;
  late BannerChoice draft = widget.current;
  bool fitting = false, saving = false;

  /// The folders opened one after the other below the folder of the tab, each
  /// with how far the list before it was scrolled. Going back follows this and
  /// not the path, so a link to a folder leads back to where it was opened.
  final way = <({String folder, double before})>[];
  double scrolled = 0;

  /// The folder that was just left. Its tile takes the focus once it is there.
  String? left;
  bool arriving = false;
  final leftFocus = FocusNode(), backFocus = FocusNode();
  final tabsFocus = FocusNode(canRequestFocus: false, skipTraversal: true);

  /// Runs while a second click may still belong to the one that changed the
  /// folder. It would open or choose what came under the pointer.
  Timer? clicked;

  late final dialog = ref.read(bannerDialogProvider.notifier);

  @override
  void initState() {
    super.initState();
    if (dialog.kept case final place?) {
      tab = place.tab;
      way.addAll(place.way);
      scrolled = place.scrolled;
      draft = place.draft;
    }
  }

  @override
  void dispose() {
    dialog.left((tab: tab, way: [...way], scrolled: scrolled, draft: draft));
    clicked?.cancel();
    leftFocus.dispose();
    backFocus.dispose();
    tabsFocus.dispose();
    super.dispose();
  }

  /// The height of the list, kept while the next one is read, so that the
  /// screen does not jump twice.
  final list = GlobalKey();
  double height = 84;
  void measure() {
    // The list may be scrolling, for which a size from the context is not made.
    final box = list.currentContext?.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) height = box.size.height;
  }

  void moved() {
    measure();
    clicked?.cancel();
    clicked = Timer(const Duration(milliseconds: 300), () {});
  }

  void enter(String folder) {
    if (clicked?.isActive ?? false) return;
    moved();
    setState(() {
      way.add((folder: folder, before: scrolled));
      scrolled = 0;
      left = null;
      arriving = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) backFocus.requestFocus();
    });
  }

  void back() {
    moved();
    setState(() {
      final last = way.removeLast();
      scrolled = last.before;
      left = last.folder;
      arriving = true;
    });
  }

  void open(int tab) => setState(() {
    this.tab = tab;
    way.clear();
    scrolled = 0;
    left = null;
    arriving = false;
    measure();
  });

  void useDefault() {
    bannerFolders[tab].save(ref, '');
    open(tab);
  }

  /// After going back. The folder may be gone, and then the nearest button
  /// above the list takes the focus.
  void arrive() {
    if (!mounted || !arriving) return;
    arriving = false;
    if (leftFocus.context?.mounted ?? false) {
      leftFocus.requestFocus();
    } else if (way.isNotEmpty) {
      backFocus.requestFocus();
    } else {
      tabsFocus.traversalDescendants.elementAtOrNull(tab)?.requestFocus();
    }
  }

  void select(String path) {
    if (clicked?.isActive ?? false) return;
    if (path != draft.path) setState(() => draft = BannerChoice(path: path));
  }

  /// Reads the chosen file again. If it is gone, that shows by itself.
  void again() {
    ref.invalidate(bannerAssetProvider(draft.path));
    ref.invalidate(bannerFolderProvider);
    setState(() => fitting = saving = false);
  }

  Future<void> next() async {
    final path = draft.path;
    final there = await File(path).exists();
    if (!mounted || path != draft.path) return;
    there ? setState(() => fitting = true) : again();
  }

  Future<void> use(ui.Image? first) async {
    if (saving) return;
    setState(() => saving = true);
    final cache = ref.read(runtimePathsProvider).cacheHome;
    if (!await File(draft.path).exists()) {
      if (mounted) again();
      return;
    }
    var frame = '';
    if (mounted && first != null) {
      final copy = first.clone();
      try {
        frame = await saveBannerFrame(cache, copy);
      } on Object {
        // Without one, the video is read when a still picture is needed.
      } finally {
        copy.dispose();
      }
    }
    if (mounted) {
      widget.onChoose(draft.copy(frame: frame));
    } else if (frame.isNotEmpty) {
      await removeBannerFrames(cache, keep: widget.current.frame);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(bannerDialogProvider, (before, now) {
      if (now.chosen == before?.chosen) return;
      // Reads it again, also when it is the same.
      ref.invalidate(bannerFolderProvider);
      open(now.tab);
    });
    final look = SidebarLook.of(context);
    final state = draft.path.isEmpty
        ? null
        : ref.watch(bannerAssetProvider(draft.path));
    final asset = readyAsset(state);
    if (fitting && asset != null) {
      return BannerFitScreen(
        key: ValueKey(asset.path),
        asset: asset,
        choice: draft,
        saving: saving,
        header: widget.header,
        onChange: (v) => setState(() => draft = v),
        onBack: () => setState(() => fitting = false),
        onCancel: widget.onCancel,
        onUse: use,
        onMissing: again,
        onAnother: () => setState(() {
          fitting = false;
          draft = const BannerChoice();
        }),
      );
    }
    final gone = switch (state) {
      AsyncValue(
        isLoading: false,
        error: BannerException(problem: BannerProblem.missing),
      ) =>
        true,
      _ => false,
    };
    final portalFailed = ref.watch(
      bannerDialogProvider.select(
        (s) => s.step == DialogStep.failed && s.tab == tab,
      ),
    );
    final own = bannerFolders[tab].watch(ref);
    final usual = ref.watch(bannerFoldersProvider).value?[tab];
    final start = own.isEmpty ? usual : own;
    final folder = way.isNotEmpty ? way.last.folder : start;
    final read = folder == null
        ? null
        : ref.watch(bannerFolderProvider(folder));
    final problem = read?.error;
    final inside = problem == null ? read?.value : null;
    final files = [
      ...?inside?.files.where((f) => f.video || tab != 2).take(_mostFiles),
    ];
    final noVideos =
        ref.watch(videoAvailableProvider).value == false &&
        files.any((f) => f.video);
    if (arriving && (problem != null || inside != null)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => arrive());
    }
    final quiet = look.colors.onSurfaceVariant;
    final advice = way.isEmpty && own.isNotEmpty
        ? ' Choose another folder, or go back to the default.'
        : '';
    final Widget body;
    if (folder != null && problem != null) {
      body = SingleChildScrollView(
        child: BannerNote(
          Icons.folder_off_outlined,
          _isGone(problem)
              ? 'The folder "${fileName(folder)}" does not exist. '
                    'It may have been moved or deleted.'
                    '$advice'
              : 'The folder "${fileName(folder)}" can\'t be opened. '
                    'You may not have permission to see it.',
        ),
      );
    } else if (inside == null) {
      body = SizedBox(
        height: height,
        child: Center(
          child: _Waiting(
            child: Text(
              'Loading…',
              style: TextStyle(fontSize: 13, color: quiet),
            ),
          ),
        ),
      );
    } else if (inside.folders.isEmpty && files.isEmpty) {
      body = SizedBox(
        height: 84,
        child: Center(
          child: Text(
            tab == 2
                ? 'No videos in this folder'
                : 'No pictures in this folder',
            style: TextStyle(fontSize: 13, color: quiet),
          ),
        ),
      );
    } else {
      body = _FolderList(
        key: ValueKey((tab, way.length, folder)),
        folders: inside.folders,
        files: files,
        chosen: draft.path,
        scrolled: scrolled,
        onScrolled: (v) => scrolled = v,
        onOpen: enter,
        onSelect: select,
        focused: left,
        focusNode: leftFocus,
      );
    }
    return ScreenFrame(
      title: 'Choose a banner',
      scrolls: true,
      leading: PillButton(
        'Remove',
        widget.current.path.isEmpty
            ? null
            : () => widget.onChoose(const BannerChoice()),
      ),
      actions: [
        PillButton('Cancel', widget.onCancel),
        PillButton('Next', asset == null ? null : next, kind: PillKind.filled),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Focus(
            focusNode: tabsFocus,
            includeSemantics: false,
            child: SegmentedTabs(
              labels: const ['Pictures', 'Wallpapers', 'Videos'],
              selected: tab,
              onSelected: open,
            ),
          ),
          const SizedBox(height: 8),
          if (start != null) ...[
            BannerFolderCard(
              folder: start,
              onChoose: () => dialog.choose(tab, folder ?? start),
              onDefault: own.isEmpty ? null : useDefault,
            ),
            const SizedBox(height: 8),
          ],
          if (portalFailed) ...[
            const BannerNote(
              Icons.error_outline,
              'Could not open folder picker. Try again.',
            ),
            const SizedBox(height: 8),
          ],
          if (way.isNotEmpty) ...[
            _BackButton(
              folder: fileName(way.last.folder),
              onTap: back,
              focusNode: backFocus,
            ),
            const SizedBox(height: 8),
          ],
          if (gone) ...[
            BannerNote(
              Icons.link_off,
              '"${fileName(draft.path)}" was moved or deleted. '
              'Choose another file.',
            ),
            const SizedBox(height: 12),
          ],
          if (noVideos) ...[
            const BannerNote(
              Icons.videocam_off_outlined,
              "Videos can't play on this system. "
              'Pictures and GIFs still work.',
            ),
            const SizedBox(height: 12),
          ],
          Flexible(key: list, child: body),
          const SizedBox(height: 8),
          EllipsisText(
            asset == null
                ? 'Nothing selected'
                : '${fileName(asset.path)} • ${asset.detail}',
            style: TextStyle(fontSize: 12, color: look.colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

bool _isGone(Object problem) =>
    problem is PathNotFoundException ||
    // A file has the name now (ENOTDIR).
    problem is FileSystemException && problem.osError?.errorCode == 20;

/// Goes back one folder, and names the one that is open.
class _BackButton extends StatelessWidget {
  const _BackButton({
    required this.folder,
    required this.onTap,
    required this.focusNode,
  });
  final String folder;
  final VoidCallback onTap;
  final FocusNode focusNode;
  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Pressable(
      label: 'Back from $folder',
      tooltip: 'Back from $folder',
      onTap: onTap,
      radius: 18,
      focusNode: focusNode,
      color: SidebarLook.of(context).block,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 36),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 16, 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.arrow_back, size: 20),
              const SizedBox(width: 8),
              Flexible(child: _FolderName(folder)),
            ],
          ),
        ),
      ),
    ),
  );
}

class _FolderName extends StatelessWidget {
  const _FolderName(this.name);
  final String name;
  @override
  Widget build(BuildContext context) => Text(
    name,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
  );
}

/// The folders, then the files. Starts at [scrolled].
class _FolderList extends StatefulWidget {
  const _FolderList({
    super.key,
    required this.folders,
    required this.files,
    required this.chosen,
    required this.scrolled,
    required this.onScrolled,
    required this.onOpen,
    required this.onSelect,
    required this.focused,
    required this.focusNode,
  });
  final List<String> folders;
  final List<BannerFile> files;
  final String chosen;
  final double scrolled;
  final ValueChanged<double> onScrolled;
  final ValueChanged<String> onOpen, onSelect;

  /// The folder whose tile has [focusNode].
  final String? focused;
  final FocusNode focusNode;
  @override
  State<_FolderList> createState() => _FolderListState();
}

class _FolderListState extends State<_FolderList> {
  late final controller = ScrollController(
    initialScrollOffset: widget.scrolled,
  );

  @override
  void initState() {
    super.initState();
    controller.addListener(() => widget.onScrolled(controller.offset));
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final folders = widget.folders, files = widget.files;
    SliverGridDelegate tiles(double height) =>
        SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisExtent: height,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
        );
    return CustomScrollView(
      controller: controller,
      shrinkWrap: true,
      slivers: [
        SliverGrid.builder(
          gridDelegate: tiles(48),
          itemCount: folders.length,
          itemBuilder: (context, i) => _FolderTile(
            key: ValueKey(folders[i]),
            name: fileName(folders[i]),
            onOpen: () => widget.onOpen(folders[i]),
            focusNode: folders[i] == widget.focused ? widget.focusNode : null,
          ),
        ),
        if (folders.isNotEmpty && files.isNotEmpty)
          const SliverToBoxAdapter(child: SizedBox(height: 8)),
        SliverGrid.builder(
          gridDelegate: tiles(84),
          itemCount: files.length,
          itemBuilder: (context, i) => BannerTile(
            key: ValueKey(files[i].path),
            file: files[i],
            selected: files[i].path == widget.chosen,
            onSelect: () => widget.onSelect(files[i].path),
          ),
        ),
      ],
    );
  }
}

class _FolderTile extends StatelessWidget {
  const _FolderTile({
    super.key,
    required this.name,
    required this.onOpen,
    this.focusNode,
  });
  final String name;
  final VoidCallback onOpen;
  final FocusNode? focusNode;
  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    return Pressable(
      label: '$name, folder',
      tooltip: name,
      onTap: onOpen,
      radius: 16,
      color: look.block,
      focusNode: focusNode,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            Icon(Icons.folder, size: 22, color: look.accent),
            const SizedBox(width: 10),
            Expanded(child: _FolderName(name)),
          ],
        ),
      ),
    );
  }
}

/// Null while it is read, also again: its picture is gone by then.
BannerAsset? readyAsset(AsyncValue<BannerAsset>? state) =>
    state == null || state.isLoading || state.hasError ? null : state.value;

/// A box with a sentence that needs attention.
class BannerNote extends StatelessWidget {
  const BannerNote(this.icon, this.text, {super.key, this.error = false});
  final IconData icon;
  final String text;
  final bool error;
  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    final color = error ? look.colors.onErrorContainer : look.colors.onSurface;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: SmoothBox(
        color: error ? look.colors.errorContainer : look.block,
        borderRadius: look.radius(14),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(text, style: TextStyle(fontSize: 13, color: color)),
            ),
          ),
        ],
      ),
    );
  }
}

class BannerTile extends ConsumerWidget {
  const BannerTile({
    super.key,
    required this.file,
    required this.selected,
    required this.onSelect,
  });
  final BannerFile file;
  final bool selected;
  final VoidCallback onSelect;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = SidebarLook.of(context);
    final state = ref.watch(bannerAssetProvider(file.path));
    final asset = readyAsset(state);
    final chosen = selected && asset != null;
    final quiet = look.colors.onSurfaceVariant;
    final Widget picture;
    var spoken = '';
    if (asset != null) {
      spoken = ', ${asset.spoken}';
      picture = RawImage(
        image: asset.still,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
      );
    } else if (state.isLoading) {
      picture = _Waiting(child: Icon(Icons.image_outlined, color: quiet));
    } else if (state.error case BannerException(
      problem: BannerProblem.unavailable,
    )) {
      spoken = ", video, can't play on this system";
      // In the color: an Opacity here would bring back the hard corners.
      picture = Icon(
        Icons.movie_outlined,
        color: quiet.withValues(alpha: 0.55 * quiet.a),
      );
    } else {
      spoken = ", can't open";
      picture = Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.broken_image_outlined, color: quiet),
          Flexible(
            child: Text(
              "Can't open",
              style: TextStyle(fontSize: 12, color: quiet),
            ),
          ),
        ],
      );
    }
    return Pressable(
      label: '${file.name}$spoken',
      tooltip: file.name,
      selected: chosen,
      onTap: asset == null ? null : onSelect,
      radius: 16,
      color: chosen ? look.accent : null,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Stack(
          fit: StackFit.expand,
          children: [
            SmoothClip(
              radius: look.radius(12),
              child: ColoredBox(color: look.block, child: picture),
            ),
            if (asset != null && asset.moves)
              Positioned(
                left: 6,
                bottom: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: SmoothBox(
                    color: look.colors.surface,
                    borderRadius: look.radius(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (asset.kind == BannerKind.video)
                        Icon(
                          Icons.play_arrow,
                          size: 14,
                          color: look.colors.onSurface,
                        ),
                      Text(
                        asset.badge,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: look.colors.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (chosen)
              Positioned(
                right: 4,
                top: 4,
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: SmoothBox(
                    color: look.accent,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.check, size: 16, color: look.onAccent),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Nothing at first, so that what is read at once does not flash.
class _Waiting extends StatefulWidget {
  const _Waiting({required this.child});
  final Widget child;
  @override
  State<_Waiting> createState() => _WaitingState();
}

class _WaitingState extends State<_Waiting> {
  bool shown = false;
  late final timer = Timer(
    const Duration(milliseconds: 200),
    () => setState(() => shown = true),
  );

  @override
  void initState() {
    super.initState();
    timer;
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      shown ? widget.child : const SizedBox.expand();
}
