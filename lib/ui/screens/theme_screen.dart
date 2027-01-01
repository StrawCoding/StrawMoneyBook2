/// 主題: the six SMB colour schemes, own colours, text size and corner radius.
library;

import 'package:material_ui/material_ui.dart';

import '../scope.dart';
import '../widgets/kit.dart';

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
            void apply(int picked) {
              assign(picked);
              save();
            }

            final picked = await pickColor(context, title, current.toARGB32() & 0xffffff, onChanged: apply);
            if (picked != null) apply(picked);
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
                      SmbSlider(
                        T('卡片圓角'),
                        theme.radius.clamp(0, 28),
                        max: 28,
                        divisions: 14,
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
