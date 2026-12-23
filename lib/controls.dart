// SPDX-License-Identifier: GPL-3.0-only
/// The small parts every page of the sidebar is made of.
library;

import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'look.dart';
import 'smooth.dart';

/// Whether the last input was a key. A focus ring shows only then. Flutter's
/// own highlight mode also draws it for a mouse.
final keyboardNavigation = ValueNotifier(false);

Duration motion(BuildContext context, int milliseconds) =>
    liquidMotionReducedOf(context)
    ? Duration.zero
    : Motion.scaled(Duration(milliseconds: milliseconds));

/// Tells the quiet text inside a button how the button is.
class _Lit extends InheritedWidget {
  const _Lit({required this.lit, required this.enabled, required super.child});
  final bool lit, enabled;
  @override
  bool updateShouldNotify(_Lit old) => old.lit != lit || old.enabled != enabled;
}

/// The color of second lines and other quiet text. In a button under the
/// pointer it is the full text color, because the highlight costs contrast. In
/// a button that is off it is null, for the dimmed color of the first line.
Color? quietColor(BuildContext context) {
  final button = context.dependOnInheritedWidgetOfExactType<_Lit>();
  if (button?.enabled == false) return null;
  final colors = SidebarLook.of(context).colors;
  return litButton(context) ? colors.onSurface : colors.onSurfaceVariant;
}

/// Whether [context] is in a button under the pointer.
bool litButton(BuildContext context) =>
    context.dependOnInheritedWidgetOfExactType<_Lit>()?.lit ?? false;

/// Text in [quietColor].
class QuietText extends StatelessWidget {
  const QuietText(this.text, {super.key, required this.style, this.maxLines});
  final String text;
  final TextStyle style;
  final int? maxLines;
  @override
  Widget build(BuildContext context) => Text(
    text,
    maxLines: maxLines,
    overflow: maxLines == null ? null : TextOverflow.ellipsis,
    style: style.copyWith(color: quietColor(context)),
  );
}

