/// The controls SwiftUI takes from the system: menu pickers, steppers, action sheets,
/// swipe actions and rows that can be moved.
library;

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoActionSheet, CupertinoActionSheetAction, CupertinoIcons, showCupertinoModalPopup;
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:material_ui/material_ui.dart';

import 'kit.dart';

export 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;

/// SwiftUI's `Picker` in a form: the choices drop down from the row.
class MenuPicker<V> extends StatelessWidget implements FormRow {
  const MenuPicker(
    this.title,
    this.value,
    this.options, {
    super.key,
    required this.onChanged,
    this.icon,
    this.inset = true,
  });
  final String? icon;

  /// Off inside a card, which has its own padding.
  final bool inset;
  final String title;
  final V value;
  final List<(V, String)> options;
  final ValueChanged<V> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = context.smb;
    final shown = options.where((o) => o.$1 == value).firstOrNull?.$2 ?? '';
    // The value is wrapped by its place in the list, since a menu cannot return null as a choice.
    return PopupMenuButton<int>(
      tooltip: title,
      position: PopupMenuPosition.under,
      constraints: const BoxConstraints(maxHeight: 420),
      onSelected: (i) => onChanged(options[i].$1),
      itemBuilder: (_) => [
        for (final (i, (v, name)) in options.indexed)
          PopupMenuItem(
            value: i,
            child: Row(
              children: [
                SizedBox(
                  width: 28,
                  child: v == value ? Icon(CupertinoIcons.checkmark_alt, size: 20, color: theme.primary) : null,
                ),
                Flexible(child: Text(name)),
              ],
            ),
          ),
      ],
      child: Container(
        constraints: BoxConstraints(minHeight: inset ? 52 : 0),
        padding: inset ? const EdgeInsets.symmetric(horizontal: 16, vertical: 8) : EdgeInsets.zero,
        child: Row(
          children: [
            if (icon == null) Text(title) else Flexible(child: FaLabel(title, icon!)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                shown,
                textAlign: TextAlign.end,
                style: TextStyle(color: theme.muted),
              ),
            ),
            const SizedBox(width: 4),
            Icon(CupertinoIcons.chevron_up_chevron_down, size: 14, color: theme.muted),
          ],
        ),
      ),
    );
  }
}

/// SwiftUI's `Menu` as a row: a title in the tint that opens a list of actions.
class MenuButton extends StatelessWidget implements FormRow {
  const MenuButton(this.title, this.actions, {super.key});
  final String title;
  final List<(String, VoidCallback)> actions;

  @override
  Widget build(BuildContext context) => PopupMenuButton<VoidCallback>(
    tooltip: title,
    position: PopupMenuPosition.under,
    constraints: const BoxConstraints(maxHeight: 420),
    onSelected: (run) => run(),
    itemBuilder: (_) => [for (final (name, run) in actions) PopupMenuItem(value: run, child: Text(name))],
    child: Container(
      constraints: const BoxConstraints(minHeight: 52),
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Text(title, style: TextStyle(color: context.smb.primary)),
    ),
  );
}

/// A name and a number typed at the right end of its row.
class AmountRow extends StatelessWidget implements FormRow {
  const AmountRow(this.title, this.controller, {super.key, required this.hint, this.unit, this.onChanged});
  final Widget title;
  final TextEditingController controller;
  final String hint;
  final String? unit;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Row(
      spacing: 8,
      children: [
        title,
        Expanded(
          child: TextField(
            controller: controller,
            onChanged: onChanged,
            textAlign: TextAlign.end,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              hintText: hint,
              filled: false,
              contentPadding: const EdgeInsets.symmetric(vertical: 15),
            ),
          ),
        ),
        if (unit != null) Text(unit!),
      ],
    ),
  );
}

/// A segmented `Picker` as a row of a form.
class SegmentRow<V> extends StatelessWidget implements FormRow {
  const SegmentRow(this.options, this.value, {super.key, required this.onChanged});
  final List<(V, String)> options;
  final V value;
  final ValueChanged<V> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: Segments(options, value, onChanged: onChanged),
  );
}

