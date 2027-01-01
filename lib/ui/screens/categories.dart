/// 分類管理: by kind and group, with ordering, icons, archiving and deletion.
library;

import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/fa_icons.dart';
import '../../core/ledger_book.dart';
import '../scope.dart';
import '../widgets/kit.dart';

String _groupTitle(String group) => group.isEmpty ? T('未分組') : group;

class CategoriesScreen extends StatefulWidget {
  const CategoriesScreen({super.key});

  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen> {
  var _kind = CategoryKind.expense;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final groups = <String, List<LedgerCategory>>{};
    for (final c in store.categories(_kind)) {
      (groups[c.group ?? ''] ??= []).add(c);
    }
    final archived = store.archivedCategories(_kind);
    Widget row(LedgerCategory c) => EntryRow(
      leading: IconBadge(c.icon, size: 30),
      title: c.name,
      onTap: () => context.push(CategoryForm(category: c, kind: c.kind), dialog: true),
    );

    return SmbPage(
      title: T('分類'),
      actions: [
        TextButton(onPressed: () => context.push(CategoryOrderScreen(_kind), dialog: true), child: Text(T('排序'))),
        AddButton(T('新增分類'), onPressed: () => context.push(CategoryForm(kind: _kind), dialog: true)),
      ],
      children: [
        SegmentRow(
          [(CategoryKind.expense, T('支出')), (CategoryKind.income, T('收入'))],
          _kind,
          onChanged: (v) => setState(() => _kind = v),
        ),
        for (final MapEntry(key: name, value: list) in groups.entries)
          SmbSection(title: _groupTitle(name), children: [for (final c in list) row(c)]),
        if (archived.isNotEmpty) SmbSection(title: T('已封存'), children: [for (final c in archived) row(c)]),
      ],
    );
  }
}

/// A picked picture as the category icon: 72 px on its longer side, stored inside the category.
String? encodeIconImage(Uint8List bytes) {
  final image = img.decodeImage(bytes);
  if (image == null) return null;
  final small = image.width >= image.height
      ? img.copyResize(image, width: 72, interpolation: img.Interpolation.average)
      : img.copyResize(image, height: 72, interpolation: img.Interpolation.average);
  return 'img:${base64Encode(img.encodePng(small))}';
}

class CategoryForm extends StatefulWidget {
  const CategoryForm({super.key, this.category, required this.kind});
  final LedgerCategory? category;
  final CategoryKind kind;

  @override
  State<CategoryForm> createState() => _CategoryFormState();
}

class _CategoryFormState extends State<CategoryForm> {
  late final CategoryProfile _profile = widget.category == null
      ? CategoryProfile(name: '', kind: widget.kind)
      : CategoryProfile.of(widget.category!);
  late final _name = TextEditingController(text: _profile.name);
  late final _group = TextEditingController(text: _profile.group);
  var _newGroup = false;
  String? _failure;

  @override
  void dispose() {
    _name.dispose();
    _group.dispose();
    super.dispose();
  }

  String? _save() {
    final store = context.store;
    _profile
      ..name = _name.text
      ..group = _newGroup ? _group.text : _profile.group;
    final ok = store.run((b) => b.saveCategory(store.activeLedgerId, _profile, id: widget.category?.id));
    return ok ? null : store.takeError();
  }

  Future<void> _import(Future<Uint8List?> Function() read) async {
    try {
      final bytes = await read();
      if (bytes == null) return;
      final icon = await compute(encodeIconImage, bytes);
      if (!mounted) return;
      if (icon == null) return setState(() => _failure = T('無法讀取這個圖片'));
      setState(() {
        _profile.icon = icon;
        _failure = null;
      });
    } catch (_) {
      if (mounted) setState(() => _failure = T('無法讀取這個圖片'));
    }
  }

