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
    void add() => context.push(CategoryForm(kind: _kind), dialog: true);

    Widget row(LedgerCategory c) => EntryRow(
      icon: c.icon ?? 'fa-tag',
      title: c.name,
      chevron: true,
      onTap: () => context.push(CategoryForm(category: c, kind: c.kind), dialog: true),
    );

    return SmbPage(
      title: T('分類管理'),
      actions: [IconButton(tooltip: T('新增分類'), onPressed: add, icon: const Icon(Icons.add))],
      children: [
        Segments(
          [(CategoryKind.expense, T('支出')), (CategoryKind.income, T('收入'))],
          _kind,
          onChanged: (v) => setState(() => _kind = v),
        ),
        SmbSection(
          children: [
            EntryRow(
              leading: const Fa('fa-arrow-right-arrow-left', size: 16),
              title: T('排序與群組'),
              chevron: true,
              onTap: () => context.push(CategoryOrderScreen(_kind)),
            ),
          ],
        ),
        if (groups.isEmpty) EmptyState(T('還沒有分類'), action: T('新增分類'), onAction: add),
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
      if (icon == null) return await alert(context, T('無法讀取這個圖片'));
      setState(() => _profile.icon = icon);
    } catch (_) {
      if (mounted) await alert(context, T('無法讀取這個圖片'));
    }
  }

  Future<void> _delete(LedgerCategory category) async {
    final store = context.store;
    final navigator = Navigator.of(context);
    final records = store.book.categoryHasRecords(category.id);
    final removable = store.book.removableCategoryEntries(category.id, store.today).length;
    bool? removing = false;
    if (!records) {
      if (!await confirm(context, T('刪除「{0}」？', [category.name]), action: T('刪除分類'))) return;
    } else {
      removing = await showDialog<bool>(
        context: context,
        builder: (dialog) => SimpleDialog(
          title: Text(T('刪除「{0}」？', [category.name])),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              child: Text(T('可刪除的紀錄 {0} 筆，刪除資料會改變帳戶餘額。保留的資料之後可在「備份與匯入 → 進階管理」刪除。刪除後無法復原。', [removable])),
            ),
            SimpleDialogOption(onPressed: () => Navigator.pop(dialog, false), child: Text(T('刪除分類，保留資料'))),
            if (removable > 0)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialog, true),
                child: Text(T('刪除分類和資料'), style: TextStyle(color: context.smb.danger)),
              ),
            SimpleDialogOption(onPressed: () => Navigator.pop(dialog), child: Text(T('取消'))),
          ],
        ),
      );
    }
    if (removing == null || !mounted) return;
    if (store.run((b) => b.deleteCategory(category.id, removingData: removing!, today: store.today))) {
      navigator.pop();
    } else {
      await alert(context, T('錯誤'), store.takeError());
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final theme = context.smb;
    final category = widget.category;
    final groups = {
      for (final c in [...store.categories(_profile.kind), ...store.archivedCategories(_profile.kind)]) ?c.group,
      if (!_newGroup && _profile.group.isNotEmpty) _profile.group,
    };
    const addGroup = '\u0000new';
    return FormPage(
      title: category == null ? T('新增分類') : T('分類詳情'),
      onSave: _save,
      builder: (context) => [
        if (category == null)
          Segments(
            [(CategoryKind.expense, T('支出')), (CategoryKind.income, T('收入'))],
            _profile.kind,
            onChanged: (v) => setState(() {
              _profile.kind = v;
              _profile.group = '';
            }),
          ),
        Field(T('名稱'), _name),
        SmbSection(
          children: [
            PickerRow(
              T('群組'),
              _newGroup ? addGroup : _profile.group,
              [
                PickGroup(T('群組'), [for (final g in groups) PickOption(g, g), PickOption(addGroup, T('新增群組…'))]),
              ],
              emptyLabel: T('未分組'),
              onChanged: (v) => setState(() {
                _newGroup = v == addGroup;
                _profile.group = _newGroup ? '' : v;
              }),
            ),
          ],
        ),
        if (_newGroup) Field(T('新群組名稱'), _group),
        SmbSection(
          title: T('圖示'),
          children: [
            EntryRow(
              leading: IconBadge(_profile.icon ?? 'fa-tag'),
              title: T('選擇圖示'),
              chevron: true,
              onTap: () async {
                final picked = await context.push<String>(const IconPickerScreen());
                if (picked != null) setState(() => _profile.icon = picked);
              },
            ),
            EntryRow(
              leading: const Icon(Icons.photo_library_outlined),
              title: T('從照片匯入圖示'),
              onTap: () => _import(
                () async => (await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 600))?.readAsBytes(),
              ),
            ),
            EntryRow(
              leading: const Icon(Icons.folder_open),
              title: T('從檔案匯入圖示'),
              onTap: () => _import(() async => (await FilePicker.pickFile(type: FileType.image))?.readAsBytes()),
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
        if (category != null) ...[
          WideButton(
            category.archived == true ? T('恢復分類') : T('封存分類'),
            secondary: true,
            onPressed: () {
              final ok = store.run((b) => b.setCategoryArchived(category.archived != true, category.id));
              if (ok) Navigator.pop(context);
            },
          ),
          Text(T('封存的分類不再出現在選單，舊紀錄保留。'), style: TextStyle(color: theme.muted, fontSize: 12)),
          WideButton(T('刪除分類'), destructive: true, onPressed: () => _delete(category)),
        ],
      ],
    );
  }
}

class IconPickerScreen extends StatelessWidget {
  const IconPickerScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(T('選擇圖示'))),
    body: SafeArea(
      child: GridView.builder(
        padding: const EdgeInsets.all(16),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 60),
        itemCount: faPicker.length,
        itemBuilder: (context, i) => Semantics(
          button: true,
          label: faPicker[i].substring(3),
          child: InkResponse(
            onTap: () => Navigator.pop(context, faPicker[i]),
            child: Center(child: Fa(faPicker[i], size: 24, color: context.smb.primary)),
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

    return Scaffold(
      appBar: AppBar(title: Text(T('排序與群組'))),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Segments(
                [(false, T('分類')), (true, T('群組'))],
                _byGroup,
                onChanged: (v) => setState(() => _byGroup = v),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                _byGroup ? T('拖曳右側把手調整群組順序。') : T('拖曳右側把手調整順序；拖到另一個群組標題下方即換群組。'),
                style: TextStyle(color: theme.muted, fontSize: 12.5),
              ),
            ),
            Expanded(
              child: ReorderableListView.builder(
                padding: const EdgeInsets.all(12),
                buildDefaultDragHandles: false,
                onReorderItem: _byGroup ? moveGroup : moveLine,
                itemCount: _byGroup ? groups.length : lines.length,
                itemBuilder: (context, i) {
                  final handle = ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle));
                  if (_byGroup) {
                    final g = groups[i];
                    return ListTile(
                      key: ValueKey('group:$g'),
                      title: Text(_groupTitle(g)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (g.isNotEmpty)
                            TextButton(
                              onPressed: () async {
                                final to = await askText(context, T('改名'), initial: g);
                                if (to != null && to != g) {
                                  store.run((b) => b.renameCategoryGroup(store.activeLedgerId, widget.kind, g, to));
                                }
                              },
                              child: Text(T('改名')),
                            ),
                          handle,
                        ],
                      ),
                    );
                  }
                  final line = lines[i];
                  if (line is String) {
                    return ListTile(
                      key: ValueKey('title:$line'),
                      dense: true,
                      title: Text(
                        _groupTitle(line),
                        style: TextStyle(color: theme.muted, fontWeight: FontWeight.w700),
                      ),
                    );
                  }
                  final c = line as LedgerCategory;
                  return ListTile(
                    key: ValueKey(c.id),
                    leading: IconBadge(c.icon ?? 'fa-tag', size: 32),
                    title: Text(c.name),
                    trailing: handle,
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