/// SwiftUI's `Stepper`.
class StepperRow extends StatelessWidget implements FormRow {
  const StepperRow(this.title, this.value, {super.key, required this.min, required this.max, required this.onChanged});
  final String title;
  final int value, min, max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
    child: Row(
      children: [
        Expanded(child: Text(title)),
        DecoratedBox(
          decoration: ShapeDecoration(color: context.smb.muted.withValues(alpha: 0.16), shape: const StadiumBorder()),
          child: Row(
            children: [
              IconButton(
                tooltip: T('減'),
                onPressed: value > min ? () => onChanged(value - 1) : null,
                icon: const Icon(CupertinoIcons.minus, size: 18),
              ),
              Container(width: 1, height: 20, color: context.smb.muted.withValues(alpha: 0.3)),
              IconButton(
                tooltip: T('加'),
                onPressed: value < max ? () => onChanged(value + 1) : null,
                icon: const Icon(CupertinoIcons.plus, size: 18),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// A row that leads to another page: `NavigationLink`.
class LinkRow extends StatelessWidget implements FormRow {
  const LinkRow({super.key, required this.child, required this.onTap, this.value, this.chevron = true});

  /// Off for a row that is a button and opens a sheet.
  final bool chevron;
  final Widget child;
  final String? value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      constraints: const BoxConstraints(minHeight: 52),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Expanded(child: child),
          if (value != null) Text(value!, style: TextStyle(color: context.smb.muted)),
          if (chevron) ...[
            const SizedBox(width: 6),
            Icon(CupertinoIcons.chevron_right, size: 16, color: context.smb.muted),
          ],
        ],
      ),
    ),
  );
}

/// `FALabel`: a tinted icon and a name.
class FaLabel extends StatelessWidget {
  const FaLabel(this.title, this.icon, {super.key, this.color});
  final String title, icon;
  final Color? color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox(
        width: 26,
        child: Center(child: Fa(icon, size: 19, color: context.smb.primary)),
      ),
      const SizedBox(width: 14),
      Flexible(
        child: Text(title, style: TextStyle(color: color ?? context.smb.text, fontSize: 17)),
      ),
    ],
  );
}

/// The choosing circle of a row; a seal when the row is already dealt with.
class SelectMark extends StatelessWidget {
  const SelectMark(this.on, {super.key, this.done = false});
  final bool on, done;

  @override
  Widget build(BuildContext context) => Icon(
    done ? CupertinoIcons.checkmark_seal : (on ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle),
    color: on && !done ? context.smb.primary : context.smb.muted,
  );
}

/// `ProgressView` as a row.
class ProgressRow extends StatelessWidget implements FormRow {
  const ProgressRow({super.key, this.text});
  final String? text;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 52),
    alignment: Alignment.center,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: Row(
      mainAxisAlignment: text == null ? MainAxisAlignment.center : MainAxisAlignment.start,
      spacing: 8,
      children: [
        const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
        if (text != null) Text(text!),
      ],
    ),
  );
}

/// `PrimaryButtonStyle`.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton(this.title, {super.key, required this.onPressed});
  final String title;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: onPressed == null ? 0.4 : 1,
    child: FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        minimumSize: const Size(double.infinity, 50),
        backgroundColor: context.smb.primary,
        disabledBackgroundColor: context.smb.primary,
        foregroundColor: context.smb.onPrimary,
        disabledForegroundColor: context.smb.onPrimary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
      ),
      child: Text(title, textAlign: TextAlign.center),
    ),
  );
}

/// The `ellipsis.circle` menu of a navigation bar.
class MoreMenu extends StatelessWidget {
  const MoreMenu(this.items, {super.key});
  final List<(String, VoidCallback)> items;

  @override
  Widget build(BuildContext context) => PopupMenuButton<VoidCallback>(
    tooltip: T('更多'),
    icon: Icon(CupertinoIcons.ellipsis_circle, color: context.smb.text),
    onSelected: (run) => run(),
    itemBuilder: (_) => [for (final (label, run) in items) PopupMenuItem(value: run, child: Text(label))],
  );
}

/// SwiftUI's `DisclosureGroup`: a row that opens the rows under it.
class DisclosureRow extends StatefulWidget implements FormRow {
  const DisclosureRow(this.title, {super.key, required this.children});
  final String title;
  final List<Widget> children;

  @override
  State<DisclosureRow> createState() => _DisclosureRowState();
}

class _DisclosureRowState extends State<DisclosureRow> {
  var _open = false;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Semantics(
        button: true,
        expanded: _open,
        child: InkWell(
          onTap: () => setState(() => _open = !_open),
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Expanded(child: Text(widget.title)),
                Icon(
                  _open ? CupertinoIcons.chevron_down : CupertinoIcons.chevron_right,
                  size: 16,
                  color: context.smb.primary,
                ),
              ],
            ),
          ),
        ),
      ),
      if (_open)
        for (final child in widget.children) ...[const Divider(indent: 16, endIndent: 16), child],
    ],
  );
}

/// A `Button` standing inside a card: its title alone, in the tint.
class TextLink extends StatelessWidget {
  const TextLink(this.title, {super.key, required this.onTap, this.color, this.size});
  final double? size;
  final String title;
  final Color? color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Text(
        title,
        style: TextStyle(color: onTap == null ? context.smb.muted : (color ?? context.smb.primary), fontSize: size),
      ),
    ),
  );
}

/// The button of a navigation bar that adds something: `Image(systemName: "plus")`.
class AddButton extends StatelessWidget {
  const AddButton(this.label, {super.key, required this.onPressed});
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) =>
      IconButton(tooltip: label, onPressed: onPressed, icon: const Icon(CupertinoIcons.plus));
}

/// SwiftUI's `confirmationDialog`: the chosen action, or null when cancelled.
Future<V?> actionSheet<V>(BuildContext context, String title, List<(String, V, {bool destructive})> actions) =>
    showCupertinoModalPopup<V>(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: Text(title),
        actions: [
          for (final (label, value, :destructive) in actions)
            CupertinoActionSheetAction(
              isDestructiveAction: destructive,
              onPressed: () => Navigator.pop(context, value),
              child: Text(label),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(context), child: Text(T('取消'))),
      ),
    );