/// The base of every button: mouse, touch, keyboard and screen reader.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.label,
    required this.onTap,
    required this.child,
    this.onMenu,
    this.tooltip,
    this.toggled,
    this.selected,
    this.radius = 17,
    this.pressedRadius,
    this.focusedRadius,
    this.color,
    this.foreground,
    this.focusedColor,
    this.focusedForeground,
    this.focusNode,
    this.autofocus = false,
    this.onHover,
  });

  /// What a screen reader says. The child adds nothing to it.
  final String label;

  /// Null when the control is unavailable.
  final VoidCallback? onTap;

  /// Right click, long press, the Menu key and Shift+F10.
  final VoidCallback? onMenu;
  final String? tooltip;
  final bool? toggled;
  final bool? selected;
  final double radius;
  final double? pressedRadius;
  final double? focusedRadius;
  final Color? color;
  final Color? foreground;
  final Color? focusedColor;
  final Color? focusedForeground;
  final FocusNode? focusNode;
  final bool autofocus;

  /// Hovered, or focused by keyboard.
  final ValueChanged<bool>? onHover;
  final Widget child;
  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool hovered = false, focused = false, pressed = false, told = false;

  bool get ring => focused && keyboardNavigation.value;

  void update(VoidCallback change) {
    if (!mounted) return;
    setState(change);
    final now = hovered || ring;
    if (now != told) widget.onHover?.call(told = now);
  }

  void navigated() {
    if (focused) update(() {});
  }

  @override
  void initState() {
    super.initState();
    keyboardNavigation.addListener(navigated);
  }

  @override
  void dispose() {
    keyboardNavigation.removeListener(navigated);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    final enabled = widget.onTap != null;
    final focusFill = ring ? widget.focusedColor : null;
    final fill = focusFill ?? widget.color;
    final content = focusFill != null
        ? widget.focusedForeground ?? look.onAccent
        : widget.foreground ?? look.colors.onSurface;
    final layer = !enabled
        ? 0.0
        : pressed
        ? 0.1
        : hovered
        ? 0.08
        : 0.0;
    final radius = pressed
        ? widget.pressedRadius ?? widget.radius
        : ring
        ? widget.focusedRadius ?? widget.radius
        : widget.radius;
    final tint = content.withValues(alpha: layer);
    final shown = !enabled ? content.withValues(alpha: 0.62) : content;
    Widget result = Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: Padding(
            // Room for the ring, taken from the fill and not from the layout.
            padding: EdgeInsets.all(ring ? 4 : 0),
            child: AnimatedContainer(
              duration: motion(context, 200),
              curve: const Cubic(0.34, 0.80, 0.34, 1),
              decoration: SmoothBox(
                color: fill == null ? tint : Color.alphaBlend(tint, fill),
                borderRadius: look.radius(ring ? radius - 4 : radius),
              ),
            ),
          ),
        ),
        if (ring)
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: SmoothBox(
                  border: Border.all(color: look.colors.onSurface, width: 2),
                  borderRadius: look.radius(radius),
                ),
              ),
            ),
          ),
        IconTheme.merge(
          data: IconThemeData(
            color: enabled ? content : content.withValues(alpha: 0.55),
          ),
          child: DefaultTextStyle.merge(
            style: TextStyle(color: shown),
            child: _Lit(
              lit: layer > 0,
              enabled: enabled,
              child: ExcludeSemantics(child: widget.child),
            ),
          ),
        ),
      ],
    );
    result = Semantics(
      container: true,
      button: true,
      enabled: enabled,
      toggled: widget.toggled,
      selected: widget.selected,
      label: widget.label,
      onTap: widget.onTap,
      onLongPress: widget.onMenu,
      onLongPressHint: widget.onMenu == null ? null : 'Show options',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: widget.onTap,
        onTapDown: enabled ? (_) => update(() => pressed = true) : null,
        onTapUp: enabled ? (_) => update(() => pressed = false) : null,
        onTapCancel: enabled ? () => update(() => pressed = false) : null,
        onSecondaryTap: widget.onMenu,
        onLongPress: widget.onMenu,
        child: result,
      ),
    );
    if (widget.tooltip != null) {
      result = Tooltip(
        message: widget.tooltip,
        excludeFromSemantics: true,
        triggerMode: widget.onMenu == null
            ? TooltipTriggerMode.longPress
            : TooltipTriggerMode.manual,
        child: result,
      );
    }
    result = FocusableActionDetector(
      enabled: enabled || widget.onMenu != null,
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      mouseCursor: enabled
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onFocusChange: (v) => update(() => focused = v),
      onShowHoverHighlight: (v) => update(() => hovered = v),
      includeFocusSemantics: false,
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap?.call();
            return null;
          },
        ),
      },
      child: result,
    );
    final menu = widget.onMenu;
    return menu == null
        ? result
        : CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.contextMenu): menu,
              const SingleActivator(LogicalKeyboardKey.f10, shift: true): menu,
            },
            child: result,
          );
  }
}

