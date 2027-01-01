/// The iOS chrome the SwiftUI app gets from the system: glass buttons, the navigation bar,
/// the floating tab bar and sheets.
library;

import 'dart:ui' show ImageFilter;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoRouteTransitionMixin;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;

import 'package:material_ui/material_ui.dart';

import '../../app/l10n.dart';
import '../../app/theme.dart';
import 'icons.dart';
import 'native_view.dart';
import 'platform.dart';
import 'system.dart' show CupertinoIcons;

/// Corner radius of grouped lists and of glass chrome.
const listRadius = 26.0;

Color glassFill(SmbTheme theme) => (theme.dark ? Colors.white : Colors.black).withValues(alpha: 0.05);
Color glassLine(SmbTheme theme) => (theme.dark ? Colors.white : Colors.black).withValues(alpha: 0.09);

/// The capsule that holds the buttons of a navigation bar.
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.height = 44});
  final Widget child;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = SmbTheme.of(context);
    final body = Container(
      height: height,
      constraints: BoxConstraints(minWidth: height),
      // The system draws its own glass behind.
      decoration: onIos
          ? null
          : ShapeDecoration(
              color: glassFill(theme),
              shape: StadiumBorder(side: BorderSide(color: glassLine(theme))),
            ),
      child: TextButtonTheme(
        data: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: theme.text,
            minimumSize: Size(44, height),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500),
          ),
        ),
        child: IconButtonTheme(
          data: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: theme.text)),
          child: child,
        ),
      ),
    );
    if (!onIos) return body;
    return Stack(
      children: [
        Positioned.fill(
          child: NativeView('glass', {'radius': height / 2}, hitTest: PlatformViewHitTestBehavior.transparent),
        ),
        body,
      ],
    );
  }
}

/// Says that the screens below are shown in a sheet.
class SheetScope extends InheritedWidget {
  const SheetScope({super.key, required this.root, this.onDrag, this.onDragEnd, required super.child});

  /// The finger moving the sheet down by its bar, and letting go at a speed.
  final ValueChanged<double>? onDrag, onDragEnd;

  /// The first screen of the sheet: it is closed, not gone back from.
  final bool root;

  static SheetScope? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<SheetScope>();

  @override
  bool updateShouldNotify(SheetScope old) => old.root != root;
}

/// The frame of a page sheet: the screen behind stays visible above its rounded top.
class _SheetFrame extends StatefulWidget {
  const _SheetFrame({required this.root, required this.child});
  final bool root;
  final Widget child;

  @override
  State<_SheetFrame> createState() => _SheetFrameState();
}

class _SheetFrameState extends State<_SheetFrame> {
  var _dy = 0.0, _dragging = false;

  void _drag(double delta) => setState(() {
    _dragging = true;
    _dy = (_dy + delta).clamp(0, double.infinity).toDouble();
  });

  Future<void> _release(double speed) async {
    _dragging = false;
    if (speed > 300 || _dy > MediaQuery.sizeOf(context).height * 0.25) await Navigator.maybePop(context);
    // Still here when it stays open: a short drag, or a sheet that may not be closed.
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) setState(() => _dy = 0);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return AnimatedContainer(
      duration: Duration(milliseconds: _dragging ? 0 : 200),
      transform: Matrix4.translationValues(0, _dy, 0),
      padding: EdgeInsets.only(top: media.padding.top),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(34)),
        child: MediaQuery(
          data: media.removePadding(removeTop: true),
          child: SheetScope(
            root: widget.root,
            onDrag: widget.root ? _drag : null,
            onDragEnd: widget.root ? _release : null,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// A screen that comes up as a sheet.
class SheetRoute<T> extends PageRoute<T> {
  SheetRoute(this.builder);
  final WidgetBuilder builder;

  @override
  Color? get barrierColor => Colors.black54;
  @override
  String? get barrierLabel => null;
  @override
  bool get opaque => false;
  @override
  bool get maintainState => true;
  @override
  Duration get transitionDuration => const Duration(milliseconds: 380);

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) =>
      _SheetFrame(root: true, child: Builder(builder: builder));

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => SlideTransition(
    position: Tween(
      begin: const Offset(0, 1),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic)),
    child: child,
  );
}

/// A screen pushed inside a sheet: it slides in from the side and is swiped back from the edge.
class InnerSheetRoute<T> extends PageRoute<T> with CupertinoRouteTransitionMixin<T> {
  InnerSheetRoute(this.builder);
  final WidgetBuilder builder;

  @override
  String? get title => null;
  @override
  bool get opaque => false;
  @override
  bool get maintainState => true;