/// A destructive button that asks before it acts.
class ConfirmButton extends StatelessWidget implements FormRow {
  const ConfirmButton(this.title, {super.key, required this.onConfirmed});
  final String title;
  final VoidCallback onConfirmed;

  @override
  Widget build(BuildContext context) => ButtonRow(
    title,
    destructive: true,
    onPressed: () async {
      final yes = await actionSheet(context, T('確定嗎？'), [(title, true, destructive: true)]);
      if (yes == true && context.mounted) onConfirmed();
    },
  );
}

/// `.swipeActions`: dragging a row to the left shows its buttons, the first one at the edge.
/// Screen readers get the same as actions.
class SwipeActions extends StatefulWidget {
  const SwipeActions({required super.key, required this.child, required this.actions, this.fullSwipe = true});
  final Widget child;
  final List<(String, VoidCallback, {bool destructive})> actions;

  /// A long swipe does the first action right away.
  final bool fullSwipe;

  @override
  State<SwipeActions> createState() => _SwipeActionsState();
}

class _SwipeActionsState extends State<SwipeActions> {
  static const _button = 84.0;
  var _x = 0.0, _dragging = false;

  void _run(VoidCallback action) {
    setState(() => _x = 0);
    action();
  }

  void _ended(DragEndDetails d) {
    final open = _button * widget.actions.length, width = context.size?.width ?? open;
    _dragging = false;
    if (widget.fullSwipe && -_x > width * 0.6) return _run(widget.actions.first.$2);
    final speed = d.primaryVelocity ?? 0;
    setState(() => _x = speed < -300 || (speed < 300 && -_x > open / 2) ? -open : 0);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.actions.isEmpty) return widget.child;
    return Semantics(
      customSemanticsActions: {
        for (final (label, run, destructive: _) in widget.actions) CustomSemanticsAction(label: label): run,
      },
      child: GestureDetector(
        onHorizontalDragUpdate: (d) => setState(() {
          _dragging = true;
          _x = (_x + d.delta.dx).clamp(-(context.size?.width ?? 0), 0).toDouble();
        }),
        onHorizontalDragEnd: _ended,
        child: ClipRect(
          child: Stack(
            children: [
              if (_x < 0)
                Positioned.fill(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (label, run, :destructive) in widget.actions.reversed)
                        SizedBox(
                          width: _button,
                          child: Material(
                            color: destructive ? const Color(0xffff453a) : const Color(0xff8e8e93),
                            child: InkWell(
                              onTap: () => _run(run),
                              child: Center(
                                child: Text(
                                  label,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: Colors.white),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              AnimatedContainer(
                duration: Duration(milliseconds: _dragging ? 0 : 200),
                transform: Matrix4.translationValues(_x, 0, 0),
                child: GestureDetector(
                  onTap: _x < 0 ? () => setState(() => _x = 0) : null,
                  child: AbsorbPointer(
                    absorbing: _x < 0,
                    child: Material(color: context.smb.card, child: widget.child),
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

/// `.onDelete`: swiping a row to the left removes it. The row stays until the data is gone, so a
/// refused delete leaves it in place.
class SwipeDelete extends StatelessWidget {
  const SwipeDelete({required super.key, required this.child, required this.onDelete});
  final Widget child;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) =>
      SwipeActions(key: key, actions: [(T('刪除'), onDelete, destructive: true)], child: child);
}

/// A section whose rows can be dragged while [editing] (`.onMove` with `EditButton`).
class MovableSection extends StatelessWidget {
  const MovableSection({
    super.key,
    this.title,
    this.footer,
    required this.ids,
    required this.editing,
    required this.row,
    required this.onMoved,
  });
  final String? title, footer;
  final List<String> ids;
  final bool editing;
  final Widget Function(String id) row;
  final ValueChanged<List<String>> onMoved;

  @override
  Widget build(BuildContext context) {
    if (!editing) return SmbSection(title: title, footer: footer, children: [for (final id in ids) row(id)]);
    return SmbSection(
      title: title,
      footer: footer,
      children: [
        ReorderableListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          onReorderItem: (from, to) {
            final order = [...ids];
            order.insert(to, order.removeAt(from));
            onMoved(order);
          },
          children: [
            for (final (i, id) in ids.indexed)
              Row(
                key: ValueKey(id),
                children: [
                  Expanded(child: IgnorePointer(child: row(id))),
                  ReorderableDragStartListener(
                    index: i,
                    child: SizedBox.square(
                      dimension: 48,
                      child: Icon(CupertinoIcons.line_horizontal_3, color: context.smb.muted),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

/// `EditButton`.
class EditButton extends StatelessWidget {
  const EditButton(this.editing, {super.key, required this.onChanged});
  final bool editing;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) =>
      TextButton(onPressed: () => onChanged(!editing), child: Text(editing ? T('完成') : T('編輯')));
}
