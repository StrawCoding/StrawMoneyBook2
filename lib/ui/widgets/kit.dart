/// The building blocks every screen is made of.
library;

import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoAlertDialog, CupertinoDialogAction, CupertinoTextField;

import '../../app/format.dart';
import '../../app/l10n.dart';
import '../../app/theme.dart';
import '../../core/models.dart';
import '../../core/dates.dart';
import 'icons.dart';
import 'ios.dart';

export '../../app/format.dart';
export '../../app/l10n.dart';
export '../../app/theme.dart';
export 'icons.dart';
export 'ios.dart';

extension ThemeContext on BuildContext {
  SmbTheme get smb => SmbTheme.of(this);

  /// [dialog] opens a sheet; anything pushed from inside a sheet stays in it.
  Future<T?> push<T>(Widget page, {bool dialog = false}) {
    final inside = SheetScope.of(this) != null;
    return Navigator.of(this).push<T>(
      dialog || inside ? SheetRoute<T>((_) => page, inner: !dialog) : MaterialPageRoute<T>(builder: (_) => page),
    );
  }
}

/// Keeps content readable on wide screens.
const contentWidth = 640.0;

/// A screen: navigation bar and a scrolling column of blocks.
class SmbPage extends StatelessWidget {
  const SmbPage({
    super.key,
    required this.title,
    required this.children,
    this.actions,
    this.fab,
    this.bottom,
    this.large = false,
  });
  final String title;
  final List<Widget> children;
  final List<Widget>? actions;
  final Widget? fab, bottom;

  /// The title is written large at the top of the page, as settings pages do.
  final bool large;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: SmbNavBar(title: large ? '' : title, actions: actions),
    floatingActionButton: fab,
    bottomNavigationBar: bottom,
    body: SafeArea(
      top: false,
      bottom: false,
      child: SmbList(
        padBottom: fab == null ? 24 : 96,
        children: [
          if (large)
            Semantics(
              header: true,
              child: Text(
                title,
                style: TextStyle(color: context.smb.text, fontSize: 34, fontWeight: FontWeight.w700),
              ),
            ),
          ...children,
        ],
      ),
    ),
  );
}

class SmbList extends StatelessWidget {
  const SmbList({super.key, required this.children, this.padBottom = 24});
  final List<Widget> children;
  final double padBottom;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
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
  const SmbCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.onTap});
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
  const SmbSection({super.key, this.title, required this.children, this.footer, this.trailing});
  final String? title, footer;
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
                  children[i],
                ],
              ],
            ),
          ),
        if (footer != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: Text(footer!, style: TextStyle(color: theme.muted, fontSize: 12)),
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
    this.onTap,
    this.onLongPress,
    this.chevron = false,
    this.selected,
  });
  final String? icon, caption;
  final Widget? leading;
  final String title, detail, amount;
  final List<String> notes;
  final Color? noteColor, amountColor;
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
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                if (selected != null) ...[
                  Icon(
                    selected! ? Icons.check_circle : Icons.circle_outlined,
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
                      if (detail.isNotEmpty) Text(detail, maxLines: 2, overflow: TextOverflow.ellipsis, style: small),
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
                        if (caption != null) Text(caption!, maxLines: 1, overflow: TextOverflow.ellipsis, style: small),
                      ],
                    ),
                  ),
                ],
                if (chevron) ...[const SizedBox(width: 4), Icon(Icons.chevron_right, color: theme.muted)],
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
                if (chevron) ...[const SizedBox(width: 6), Icon(Icons.chevron_right, size: 20, color: theme.muted)],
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
  const InfoRow(this.title, this.value, {super.key, this.color});
  final String title, value;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Text(title, style: TextStyle(color: context.smb.muted)),
        const SizedBox(width: 12),
        Expanded(
          child: Text(value, textAlign: TextAlign.end, style: amountStyle(color ?? context.smb.text, 14.5)),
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
      Text(title, style: TextStyle(color: context.smb.muted, fontSize: 12.5)),
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(value, style: amountStyle(color ?? context.smb.text, size, FontWeight.w700)),
      ),
    ],
  );
}