/// One of the panel's cards.
class SidebarCard extends StatelessWidget {
  const SidebarCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(8),
  });
  final Widget child;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    return DecoratedBox(
      decoration: SmoothBox(color: look.card, borderRadius: look.radius(17)),
      child: Material(
        type: MaterialType.transparency,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

class RoundButton extends StatelessWidget {
  const RoundButton(
    this.icon,
    this.label,
    this.onTap, {
    super.key,
    this.size = 36,
    this.iconSize = 20,
    this.color,
    this.foreground,
    this.focusNode,
    this.autofocus = false,
    this.toggled,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final double size;
  final double iconSize;
  final Color? color;
  final Color? foreground;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool? toggled;
  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: Pressable(
      label: label,
      tooltip: label,
      onTap: onTap,
      radius: size / 2,
      color: color,
      foreground: foreground,
      focusNode: focusNode,
      autofocus: autofocus,
      toggled: toggled,
      child: Center(child: Icon(icon, size: iconSize)),
    ),
  );
}

enum PillKind { plain, filled, danger }

class PillButton extends StatelessWidget {
  const PillButton(
    this.label,
    this.onTap, {
    super.key,
    this.kind = PillKind.plain,
    this.icon,
    this.height = 36,
    this.autofocus = false,
    this.tooltip,
  });
  final String label;
  final VoidCallback? onTap;
  final PillKind kind;
  final IconData? icon;
  final double height;
  final bool autofocus;
  final String? tooltip;
  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    final (color, foreground) = switch (kind) {
      PillKind.plain => (look.block, look.colors.onSurface),
      PillKind.filled => (look.accent, look.onAccent),
      PillKind.danger => (look.colors.error, look.colors.onError),
    };
    return Pressable(
      label: label,
      tooltip: tooltip,
      onTap: onTap,
      radius: height / 2,
      color: onTap == null ? look.block : color,
      foreground: onTap == null ? look.colors.onSurface : foreground,
      autofocus: autofocus,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: height),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: height / 2 - 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Only the picture of a switch. The row around it takes the input.
class SwitchFigure extends StatelessWidget {
  const SwitchFigure(this.on, {super.key, this.enabled = true});
  final bool on;
  final bool enabled;
  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    final duration = motion(context, 150);
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: AnimatedContainer(
        duration: duration,
        width: 52,
        height: 32,
        decoration: SmoothBox(
          color: on ? look.accent : look.block,
          border: Border.all(
            color: on ? look.accent : look.colors.onSurfaceVariant,
            width: 2,
          ),
          borderRadius: BorderRadius.circular(16),
        ),
        child: AnimatedAlign(
          duration: duration,
          alignment: on ? Alignment.centerRight : Alignment.centerLeft,
          child: AnimatedContainer(
            duration: duration,
            width: on ? 28 : 18,
            height: on ? 28 : 18,
            margin: EdgeInsets.symmetric(horizontal: on ? 0 : 5),
            decoration: SmoothBox(
              color: on ? look.onAccent : look.colors.onSurfaceVariant,
              shape: BoxShape.circle,
            ),
            child: on ? Icon(Icons.check, size: 18, color: look.accent) : null,
          ),
        ),
      ),
    );
  }
}

/// A row with a switch, where the whole row is the button.
class SwitchRow extends StatelessWidget {
  const SwitchRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.detail,
    this.icon,
    this.color,
    this.radius = 14,
    this.minHeight = 52,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    this.focusNode,
    this.oneLine = false,
  });
  final String label;
  final String? detail;
  final IconData? icon;
  final bool value;

  /// For a row of a fixed height: a label that does not fit is cut.
  final bool oneLine;
  final ValueChanged<bool>? onChanged;
  final Color? color;
  final double radius;
  final double minHeight;
  final EdgeInsets padding;
  final FocusNode? focusNode;
  @override
  Widget build(BuildContext context) => Pressable(
    label: detail == null ? label : '$label. $detail',
    toggled: value,
    onTap: onChanged == null ? null : () => onChanged!(!value),
    radius: radius,
    color: color,
    focusNode: focusNode,
    child: ConstrainedBox(
      constraints: BoxConstraints(minHeight: minHeight),
      child: Padding(
        padding: padding,
        child: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 20),
              const SizedBox(width: 10),
            ],
            Expanded(child: RowText(label, detail, oneLine: oneLine)),
            const SizedBox(width: 8),
            SwitchFigure(value, enabled: onChanged != null),
          ],
        ),
      ),
    ),
  );
}

/// A label with an optional second line in the quieter color.
class RowText extends StatelessWidget {
  const RowText(this.label, this.detail, {super.key, this.oneLine = false});
  final bool oneLine;
  final String label;
  final String? detail;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        maxLines: oneLine ? 1 : null,
        overflow: oneLine ? TextOverflow.ellipsis : null,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
      ),
      if (detail != null)
        Text(
          detail!,
          style: TextStyle(fontSize: 12, color: quietColor(context)),
        ),
    ],
  );
}