  Future<void> _delete(LedgerCategory category) async {
    final store = context.store;
    final navigator = Navigator.of(context);
    final records = store.book.categoryHasRecords(category.id);
    final removable = store.book.removableCategoryEntries(category.id, store.today).length;
    final removing = await actionSheet(
      context,
      records
          ? T('刪除「{0}」？可刪除的紀錄 {1} 筆，刪除資料會改變帳戶餘額。保留的資料之後可在「資料管理與備份 → 進階管理」刪除。刪除後無法復原。', [category.name, removable])
          : T('刪除「{0}」？', [category.name]),
      [
        (records ? T('刪除分類，保留資料') : T('刪除分類'), false, destructive: true),
        if (records && removable > 0) (T('刪除分類和資料'), true, destructive: true),
      ],
    );
    if (removing == null || !mounted) return;
    if (store.run((b) => b.deleteCategory(category.id, removingData: removing, today: store.today))) {
      navigator.pop();
    } else {
      setState(() => _failure = store.takeError());
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final category = widget.category;
    final groups = {
      for (final c in [...store.categories(_profile.kind), ...store.archivedCategories(_profile.kind)]) ?c.group,
      if (!_newGroup && _profile.group.isNotEmpty) _profile.group,
    };
    const addGroup = '\u0000new';
    return FormPage(
      title: category == null ? T('新增分類') : T('分類詳情'),
      onSave: _save,
      error: _failure,
      builder: (context) => [
        SmbSection(
          children: [
            Field(T('分類名稱'), _name),
            MenuPicker(
              T('所屬群組'),
              _newGroup ? addGroup : _profile.group,
              [('', T('未分組')), for (final g in groups) (g, g), (addGroup, T('新增群組…'))],
              onChanged: (v) => setState(() {
                _newGroup = v == addGroup;
                _profile.group = _newGroup ? '' : v;
              }),
            ),
            if (_newGroup) Field(T('新群組名稱'), _group),
          ],
        ),
        SmbSection(
          title: T('圖示'),
          children: [
            LinkRow(
              onTap: () async {
                final picked = await context.push<String>(IconPickerScreen(_profile.icon));
                if (picked != null) setState(() => _profile.icon = picked);
              },
              child: Row(
                children: [
                  Expanded(child: Text(T('選擇圖示'))),
                  CategoryIcon(_profile.icon, color: context.smb.text),
                ],
              ),
            ),
            if (_profile.icon?.startsWith('img:') ?? false) Text(T('目前使用匯入的圖片')),
            ButtonRow(
              T('從照片匯入圖示'),
              onPressed: () => _import(
                () async => (await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 600))?.readAsBytes(),
              ),
            ),
            ButtonRow(
              T('從檔案匯入圖示'),
              onPressed: () => _import(() async => (await FilePicker.pickFile(type: FileType.image))?.readAsBytes()),
            ),
          ],
        ),
        SmbSection(
          title: T('新增交易時的預設值'),
          children: [
            if (_profile.kind == CategoryKind.expense)
              SwitchRow(
                T('報銷'),
                _profile.defaultReimbursable,
                onChanged: (v) => setState(() => _profile.defaultReimbursable = v),
              ),
            SwitchRow(
              T('紀錄預算'),
              _profile.defaultInBudget,
              onChanged: (v) => setState(() => _profile.defaultInBudget = v),
            ),
            SwitchRow(
              T('紀錄收支'),
              _profile.defaultInAnalysis,
              onChanged: (v) => setState(() => _profile.defaultInAnalysis = v),
            ),
          ],
        ),
        if (category != null)
          SmbSection(
            children: [
              ButtonRow(
                category.archived == true ? T('恢復分類') : T('封存分類'),
                destructive: category.archived != true,
                onPressed: () {
                  final ok = store.run((b) => b.setCategoryArchived(category.archived != true, category.id));
                  if (ok) Navigator.pop(context);
                },
              ),
              ButtonRow(T('刪除分類'), destructive: true, onPressed: () => _delete(category)),
            ],
          ),
      ],
    );
  }
}

class IconPickerScreen extends StatelessWidget {
  const IconPickerScreen(this.icon, {super.key});