/// What a screen shows before there is anything in it: what it is for and the first step.
class EmptyState extends StatelessWidget {
  const EmptyState(this.message, {super.key, this.action, this.onAction, this.icon = 'fa-tag'});
  final String message, icon;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => SmbCard(
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
    child: Column(
      children: [
        Fa(icon, size: 36, color: context.smb.muted),
        const SizedBox(height: 12),
        Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(color: context.smb.muted),
        ),
        if (action != null) ...[const SizedBox(height: 14), FilledButton(onPressed: onAction, child: Text(action!))],
      ],
    ),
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
          backgroundColor: theme.muted.withValues(alpha: 0.2),
        ),
      ),
    );
  }
}

/// The wide main button at the bottom of a screen or form.
class WideButton extends StatelessWidget {
  const WideButton(this.label, {super.key, required this.onPressed, this.secondary = false, this.destructive = false});
  final String label;
  final VoidCallback? onPressed;
  final bool secondary, destructive;

  @override
  Widget build(BuildContext context) {
    final theme = context.smb;
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(50),
          backgroundColor: secondary || destructive ? theme.button : theme.primary,
          foregroundColor: destructive ? theme.danger : (secondary ? theme.text : theme.onPrimary),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        child: Text(label),
      ),
    );
  }
}

Future<bool> confirm(
  BuildContext context,
  String title, {
  String? message,
  String? action,
  bool destructive = true,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: Text(title),
        content: message == null ? null : Text(message),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(context, false), child: Text(T('取消'))),
          CupertinoDialogAction(
            isDestructiveAction: destructive,
            isDefaultAction: !destructive,
            onPressed: () => Navigator.pop(context, true),
            child: Text(action ?? T('確定')),
          ),
        ],
      ),
    ) ??
    false;

Future<void> alert(BuildContext context, String title, [String? message]) => showDialog<void>(
  context: context,
  builder: (context) => CupertinoAlertDialog(
    title: Text(title),
    content: message == null ? null : Text(message),
    actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(context), child: Text(T('好')))],
  ),
);

void toast(BuildContext context, String message) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

Future<String?> askText(BuildContext context, String title, {String initial = '', String? hint}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (context) => CupertinoAlertDialog(
      title: Text(title),
      content: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: CupertinoTextField(
          controller: controller,
          autofocus: true,
          placeholder: hint,
          style: TextStyle(color: context.smb.text),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
      ),
      actions: [
        CupertinoDialogAction(onPressed: () => Navigator.pop(context), child: Text(T('取消'))),
        CupertinoDialogAction(onPressed: () => Navigator.pop(context, controller.text), child: Text(T('好'))),
      ],
    ),
  );
}

/// A full-screen form. [onSave] returns an error to show, or null to close.
class FormPage extends StatefulWidget {
  const FormPage({super.key, required this.title, required this.builder, this.onSave, this.saveLabel});
  final String title;
  final String? saveLabel;
  final List<Widget> Function(BuildContext context) builder;
  final String? Function()? onSave;

  @override
  State<FormPage> createState() => _FormPageState();
}

class _FormPageState extends State<FormPage> {
  String? _error;

  void _save() {
    FocusScope.of(context).unfocus();
    final error = widget.onSave!();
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
      actions: widget.onSave == null ? null : [TextButton(onPressed: _save, child: Text(widget.saveLabel ?? T('儲存')))],
    ),
    body: SafeArea(
      top: false,
      bottom: false,
      child: SmbList(
        children: [
          if (_error != null)
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: TextStyle(color: context.smb.danger),
            ),
          ...widget.builder(context),
        ],
      ),
    ),
  );
}

/// A text field with its label above it.
class Field extends StatelessWidget {
  const Field(
    this.label,
    this.controller, {
    super.key,
    this.hint,
    this.number = false,
    this.signed = false,
    this.lines = 1,
    this.obscure = false,
    this.onChanged,
    this.autofocus = false,
    this.raw = false,
    this.url = false,
  });
  final String label;
  final TextEditingController controller;
  final String? hint;
  final bool number, signed, obscure, autofocus;

