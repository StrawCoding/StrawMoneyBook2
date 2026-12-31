/// 主題: the six SMB colour schemes, own colours, text size and corner radius.
library;

import 'package:material_ui/material_ui.dart';

import '../scope.dart';
import '../widgets/kit.dart';

const _swatches = [
  0x121212, 0x242424, 0x0f172a, 0x1e293b, 0x051814, 0x112520, 0xffffff, 0xf3f4f6, 0xfefce8, 0xf0f9ff, //
  0xeeeeee, 0x334155, 0x111827, 0xffc107, 0xf59e0b, 0xef4444, 0xec4899, 0xa855f7, 0x6366f1, 0x38bdf8, //
  0x0ea5e9, 0x14b8a6, 0x66d9a6, 0x22c55e, 0x84cc16,
];

class ThemeScreen extends StatelessWidget {
  const ThemeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.services.settings;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final custom = settings.themeCustom;
        final theme = context.smb;

        void save() => settings.set('theme.custom', custom.encode());

        Widget dot(Color color, {double side = 18}) => Container(
          width: side,
          height: side,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.grey.withValues(alpha: 0.4)),
          ),
        );

        Widget colorRow(String title, Color current, void Function(int) assign) => InkWell(
          onTap: () async {
            final picked = await showDialog<int>(
              context: context,
              builder: (_) => _ColorDialog(title, current.toARGB32() & 0xffffff),
            );
            if (picked == null) return;
            assign(picked);
            save();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Expanded(child: Text(title)),
                dot(current, side: 28),
              ],
            ),
          ),
        );

        return SmbPage(
          title: T('主題'),
          large: true,
          children: [
            SmbSection(
              title: T('預覽'),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                  child: Container(
                    width: double.infinity,
                    color: theme.bg,
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(color: theme.card, borderRadius: BorderRadius.circular(theme.radius)),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 6,
                          children: [
                            Text(T('本月'), style: TextStyle(color: theme.muted, fontSize: 13)),
                            Text('12,345', style: amountStyle(theme.text, 22, FontWeight.w700)),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                              decoration: ShapeDecoration(color: theme.primary, shape: const StadiumBorder()),
                              child: Text(
                                T('快速新增'),
                                style: TextStyle(color: theme.onPrimary, fontWeight: FontWeight.w600),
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
            SmbSection(
              title: T('主題方案'),
              children: [
                for (final t in SmbTheme.all)
                  Semantics(
                    selected: t.id == settings.themeId,
                    child: InkWell(
                      onTap: () {
                        // A new scheme starts from its own colours; text size and corners stay.
                        custom
                          ..primary = null
                          ..bg = null
                          ..card = null
                          ..text = null;
                        settings.set('theme', t.id);
                        save();
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        child: Row(
                          children: [
                            for (final c in [t.bg, t.card, t.primary, t.text])
                              Padding(padding: const EdgeInsets.only(right: 6), child: dot(c)),
                            Expanded(
                              child: Text(L(t.name), style: TextStyle(color: theme.text, fontSize: 17)),
                            ),
                            if (t.id == settings.themeId)
                              Icon(CupertinoIcons.checkmark_alt, size: 20, color: theme.primary),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            SmbSection(
              title: T('自訂顏色'),
              children: [
                colorRow(T('主色'), theme.primary, (v) => custom.primary = v),
                colorRow(T('背景'), theme.bg, (v) => custom.bg = v),
                colorRow(T('卡片'), theme.card, (v) => custom.card = v),
                colorRow(T('文字'), theme.text, (v) => custom.text = v),
              ],
            ),
            SmbSection(
              title: T('字體與版面'),
              children: [
                MenuPicker(
                  T('字體大小'),
                  custom.font ?? 0,
                  [(0, T('跟隨系統')), (1, T('小')), (2, T('標準')), (3, T('大')), (4, T('特大'))],
                  onChanged: (v) {
                    custom.font = v == 0 ? null : v;
                    save();
                  },
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(T('卡片圓角')),
                      Slider(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        value: theme.radius.clamp(0, 28),
                        max: 28,
                        divisions: 14,
                        semanticFormatterCallback: (v) => '${T('卡片圓角')} ${v.round()}',
                        onChanged: (v) {
                          custom.radius = v;
                          save();
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
            ButtonRow(
              T('還原預設主題'),
              destructive: true,
              onPressed: () {
                settings.set('theme', SmbTheme.defaultId);
                settings.set('theme.custom', null);
              },
            ),
          ],
        );
      },
    );
  }
}

/// The system's `ColorPicker`. Pops 0xRRGGBB.
class _ColorDialog extends StatefulWidget {
  const _ColorDialog(this.title, this.value);
  final String title;
  final int value;

  @override
  State<_ColorDialog> createState() => _ColorDialogState();
}

class _ColorDialogState extends State<_ColorDialog> {
  late final _hex = TextEditingController(text: widget.value.toRadixString(16).padLeft(6, '0'));

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = _hex.text.trim().replaceFirst('#', '');
    final typed = RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(text) ? int.parse(text, radix: 16) : null;
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 300,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in _swatches)
                    Semantics(
                      button: true,
                      label: '#${c.toRadixString(16).padLeft(6, '0')}',
                      child: InkWell(
                        onTap: () => Navigator.pop(context, c),
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: Color(0xff000000 | c),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: context.smb.muted.withValues(alpha: 0.5)),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _hex,
                autocorrect: false,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(prefixText: '#', hintText: 'RRGGBB'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(T('取消'))),
        TextButton(onPressed: typed == null ? null : () => Navigator.pop(context, typed), child: Text(T('套用'))),
      ],
    );
  }
}