  @override
  Widget buildContent(BuildContext context) => _SheetFrame(root: false, child: Builder(builder: builder));
}

/// The bar at the top of a screen: round back button or a 關閉 capsule, centred title, actions.
class SmbNavBar extends StatelessWidget implements PreferredSizeWidget {
  const SmbNavBar({super.key, this.title = '', this.leading, this.actions, this.confirm, this.automaticLeading = true});

  /// SwiftUI's confirming action, which stands apart from the other buttons.
  final Widget? confirm;
  final String title;
  final Widget? leading;
  final List<Widget>? actions;
  final bool automaticLeading;

  @override
  Size get preferredSize => const Size.fromHeight(64);

  @override
  Widget build(BuildContext context) {
    final theme = SmbTheme.of(context);
    final sheet = SheetScope.of(context);
    var back = leading;
    if (back == null && automaticLeading && (ModalRoute.of(context)?.canPop ?? false)) {
      back = sheet?.root ?? false
          ? Glass(
              child: TextButton(onPressed: () => Navigator.maybePop(context), child: Text(T('關閉'))),
            )
          : Glass(
              child: IconButton(
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: () => Navigator.maybePop(context),
                icon: const Icon(CupertinoIcons.chevron_left, size: 22),
              ),
            );
    }
    final bar = SizedBox(
      height: 64,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: NavigationToolbar(
          leading: back == null ? null : Center(widthFactor: 1, child: back),
          middle: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: theme.text, fontSize: 17, fontWeight: FontWeight.w600),
          ),
          trailing: (actions?.isEmpty ?? true) && confirm == null
              ? null
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    if (actions?.isNotEmpty ?? false)
                      Glass(
                        child: Row(mainAxisSize: MainAxisSize.min, children: actions!),
                      ),
                    if (confirm != null) Glass(child: confirm!),
                  ],
                ),
        ),
      ),
    );
    return Material(
      color: theme.bg,
      child: SafeArea(
        bottom: false,
        // A sheet is dragged away by its bar.
        child: sheet?.onDrag == null
            ? bar
            : GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragUpdate: (d) => sheet!.onDrag!(d.delta.dy),
                onVerticalDragEnd: (d) => sheet!.onDragEnd!(d.primaryVelocity ?? 0),
                child: bar,
              ),
      ),
    );
  }
}

/// The floating tab bar of iOS 26.
class SmbTabBar extends StatelessWidget {
  const SmbTabBar({super.key, required this.tabs, required this.index, required this.onSelected});
  final List<(String, String)> tabs;
  final int index;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = SmbTheme.of(context);
    final bottom = MediaQuery.paddingOf(context).bottom;
    if (onIos) return _SystemTabBar(tabs: tabs, index: index, onSelected: onSelected);
    return Padding(
      padding: EdgeInsets.fromLTRB(21, 0, 21, bottom > 21 ? 21 : 12),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(31),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: Container(
                height: 62,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: theme.card.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(31),
                  border: Border.all(color: glassLine(theme)),
                ),
                child: Row(
                  children: [
                    for (final (i, (title, icon)) in tabs.indexed)
                      Expanded(
                        child: Semantics(
                          selected: i == index,
                          button: true,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => onSelected(i),
                            child: Container(
                              decoration: ShapeDecoration(
                                color: i == index ? glassLine(theme) : null,
                                shape: const StadiumBorder(),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Fa(icon, size: 21, color: i == index ? theme.primary : theme.text),
                                  const SizedBox(height: 3),
                                  Text(
                                    title,
                                    maxLines: 1,
                                    textScaler: TextScaler.noScaling,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: i == index ? theme.primary : theme.text,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// `UITabBar`: the system draws it, and on iOS 26 floats it on its own glass.
class _SystemTabBar extends StatefulWidget {
  const _SystemTabBar({required this.tabs, required this.index, required this.onSelected});
  final List<(String, String)> tabs;
  final int index;
  final ValueChanged<int> onSelected;

  @override
  State<_SystemTabBar> createState() => _SystemTabBarState();
}

class _SystemTabBarState extends State<_SystemTabBar> {
  final _images = <String, Uint8List>{};

  @override
  void initState() {
    super.initState();
    _draw();
  }

  Future<void> _draw() async {
    for (final (_, icon) in widget.tabs) {
      final picture = (await menuIcon(icon))['image'];
      if (picture is Uint8List) _images[icon] = picture;
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 49 + MediaQuery.paddingOf(context).bottom,
    // Its pictures are given once, so it waits for them.
    child: _images.length < widget.tabs.length
        ? null
        : NativeView(
            'tabbar',
            {
              'items': [
                for (final (title, icon) in widget.tabs) {'title': title, 'image': _images[icon]},
              ],
              'value': widget.index,
              'tint': SmbTheme.of(context).primary.toARGB32(),
            },
            gestures: {Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new)},
            onChanged: (i) => widget.onSelected(i as int),
          ),
  );
}