/// Two or three choices side by side.
class SegmentedTabs extends StatelessWidget {
  const SegmentedTabs({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
    this.icons,
  });
  final List<String> labels;
  final List<IconData>? icons;
  final int selected;
  final ValueChanged<int> onSelected;
  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    return DecoratedBox(
      decoration: SmoothBox(color: look.block, borderRadius: look.radius(20)),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          children: [
            for (final (i, label) in labels.indexed)
              Expanded(
                child: Pressable(
                  label: label,
                  selected: i == selected,
                  onTap: () => onSelected(i),
                  radius: 16,
                  color: i == selected ? look.accent : null,
                  foreground: i == selected
                      ? look.onAccent
                      : look.colors.onSurface,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 32),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (icons != null) ...[
                          Icon(icons![i], size: 18),
                          const SizedBox(width: 6),
                        ],
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One line, or [maxLines], that ends in an ellipsis, with the whole text in a
/// tooltip only when it did not fit. [tooltip] may say more than the text.
class EllipsisText extends StatelessWidget {
  const EllipsisText(
    this.text, {
    super.key,
    required this.style,
    this.maxLines = 1,
    this.tooltip,
  });
  final String text;
  final int maxLines;
  final String? tooltip;
  final TextStyle style;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: DefaultTextStyle.of(context).style.merge(style),
        ),
        maxLines: maxLines,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: bounds.maxWidth);
      final cut = painter.didExceedMaxLines;
      painter.dispose();
      final line = Text(
        text,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
      return cut
          ? Tooltip(
              message: tooltip ?? text,
              excludeFromSemantics: true,
              child: line,
            )
          : line;
    },
  );
}

/// The frame of a screen over the page: a title, a body that scrolls when it
/// has to, and buttons that never do.
class ScreenFrame extends StatelessWidget {
  const ScreenFrame({
    super.key,
    required this.title,
    required this.child,
    this.actions = const [],
    this.leading,
    this.corner,
    this.scrolls = false,
  });
  final String title;

  /// Beside the title.
  final Widget? corner;
  final Widget child;
  final List<Widget> actions;

  /// A button at the left end of the last row.
  final Widget? leading;

  /// The body scrolls by itself.
  final bool scrolls;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
          ?corner,
        ],
      ),
      const SizedBox(height: 14),
      Flexible(child: scrolls ? child : SingleChildScrollView(child: child)),
      if (actions.isNotEmpty || leading != null) ...[
        const SizedBox(height: 14),
        Wrap(
          alignment: leading == null
              ? WrapAlignment.end
              : WrapAlignment.spaceBetween,
          spacing: 8,
          runSpacing: 8,
          children: [
            ?leading,
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: actions,
            ),
          ],
        ),
      ],
    ],
  );
}

/// Keys that move the focus or a value.
final navigationKeys = {
  LogicalKeyboardKey.tab,
  LogicalKeyboardKey.arrowLeft,
  LogicalKeyboardKey.arrowRight,
  LogicalKeyboardKey.arrowUp,
  LogicalKeyboardKey.arrowDown,
  LogicalKeyboardKey.home,
  LogicalKeyboardKey.end,
  LogicalKeyboardKey.pageUp,
  LogicalKeyboardKey.pageDown,
};

