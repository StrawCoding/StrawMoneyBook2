/// The building blocks every screen is made of.
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show Factory;
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/format.dart';
import '../../app/l10n.dart';
import '../../app/theme.dart';
import '../../core/models.dart';
import '../../core/dates.dart';
import 'icons.dart';
import 'ios.dart';
import 'native_view.dart';
import 'platform.dart';
import 'system.dart';

export '../../app/format.dart';
export '../../app/l10n.dart';
export '../../app/theme.dart';
export 'icons.dart';
export 'ios.dart';
export 'platform.dart';
export 'system.dart';

extension ThemeContext on BuildContext {
  SmbTheme get smb => SmbTheme.of(this);

  /// [dialog] opens a sheet; anything pushed from inside a sheet stays in it.
  Future<T?> push<T>(Widget page, {bool dialog = false}) {
    final inside = SheetScope.of(this) != null;
    // A sheet covers the tab bar; a pushed page stays inside its tab.
    return Navigator.of(this, rootNavigator: dialog).push<T>(
      dialog
          ? SheetRoute<T>((_) => page)
          : inside
          ? InnerSheetRoute<T>((_) => page)
          : MaterialPageRoute<T>(builder: (_) => page),
    );
  }
}

/// Keeps content readable on wide screens.
const contentWidth = 640.0;

/// A screen: navigation bar and a scrolling column of blocks.
class SmbPage extends StatefulWidget {
  const SmbPage({
    super.key,
    required this.title,
    required this.children,
    this.actions,
    this.fab,
    this.bottom,
    this.large = false,
    this.closes = true,
    this.form = false,
    this.leading,
    this.confirm,
  });
  final Widget? leading, confirm;

  /// Off for a sheet that is left by its confirming button only.
  final bool closes;

  /// Plain text between the rows is a row too.
  final bool form;
  final String title;
  final List<Widget> children;
  final List<Widget>? actions;
  final Widget? fab, bottom;

  /// The title is written large at the top of the page, as settings pages do.
  final bool large;

  @override
  State<SmbPage> createState() => _SmbPageState();
}

class _SmbPageState extends State<SmbPage> {
  /// The large title has left the page, so the bar names it.
  var _scrolled = false;

  bool _onScroll(ScrollNotification n) {
    final scrolled = n.metrics.pixels > 44;
    if (widget.large && n.depth == 0 && scrolled != _scrolled) setState(() => _scrolled = scrolled);
    return false;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: SmbNavBar(
      title: widget.large && !_scrolled ? '' : widget.title,
      leading: widget.leading,
      actions: widget.actions,
      confirm: widget.confirm,
      automaticLeading: widget.closes,
    ),
    floatingActionButton: widget.fab,
    bottomNavigationBar: widget.bottom,
    body: SafeArea(
      top: false,
      bottom: false,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: SmbList(
          padBottom: widget.fab == null ? 24 : 96,
          form: widget.form,
          children: [
            if (widget.large)
              Semantics(
                header: true,
                child: Text(
                  widget.title,
                  style: TextStyle(color: context.smb.text, fontSize: 34, fontWeight: FontWeight.w700),
                ),
              ),
            ...widget.children,
          ],
        ),
      ),
    ),
  );
}

/// A row of a form. Consecutive ones outside any section share one card, as in SwiftUI's `Form`.
abstract interface class FormRow {}

class SmbList extends StatelessWidget {
  const SmbList({super.key, required this.children, this.padBottom = 24, this.form = false});
  final List<Widget> children;
  final double padBottom;

  /// Plain text between the rows is a row too.
  final bool form;

  static List<Widget> _grouped(List<Widget> children, bool form) {
    final out = <Widget>[];
    var rows = <Widget>[];
    void flush() {
      if (rows.isNotEmpty) out.add(SmbSection(children: rows));
      rows = [];
    }

    for (final child in children) {
      if (child is FormRow || (form && (child is Text || child is InfoRow || child is EntryRow))) {
        rows.add(child);
      } else {
        flush();
        out.add(child);
      }
    }
    flush();
    return out;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final children = _grouped(this.children, form);
      final side = box.maxWidth > contentWidth + 32 ? (box.maxWidth - contentWidth) / 2 : 16.0;
      return ListView.separated(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        // Room for the home indicator or the floating tab bar.
        padding: EdgeInsets.fromLTRB(side, 8, side, padBottom + MediaQuery.paddingOf(context).bottom),
        itemCount: children.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (_, i) => children[i],
      );
    },
  );
}