  /// Typed exactly: logins, host names, addresses. A "corrected" password is a failed sign-in.
  final bool raw, url;
  final int lines;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Text(
          label,
          style: TextStyle(color: context.smb.muted, fontSize: 17, fontWeight: FontWeight.w600),
        ),
      ),
      TextField(
        controller: controller,
        autofocus: autofocus,
        obscureText: obscure,
        maxLines: lines,
        minLines: 1,
        onChanged: onChanged,
        autocorrect: !raw && !url,
        enableSuggestions: !raw && !url,
        textCapitalization: TextCapitalization.none,
        keyboardType: number
            ? TextInputType.numberWithOptions(decimal: true, signed: signed)
            : url
            ? TextInputType.url
            : (lines > 1 ? TextInputType.multiline : TextInputType.text),
        decoration: InputDecoration(hintText: hint),
      ),
    ],
  );
}

/// A tappable form row showing the current value.
class ValueRow extends StatelessWidget {
  const ValueRow(this.title, this.value, {super.key, this.onTap, this.icon});
  final String title, value;
  final String? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = context.smb;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Text(title, style: TextStyle(color: theme.text, fontSize: 17)),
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
                        style: TextStyle(color: theme.muted, fontSize: 17),
                      ),
                    ),
                  ],
                ),
              ),
              if (onTap != null) Icon(Icons.unfold_more, size: 18, color: theme.muted),
            ],
          ),
        ),
      ),
    );
  }
}

class SwitchRow extends StatelessWidget {
  const SwitchRow(this.title, this.value, {super.key, required this.onChanged, this.detail});
  final String title;
  final String? detail;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile.adaptive(
    title: Text(title, style: TextStyle(color: context.smb.text, fontSize: 17)),
    subtitle: detail == null ? null : Text(detail!, style: TextStyle(color: context.smb.muted, fontSize: 12)),
    value: value,
    onChanged: onChanged,
    activeTrackColor: const Color(0xff30d158),
    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
  );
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
        icon: o.icon,
        title: o.name,
        leading: null,
        amount: o.id == selected ? '✓' : '',
        amountColor: context.smb.primary,
        onTap: () => Navigator.pop(context, o.id),
      );
      return SmbPage(
        title: title,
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
class PickerRow extends StatelessWidget {
  const PickerRow(
    this.title,
    this.value,
    this.groups, {
    super.key,
    required this.onChanged,
    this.emptyLabel,
    this.placeholder,
  });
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
      onTap: () async {
        final picked = await pickOption(context, title, groups, selected: value, emptyLabel: emptyLabel);
        if (picked != null) onChanged(picked);
      },
    );
  }
}

Future<CivilDate?> pickDay(BuildContext context, CivilDate initial) async {
  final picked = await showDatePicker(
    context: context,
    initialDate: DayKeys.date(initial),
    firstDate: DateTime(2000),
    lastDate: DateTime(2100),
    locale: AppLanguage.locale,
  );
  return picked == null ? null : CivilDate.fromDateTime(picked);
}

class DayRow extends StatelessWidget {
  const DayRow(this.title, this.day, {super.key, required this.onChanged});
  final String title;
  final CivilDate day;
  final ValueChanged<CivilDate> onChanged;

  @override
  Widget build(BuildContext context) => ValueRow(
    title,
    '$day',
    onTap: () async {
      final picked = await pickDay(context, day);
      if (picked != null) onChanged(picked);
    },
  );
}

/// A month title with arrows either side.
class Stepper2 extends StatelessWidget {
  const Stepper2(this.title, {super.key, required this.onStep, this.onTitle});
  final String title;
  final ValueChanged<int>? onStep;
  final VoidCallback? onTitle;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton(
        tooltip: T('上一期'),
        onPressed: onStep == null ? null : () => onStep!(-1),
        icon: Icon(Icons.chevron_left, color: context.smb.primary),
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
              if (onTitle != null) Icon(Icons.expand_more, size: 18, color: context.smb.muted),
            ],
          ),
        ),
      ),
      IconButton(
        tooltip: T('下一期'),
        onPressed: onStep == null ? null : () => onStep!(1),
        icon: Icon(Icons.chevron_right, color: context.smb.primary),
      ),
    ],
  );
}
