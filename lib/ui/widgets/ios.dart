/// The iOS chrome the SwiftUI app gets from the system: glass buttons, the navigation bar,
/// the floating tab bar and sheets.
library;

import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../../app/l10n.dart';
import '../../app/theme.dart';
import 'icons.dart';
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
    return Container(
      height: height,
      constraints: BoxConstraints(minWidth: height),
      decoration: ShapeDecoration(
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
  }
}

/// Says that the screens below are shown in a sheet.
class SheetScope extends InheritedWidget {
  const SheetScope({super.key, required this.root, required super.child});

  /// The first screen of the sheet: it is closed, not gone back from.
  final bool root;

  static SheetScope? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<SheetScope>();

  @override
  bool updateShouldNotify(SheetScope old) => old.root != root;
}

/// The frame of a page sheet: the screen behind stays visible above its rounded top.
class _SheetFrame extends StatelessWidget {
  const _SheetFrame({required this.root, required this.child});
  final bool root;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(top: media.padding.top),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(34)),
        child: MediaQuery(
          data: media.removePadding(removeTop: true),
          child: SheetScope(root: root, child: child),
        ),
      ),
    );
  }
}

/// A screen that comes up as a sheet, or is pushed inside one ([inner]).
class SheetRoute<T> extends PageRoute<T> {
  SheetRoute(this.builder, {this.inner = false});
  final WidgetBuilder builder;
  final bool inner;

  @override
  Color? get barrierColor => inner ? null : Colors.black54;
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
      _SheetFrame(
        root: !inner,
        child: Builder(builder: builder),
      );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => SlideTransition(
    position: Tween(
      begin: inner ? const Offset(1, 0) : const Offset(0, 1),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic)),
    child: child,
  );
}

/// The bar at the top of a screen: round back button or a 關閉 capsule, centred title, actions.
class SmbNavBar extends StatelessWidget implements PreferredSizeWidget {
  const SmbNavBar({super.key, this.title = '', this.leading, this.actions, this.automaticLeading = true});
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
          trailing: actions == null || actions!.isEmpty
              ? null
              : Glass(
                  child: Row(mainAxisSize: MainAxisSize.min, children: actions!),
                ),
        ),
      ),
    );
    return Material(
      color: theme.bg,
      child: SafeArea(
        bottom: false,
        // A sheet is dragged away by its bar.
        child: sheet?.root ?? false
            ? GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragEnd: (d) {
                  if ((d.primaryVelocity ?? 0) > 300) Navigator.maybePop(context);
                },
                child: bar,
              )
            : bar,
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