class SmbCard extends StatelessWidget {
  const SmbCard({super.key, required this.child, this.padding = const EdgeInsets.all(14), this.onTap});
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: padding, child: child),
    ),
  );
}

/// A titled card holding whole-row items divided by hairlines.
class SmbSection extends StatelessWidget {
  const SmbSection({super.key, this.title, required this.children, this.footer, this.footerError, this.trailing});

  /// A last line of the footer, in red.
  final String? title, footer, footerError;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = context.smb;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null || trailing != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title ?? '',
                    style: TextStyle(color: theme.muted, fontSize: 17, fontWeight: FontWeight.w600),
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
        if (children.isNotEmpty)
          Card(
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(listRadius)),
            child: Column(
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) const Divider(indent: 16, endIndent: 16),
                  // Bare content gets the insets of a list row.
                  children[i] is Text || children[i] is InfoRow
                      ? Container(
                          constraints: const BoxConstraints(minHeight: 52),
                          alignment: Alignment.centerLeft,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          child: children[i],
                        )
                      : children[i],
                ],
              ],
            ),
          ),
        if (footer != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: Text(footer!, style: TextStyle(color: theme.muted, fontSize: 13)),
          ),
        if (footerError != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(footerError!, style: TextStyle(color: theme.danger, fontSize: 13)),
          ),
      ],
    );
  }
}

/// Anything with a title and an amount: the one layout for every such list.
class EntryRow extends StatelessWidget {
  const EntryRow({
    super.key,
    this.icon,
    this.leading,
    required this.title,
    this.detail = '',
    this.notes = const [],
    this.noteColor,
    this.amount = '',
    this.amountColor,
    this.caption,
    this.captionColor,
    this.onTap,
    this.onLongPress,
    this.chevron = false,
    this.selected,
    this.inset = true,
    this.checked = false,
  });

  /// The tick of the chosen row in a list of options.
  final bool checked;

  /// Off inside a card, which has its own padding.
  final bool inset;
  final String? icon, caption;
  final Widget? leading;
  final String title, detail, amount;
  final List<String> notes;
  final Color? noteColor, amountColor, captionColor;
  final VoidCallback? onTap, onLongPress;
  final bool chevron;

  /// Non-null turns on the choosing circle.
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final theme = context.smb;
    final small = TextStyle(color: theme.muted, fontSize: 12);
    return Semantics(
      selected: selected ?? false,
      button: onTap != null,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: inset ? 52 : 0),
          child: Padding(
            padding: inset ? const EdgeInsets.symmetric(horizontal: 16, vertical: 8) : EdgeInsets.zero,
            child: Row(
              children: [
                if (selected != null) ...[
                  Icon(
                    selected! ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
                    color: selected! ? theme.primary : theme.muted,
                  ),
                  const SizedBox(width: 10),
                ],
                if (leading != null) ...[leading!, const SizedBox(width: 12)],
                if (icon != null) ...[IconBadge(icon), const SizedBox(width: 12)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(title, style: TextStyle(color: theme.text, fontSize: 17)),
                      if (detail.isNotEmpty || notes.isNotEmpty) const SizedBox(height: 2),
                      if (detail.isNotEmpty) Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: small),
                      for (final note in notes) Text(note, style: small.copyWith(color: noteColor)),
                    ],
                  ),
                ),
                if (amount.isNotEmpty || caption != null) ...[
                  const SizedBox(width: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 170),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (amount.isNotEmpty)
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(amount, style: amountStyle(amountColor ?? theme.text, 17, FontWeight.w400)),
                          ),
                        if (caption != null)
                          Text(
                            caption!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: small.copyWith(color: captionColor),
                          ),
                      ],
                    ),
                  ),
                ],
                if (checked) Icon(CupertinoIcons.checkmark_alt, size: 20, color: theme.primary),
                if (chevron) ...[
                  const SizedBox(width: 4),
                  Icon(CupertinoIcons.chevron_right, size: 16, color: theme.muted),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A destination in a menu: a plain tinted icon and its name.
class MenuRow extends StatelessWidget {
  const MenuRow(
    this.title,
    this.icon, {
    super.key,
    required this.onTap,
    this.detail = '',
    this.chevron = true,
    this.symbol,
  });

  /// A system symbol in place of the bundled [icon].
  final IconData? symbol;
  final String title, icon, detail;
  final VoidCallback onTap;

  /// Without one the row reads as a button, and is written in the tint.
  final bool chevron;

  @override
  Widget build(BuildContext context) {
    final theme = context.smb;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 26,
                  child: Center(
                    child: symbol != null
                        ? Icon(symbol, size: 22, color: theme.primary)
                        : Fa(icon, size: 19, color: theme.primary),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(title, style: TextStyle(color: chevron ? theme.text : theme.primary, fontSize: 17)),
                ),
                if (detail.isNotEmpty) Text(detail, style: TextStyle(color: theme.muted, fontSize: 17)),
                if (chevron) ...[
                  const SizedBox(width: 6),
                  Icon(CupertinoIcons.chevron_right, size: 16, color: theme.muted),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

TextStyle amountStyle(Color color, double size, [FontWeight weight = FontWeight.w600]) =>
    TextStyle(color: color, fontSize: size, fontWeight: weight, fontFeatures: const [FontFeature.tabularFigures()]);

/// A name on the left and its value on the right.
class InfoRow extends StatelessWidget {
  const InfoRow(this.title, this.value, {super.key, this.color, this.size = 17});
  final String title, value;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Row(
      children: [
        // A long name wraps instead of pushing its value out.
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: box.maxWidth * 0.65),
          child: Text(
            title,
            style: TextStyle(color: context.smb.muted, fontSize: size),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: amountStyle(color ?? context.smb.text, size, FontWeight.w400),
          ),
        ),
      ],
    ),
  );
}

/// A large figure with its caption, used in summary cards.
class Figure extends StatelessWidget {
  const Figure(this.title, this.value, {super.key, this.color, this.size = 22});
  final String title, value;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: TextStyle(color: context.smb.muted, fontSize: 12)),
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(value, style: amountStyle(color ?? context.smb.text, size, FontWeight.w700)),
      ),
    ],
  );
}