  /// The one in use.
  final String? icon;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: SmbNavBar(title: T('選擇圖示')),
    body: SafeArea(
      child: GridView.builder(
        padding: const EdgeInsets.all(16),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 6,
          mainAxisSpacing: 10,
          mainAxisExtent: 40,
        ),
        itemCount: faPicker.length,
        itemBuilder: (context, i) => Semantics(
          button: true,
          selected: faPicker[i] == faName(icon),
          label: faPicker[i].substring(3),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.pop(context, faPicker[i]),
            child: Center(
              child: Container(
                width: 44,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  color: faPicker[i] == faName(icon) ? context.smb.primary.withValues(alpha: 0.3) : null,
                ),
                child: Fa(faPicker[i], color: context.smb.text),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Drag to reorder categories and groups. A category dropped under another title joins that group.
class CategoryOrderScreen extends StatefulWidget {
  const CategoryOrderScreen(this.kind, {super.key});
  final CategoryKind kind;

  @override
  State<CategoryOrderScreen> createState() => _CategoryOrderScreenState();
}

class _CategoryOrderScreenState extends State<CategoryOrderScreen> {
  var _byGroup = false;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final theme = context.smb;
    final all = store.categories(widget.kind);
    // "" is the ungrouped one.
    final groups = {for (final c in all) c.group ?? ''}.toList();
    // Titles (a String) and categories in display order.
    final lines = <Object>[
      for (final g in groups) ...[g, ...all.where((c) => (c.group ?? '') == g)],
    ];

    void arrange(List<({String id, String group})> order) =>
        store.run((b) => b.arrangeCategories(store.activeLedgerId, order));

    void moveLine(int from, int to) {
      final moved = [...lines];
      final item = moved.removeAt(from);
      moved.insert(to, item);
      var group = groups.firstOrNull ?? '';
      final order = <({String id, String group})>[];
      for (final line in moved) {
        if (line is String) {
          group = line;
        } else if (line is LedgerCategory) {
          order.add((id: line.id, group: group));
        }
      }
      arrange(order);
    }

    void moveGroup(int from, int to) {
      final next = [...groups];
      next.insert(to, next.removeAt(from));
      arrange([
        for (final g in next)
          for (final c in all.where((c) => (c.group ?? '') == g)) (id: c.id, group: g),
      ]);
    }

    final count = _byGroup ? groups.length : lines.length;
    // The rows are one list, so that dragging can scroll it; each paints its part of the section.
    Widget row(int i, String key, Widget child, {Widget? action, bool fixed = false}) => Material(
      key: ValueKey(key),
      color: Theme.of(context).cardTheme.color,
      borderRadius: BorderRadius.vertical(
        top: i == 0 ? const Radius.circular(listRadius) : Radius.zero,
        bottom: i == count - 1 ? const Radius.circular(listRadius) : Radius.zero,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (i > 0) const Divider(indent: 16, endIndent: 16),
          Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.only(left: 16),
            child: Row(
              children: [
                Expanded(child: child),
                ?action,
                if (!fixed)
                  ReorderableDragStartListener(
                    index: i,
                    child: SizedBox.square(
                      dimension: 48,
                      child: Icon(CupertinoIcons.line_horizontal_3, color: theme.muted),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );

    return Scaffold(
      appBar: SmbNavBar(
        title: T('排序與群組'),
        automaticLeading: false,
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(T('完成')))],
      ),
      body: SafeArea(
        child: ReorderableListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          buildDefaultDragHandles: false,
          onReorderItem: _byGroup ? moveGroup : moveLine,
          header: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: SmbSection(
              children: [
                SegmentRow(
                  [(false, T('分類')), (true, T('群組'))],
                  _byGroup,
                  onChanged: (v) => setState(() => _byGroup = v),
                ),
              ],
            ),
          ),
          footer: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: Text(
              _byGroup ? T('拖曳右側把手調整群組順序。') : T('拖曳右側把手調整順序；拖到另一個群組標題下方即換群組。'),
              style: TextStyle(color: theme.muted, fontSize: 13),
            ),
          ),
          itemCount: count,
          itemBuilder: (context, i) {
            if (_byGroup) {
              final g = groups[i];
              return row(
                i,
                'group:$g',
                Text(_groupTitle(g)),
                action: g.isEmpty
                    ? null
                    : TextButton(
                        onPressed: () => context.push(_CategoryGroupRename(widget.kind, g), dialog: true),
                        child: Text(T('改名')),
                      ),
              );
            }
            final line = lines[i];
            if (line is String) {
              return row(
                i,
                'title:$line',
                Text(
                  _groupTitle(line),
                  style: TextStyle(color: theme.muted, fontSize: 15, fontWeight: FontWeight.w700),
                ),
                fixed: true,
              );
            }
            final c = line as LedgerCategory;
            return row(
              i,
              c.id,
              Row(
                spacing: 12,
                children: [
                  IconBadge(c.icon, size: 30),
                  Expanded(child: Text(c.name)),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _CategoryGroupRename extends StatefulWidget {
  const _CategoryGroupRename(this.kind, this.old);
  final CategoryKind kind;
  final String old;

  @override
  State<_CategoryGroupRename> createState() => _CategoryGroupRenameState();
}

class _CategoryGroupRenameState extends State<_CategoryGroupRename> {
  late final _name = TextEditingController(text: widget.old);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: T('改名'),
    onSave: () {
      final store = context.store;
      final ok = store.run((b) => b.renameCategoryGroup(store.activeLedgerId, widget.kind, widget.old, _name.text));
      return ok ? null : store.takeError();
    },
    builder: (_) => [Field(T('新群組名稱'), _name)],
  );
}