/// Puts a screen over the dimmed page. A press beside it dismisses it, and the
/// focus stays inside.
class ScreenOverlay extends StatelessWidget {
  const ScreenOverlay({
    super.key,
    required this.onDismiss,
    required this.child,
  });
  final VoidCallback onDismiss;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    final reduced = liquidMotionReducedOf(context);
    return TweenAnimationBuilder(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: Motion.scaled(Duration(milliseconds: reduced ? 100 : 200)),
      curve: Motion.md3EmphasizedDecelerate,
      builder: (context, t, card) => Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: onDismiss,
            // Over the whole panel, so with the corners of the panel.
            child: DecoratedBox(
              decoration: SmoothBox(
                color: look.colors.scrim.withValues(alpha: 0.5 * t),
                borderRadius: look.radius(19),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Center(
              child: Transform.translate(
                offset: Offset(0, reduced ? 0 : 24 * (1 - t)),
                child: Opacity(opacity: t, child: card),
              ),
            ),
          ),
        ],
      ),
      child: FocusScope(
        autofocus: true,
        child: Focus(
          autofocus: true,
          skipTraversal: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: () {},
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: SmoothBox(
                color: look.colors.surfaceContainerLow,
                borderRadius: look.radius(24),
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// One line of input. The shell has none of the parts that Flutter's own text
/// field needs, so this is the bare editor with a look of its own.
class LineInput extends StatefulWidget {
  const LineInput({
    super.key,
    required this.label,
    required this.controller,
    this.onSubmitted,
    this.onChanged,
    this.obscure = false,
    this.autofocus = false,
    this.trailing,
    this.enabled = true,
    this.maxLength = 200,
  });

  /// Shown while it is empty, and what a screen reader says.
  final String label;
  final TextEditingController controller;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final bool obscure;
  final bool autofocus;
  final bool enabled;
  final Widget? trailing;
  final int maxLength;
  @override
  State<LineInput> createState() => _LineInputState();
}

class _LineInputState extends State<LineInput> {
  late final node = FocusNode(debugLabel: widget.label);

  @override
  void initState() {
    super.initState();
    node.addListener(changed);
  }

  void changed() => setState(() {});

  @override
  void dispose() {
    node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    final colors = look.colors;
    final style = DefaultTextStyle.of(context).style
        .copyWith(fontSize: 14, color: colors.onSurface);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: widget.enabled ? node.requestFocus : null,
      child: MouseRegion(
        cursor: SystemMouseCursors.text,
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.only(left: 12, right: 4),
          decoration: SmoothBox(
            borderRadius: look.radius(12),
            border: Border.all(
              color: node.hasFocus ? look.accent : colors.onSurfaceVariant,
              width: 2,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      ValueListenableBuilder(
                        valueListenable: widget.controller,
                        builder: (_, value, _) => value.text.isNotEmpty
                            ? const SizedBox.shrink()
                            : ExcludeSemantics(
                                child: Text(
                                  widget.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ),
                      ),
                      Semantics(
                        label: widget.label,
                        child: EditableText(
                          controller: widget.controller,
                          focusNode: node,
                          autofocus: widget.autofocus,
                          readOnly: !widget.enabled,
                          obscureText: widget.obscure,
                          autocorrect: false,
                          enableSuggestions: !widget.obscure,
                          style: style,
                          cursorColor: colors.onSurface,
                          backgroundCursorColor: colors.onSurfaceVariant,
                          selectionColor: look.accent.withValues(alpha: 0.4),
                          inputFormatters: [
                            LengthLimitingTextInputFormatter(widget.maxLength),
                          ],
                          onChanged: widget.onChanged,
                          onSubmitted: widget.onSubmitted,
                          onEditingComplete: () {},
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              ?widget.trailing,
            ],
          ),
        ),
      ),
    );
  }
}

/// A row of a list on a screen: an icon, a label, a detail and what follows.
class ScreenRow extends StatelessWidget {
  const ScreenRow({
    super.key,
    required this.icon,
    required this.label,
    this.detail,
    this.onTap,
    this.selected = false,
    this.enabled = true,
    this.trailing,
    this.below,
  });
  final Widget icon;
  final String label;
  final String? detail;
  final VoidCallback? onTap;
  final bool selected;
  final bool enabled;

  /// Beside the row and not part of its press.
  final Widget? trailing;
  final Widget? below;
  @override
  Widget build(BuildContext context) {
    final look = SidebarLook.of(context);
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        children: [
          SizedBox.square(dimension: 20, child: icon),
          const SizedBox(width: 10),
          Expanded(child: RowText(label, detail)),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: DecoratedBox(
        decoration: SmoothBox(
          color: selected ? look.colors.secondaryContainer : look.block,
          borderRadius: look.radius(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: onTap == null && enabled
                        ? Align(alignment: Alignment.centerLeft, child: content)
                        : Pressable(
                            label: detail == null ? label : '$label, $detail',
                            selected: selected,
                            onTap: enabled ? onTap : null,
                            radius: 14,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 44),
                              child: content,
                            ),
                          ),
                  ),
                ),
                if (trailing != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: trailing,
                  ),
              ],
            ),
            ?below,
          ],
        ),
      ),
    );
  }
}

/// The name of a part of a screen.
class PartTitle extends StatelessWidget {
  const PartTitle(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10, bottom: 6),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    ),
  );
}

/// A sentence that is not a control: an error, or that a list is empty.
class ScreenNote extends StatelessWidget {
  const ScreenNote(this.text, {super.key, this.error = false});
  final String text;
  final bool error;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Semantics(
        liveRegion: error,
        child: Text(
          text,
          style: TextStyle(
            fontSize: 13,
            color: error ? colors.error : colors.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