class Meter extends StatelessWidget {
  const Meter(this.ratio, {super.key, this.color, this.label});
  final double ratio;
  final Color? color;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final theme = context.smb;
    return Semantics(
      label: label,
      value: '${(ratio * 100).round()}%',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: LinearProgressIndicator(
          value: ratio.clamp(0, 1).toDouble(),
          minHeight: 8,
          color: color ?? (ratio > 1 ? theme.danger : theme.primary),
          backgroundColor: theme.muted.withValues(alpha: 0.25),
        ),
      ),
    );
  }
}

/// `confirmationDialog` with one action.
Future<bool> confirm(
  BuildContext context,
  String title, {
  String? message,
  String? action,
  bool destructive = true,
}) async =>
    await actionSheet(context, title, message: message, [(action ?? T('確定'), true, destructive: destructive)]) ?? false;

Future<void> alert(BuildContext context, String title, [String? message]) =>
    showPopup(context, title, [(T('好'), PopupRole.normal)], message: message);

/// An `.alert` with an action and a way out; false when cancelled.
Future<bool> ask(
  BuildContext context,
  String title, {
  String? message,
  required String action,
  String? cancel,
  bool destructive = false,
}) async =>
    await showPopup(context, title, [
      (cancel ?? T('取消'), PopupRole.cancel),
      (action, destructive ? PopupRole.destructive : PopupRole.normal),
    ], message: message) ==
    1;

/// A full-screen form. [onSave] returns an error to show, or null to close.
class FormPage extends StatefulWidget {
  const FormPage({
    super.key,
    required this.title,
    required this.builder,
    this.onSave,
    this.saveLabel,
    this.canSave = true,
    this.saveInBody = false,
    this.error,
  });

  /// What went wrong in the form's own buttons, shown where a refused save is.
  final String? error;
  final bool canSave;

  /// The saving button is the form's last row instead of one in the navigation bar.
  final bool saveInBody;
  final String title;
  final String? saveLabel;
  final List<Widget> Function(BuildContext context) builder;
  final FutureOr<String?> Function()? onSave;

  @override
  State<FormPage> createState() => _FormPageState();
}

class _FormPageState extends State<FormPage> {
  String? _error;

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    final result = widget.onSave!();
    // Without a wait when there is none, so that a second tap cannot save twice.
    final error = result is Future<String?> ? await result : result;
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(true);
    } else {
      setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: SmbNavBar(
      title: widget.title,
      leading: Glass(
        child: TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(T('取消'))),
      ),
      actions: widget.onSave == null || widget.saveInBody
          ? null
          : [TextButton(onPressed: widget.canSave ? _save : null, child: Text(widget.saveLabel ?? T('儲存')))],
    ),
    body: SafeArea(
      top: false,
      bottom: false,
      child: SmbList(
        form: true,
        children: [
          ...widget.builder(context),
          if ((widget.error ?? _error) case final error?) Text(error, style: TextStyle(color: context.smb.danger)),
          if (widget.saveInBody) ButtonRow(widget.saveLabel ?? T('儲存'), onPressed: _save),
        ],
      ),
    ),
  );
}

/// A text field as a form row; like SwiftUI's `TextField`, its label is the placeholder.
class Field extends StatelessWidget implements FormRow {
  const Field(
    this.label,
    this.controller, {
    super.key,
    this.hint,
    this.number = false,
    this.signed = false,
    this.lines = 1,
    this.minLines = 1,
    this.obscure = false,
    this.onChanged,
    this.autofocus = false,
    this.raw = false,
    this.url = false,
  });
  final String label;
  final TextEditingController controller;

  /// Shown in the empty field in place of [label].
  final String? hint;
  final bool number, signed, obscure, autofocus;

  /// Typed exactly: logins, host names, addresses. A "corrected" password is a failed sign-in.
  final bool raw, url;
  final int lines, minLines;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    child: TextField(
      controller: controller,
      autofocus: autofocus,
      obscureText: obscure,
      maxLines: lines,
      minLines: minLines,
      onChanged: onChanged,
      autocorrect: !raw && !url,
      enableSuggestions: !raw && !url,
      textCapitalization: TextCapitalization.none,
      keyboardType: number
          ? TextInputType.numberWithOptions(decimal: true, signed: signed)
          : url
          ? TextInputType.url
          : (lines > 1 ? TextInputType.multiline : TextInputType.text),
      decoration: InputDecoration(
        hintText: hint ?? label,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        filled: false,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      ),
    ),
  );
}

/// A button among the rows of a form or list: its title in the tint, or red.
class ButtonRow extends StatelessWidget implements FormRow {
  const ButtonRow(
    this.label, {
    super.key,
    required this.onPressed,
    this.destructive = false,
    this.busy = false,
    this.icon,
  });

  /// The symbol of a `Label`.
  final IconData? icon;
  final String label;
  final VoidCallback? onPressed;
  final bool destructive, busy;

  @override
  Widget build(BuildContext context) {
    final theme = context.smb;
    return Semantics(
      button: true,
      enabled: onPressed != null,
      child: InkWell(
        onTap: onPressed,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              if (icon != null) ...[Icon(icon, size: 20, color: theme.primary), const SizedBox(width: 12)],
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: onPressed == null
                        ? theme.muted.withValues(alpha: 0.6)
                        : (destructive ? theme.danger : theme.primary),
                  ),
                ),
              ),
              if (busy) const SmbSpinner(size: 18),
            ],
          ),
        ),
      ),
    );
  }
}

/// A tappable form row showing the current value.
class ValueRow extends StatelessWidget implements FormRow {
  const ValueRow(this.title, this.value, {super.key, this.onTap, this.icon, this.inset = true, this.grouped = false});

  /// Off inside a card, which has its own padding.
  final bool inset;

  /// Coloured as `GroupedPicker`: the name muted and the value in the text colour.
  final bool grouped;
  final String title, value;
  final String? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = context.smb;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: inset ? 52 : 0),
        child: Padding(
          padding: inset ? const EdgeInsets.symmetric(horizontal: 16, vertical: 8) : EdgeInsets.zero,
          child: Row(
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.5),
                child: Text(title, style: TextStyle(color: grouped ? theme.muted : theme.text, fontSize: 17)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (icon != null) ...[IconBadge(icon, size: 26), const SizedBox(width: 8)],
                    Flexible(
                      child: Text(
                        value,
                        textAlign: TextAlign.end,
                        style: TextStyle(color: grouped ? theme.text : theme.muted, fontSize: 17),
                      ),
                    ),
                  ],
                ),
              ),
              if (onTap != null) ...[
                const SizedBox(width: 6),
                Icon(CupertinoIcons.chevron_up_chevron_down, size: 14, color: theme.muted),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class SwitchRow extends StatelessWidget implements FormRow {
  const SwitchRow(this.title, this.value, {super.key, required this.onChanged, this.detail, this.icon});
  final String? icon;
  final String title;
  final String? detail;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final name = icon == null
        ? Text(title, style: TextStyle(color: context.smb.text, fontSize: 17))
        : FaLabel(title, icon!);
    final note = detail == null ? null : Text(detail!, style: TextStyle(color: context.smb.muted, fontSize: 12));
    if (!onIos) {
      return SwitchListTile(
        title: name,
        subtitle: note,
        value: value,
        onChanged: onChanged,
        activeTrackColor: const Color(0xff30d158),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      );
    }
    // As a SwiftUI `Toggle`, only the switch itself switches.
    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: MergeSemantics(
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [name, ?note],
              ),
            ),
            const SizedBox(width: 12),
            SmbSwitch(value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}

/// The system's segmented control; [pills] is the separate capsules of the entry screen.
class Segments<V> extends StatelessWidget {
  const Segments(this.options, this.value, {super.key, required this.onChanged, this.pills = false});
  final List<(V, String)> options;
  final V value;
  final ValueChanged<V> onChanged;
  final bool pills;

  @override
  Widget build(BuildContext context) {
    if (onIos && !pills) {
      return SizedBox(
        height: 32,
        child: NativeView(
          'segmented',
          {
            'titles': [for (final o in options) o.$2],
            'value': options.indexWhere((o) => o.$1 == value),
          },
          gestures: {Factory<OneSequenceGestureRecognizer>(HorizontalDragGestureRecognizer.new)},
          onChanged: (i) => onChanged(options[i as int].$1),
        ),
      );
    }
    final theme = context.smb;
    final track = (theme.dark ? Colors.white : Colors.black).withValues(alpha: theme.dark ? 0.12 : 0.07);
    final thumb = theme.dark ? Colors.white.withValues(alpha: 0.28) : Colors.white;
    Widget item((V, String) option) {
      final on = option.$1 == value;
      return Expanded(
        child: Semantics(
          selected: on,
          button: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onChanged(option.$1),
            child: Container(
              height: pills ? 40 : 32,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: ShapeDecoration(
                color: pills ? (on ? theme.primary : theme.button) : (on ? thumb : null),
                shape: const StadiumBorder(),
              ),
              child: FittedBox(
                child: Text(
                  option.$2,
                  style: TextStyle(
                    color: pills && on ? theme.onPrimary : theme.text,
                    fontSize: pills ? 17 : 13,
                    fontWeight: on || pills ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (pills) {
      return Row(
        children: [
          for (final (i, option) in options.indexed) ...[if (i > 0) const SizedBox(width: 8), item(option)],
        ],
      );
    }
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: ShapeDecoration(color: track, shape: const StadiumBorder()),
      child: Row(children: [for (final option in options) item(option)]),
    );
  }
}

class PickOption {
  const PickOption(this.id, this.name, [this.icon]);
  final String id, name;
  final String? icon;
}

class PickGroup {
  const PickGroup(this.title, this.options);
  final String title;
  final List<PickOption> options;
}

/// Keeps first-seen group order.
List<PickGroup> _grouped<V>(Iterable<V> items, String Function(V) title, PickOption Function(V) option) {
  final groups = <String, List<PickOption>>{};
  for (final item in items) {
    (groups[title(item)] ??= []).add(option(item));
  }
  return [for (final e in groups.entries) PickGroup(e.key, e.value)];
}

/// Same group names as the 資產 page.
List<PickGroup> accountGroups(Iterable<Account> accounts) => _grouped(
  accounts,
  (a) => a.accountKind == AccountKind.credit ? T('信用卡') : (a.group ?? T('未分組')),
  (a) => PickOption(a.id, a.name, accountIcon(a)),
);

/// Same group names as the 分類 page. Income groups are marked when both kinds are listed.
List<PickGroup> categoryGroups(Iterable<LedgerCategory> categories) {
  final mixed = categories.map((c) => c.kind).toSet().length > 1;
  return _grouped(categories, (c) {
    final name = c.group ?? T('未分組');
    return mixed ? '${c.kind == CategoryKind.income ? T('收入') : T('支出')} · $name' : name;
  }, (c) => PickOption(c.id, c.name, c.icon ?? 'fa-tag'));
}

/// The chosen option's id, or null when the list was closed.
Future<String?> pickOption(
  BuildContext context,
  String title,
  List<PickGroup> groups, {
  String selected = '',
  String? emptyLabel,
}) => context.push<String>(
  Builder(
    builder: (context) {
      Widget row(PickOption o) => EntryRow(
        leading: o.icon == null ? null : IconBadge(o.icon, size: 30),
        title: o.name,
        checked: o.id == selected,
        onTap: () => Navigator.pop(context, o.id),
      );
      return SmbPage(
        title: title,
        leading: Glass(
          child: TextButton(onPressed: () => Navigator.pop(context), child: Text(T('取消'))),
        ),
        children: [
          if (emptyLabel != null) SmbSection(children: [row(PickOption('', emptyLabel))]),
          for (final group in groups) SmbSection(title: group.title, children: [for (final o in group.options) row(o)]),
        ],
      );
    },
  ),
  dialog: true,
);

/// A form row that opens a list with group titles (SMB `CustomSelect`).
class PickerRow extends StatelessWidget implements FormRow {
  const PickerRow(
    this.title,
    this.value,
    this.groups, {
    super.key,
    required this.onChanged,
    this.emptyLabel,
    this.placeholder,
    this.inset = true,
    this.grouped = true,
  });

  /// Off inside a card, which has its own padding.
  final bool inset;

  /// Off where Swift uses the system's `Picker` instead of `GroupedPicker`.
  final bool grouped;
  final String title, value;
  final List<PickGroup> groups;
  final ValueChanged<String> onChanged;
  final String? emptyLabel;

  /// Shown on the form row instead of [emptyLabel] when set, without becoming a choice in the list.
  final String? placeholder;

  @override
  Widget build(BuildContext context) {
    final selected = groups.expand((g) => g.options).where((o) => o.id == value).firstOrNull;
    return ValueRow(
      title,
      selected?.name ?? placeholder ?? emptyLabel ?? T('請選擇'),
      icon: selected?.icon,
      inset: inset,
      grouped: grouped,
      onTap: () async {
        final picked = await pickOption(context, title, groups, selected: value, emptyLabel: emptyLabel);
        if (picked != null) onChanged(picked);
      },
    );
  }
}

/// The value button of the system's compact date picker.
class DateChip extends StatelessWidget {
  const DateChip(this.text, {super.key, required this.onTap});
  final String text;

  /// Is given the chip's own context, from which the picker opens.
  final ValueChanged<BuildContext> onTap;

  /// As the system writes a date in the app's language.
  static String day(BuildContext context, CivilDate day) => AppLanguage.current == AppLanguage.en
      ? MaterialLocalizations.of(context).formatShortDate(DayKeys.date(day))
      : '${day.year}年${day.month}月${day.day}日';

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => onTap(context),
    style: TextButton.styleFrom(
      backgroundColor: context.smb.muted.withValues(alpha: 0.16),
      foregroundColor: context.smb.text,
      minimumSize: const Size(0, 36),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      shape: const StadiumBorder(),
    ),
    child: Text(text),
  );
}

/// SwiftUI's `DatePicker` for a day.
class DayRow extends StatelessWidget implements FormRow {
  const DayRow(this.title, this.day, {super.key, required this.onChanged});
  final String title;
  final CivilDate day;
  final ValueChanged<CivilDate> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 52),
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
    child: Row(
      children: [
        Expanded(child: Text(title)),
        DateChip(
          DateChip.day(context, day),
          onTap: (chip) async {
            final picked = await pickDay(chip, day, onChanged: onChanged);
            if (picked != null) onChanged(picked);
          },
        ),
      ],
    ),
  );
}

/// A month title with arrows either side.
class Stepper2 extends StatelessWidget {
  const Stepper2(this.title, {super.key, required this.onStep, this.onTitle, this.labels});

  /// What the arrows are called; the previous and next period when not given.
  final (String, String)? labels;
  final String title;
  final ValueChanged<int>? onStep;
  final VoidCallback? onTitle;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton(
        tooltip: labels?.$1 ?? T('上一期'),
        onPressed: onStep == null ? null : () => onStep!(-1),
        icon: const Icon(CupertinoIcons.chevron_left, size: 20),
        color: context.smb.primary,
      ),
      Expanded(
        child: TextButton(
          onPressed: onTitle,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.smb.text, fontWeight: FontWeight.w600, fontSize: 17),
                ),
              ),
              if (onTitle != null) ...[
                const SizedBox(width: 6),
                Icon(CupertinoIcons.chevron_down, size: 12, color: context.smb.text),
              ],
            ],
          ),
        ),
      ),
      IconButton(
        tooltip: labels?.$2 ?? T('下一期'),
        onPressed: onStep == null ? null : () => onStep!(1),
        icon: const Icon(CupertinoIcons.chevron_right, size: 20),
        color: context.smb.primary,
      ),
    ],
  );
}
