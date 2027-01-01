/// 設定.
library;

import 'package:material_ui/material_ui.dart';

import '../../app/identity.dart';
import '../../app/services.dart';
import '../../app/version.dart';
import '../scope.dart';
import '../widgets/kit.dart';
import 'categories.dart';
import 'cloud.dart';
import 'data.dart';
import 'ledgers.dart';
import 'membership.dart';
import 'rules.dart';
import 'theme_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final services = context.services;
    return ListenableBuilder(listenable: services.settings, builder: (context, _) => _content(context, services));
  }

  Widget _content(BuildContext context, Services services) {
    final store = context.store;
    final settings = services.settings;
    final theme = context.smb;

    Widget row(String title, String icon, Widget Function() page) =>
        MenuRow(title, icon, onTap: () => context.push(page()));

    Future<void> refreshReminders() => services.reminders.refresh(services.cardDues(store.book, store.today));

    Future<void> reminder(String key, bool on) async {
      settings.set(key, on);
      if (on && !await services.reminders.requestPermission()) {
        settings.set(key, false);
        if (context.mounted) await alert(context, T('沒有通知權限'), T('請到系統設定允許 StrawMB 傳送通知。'));
        return;
      }
      await refreshReminders();
    }

    final time = TimeOfDay(hour: settings.integer('reminder.hour', 21), minute: settings.integer('reminder.minute'));
    final payDay = store.activePayDay;
    void setPayDay(int? day) => store.run((b) => b.setPayDay(day, store.activeLedgerId, today: store.today));

    return SmbPage(
      title: T('設定'),
      children: [
        SmbSection(
          title: T('帳本與記帳'),
          children: [
            row(T('帳本管理'), 'fa-book', LedgersScreen.new),
            row(T('分類管理'), 'fa-tags', CategoriesScreen.new),
            row(T('附加項目'), 'fa-receipt', AddonsScreen.new),
            row(T('自動分類規則'), 'fa-wand-magic-sparkles', RulesScreen.new),
            row(T('匯率'), 'fa-arrow-right-arrow-left', RatesScreen.new),
          ],
        ),
        SmbSection(
          title: T('資料與備份'),
          children: [
            row(T('資料管理與備份'), 'fa-database', DataScreen.new),
            if (services.native.available) row(T('帳本同步與共享'), 'fa-cloud-arrow-up', CloudSyncScreen.new),
          ],
        ),
        SmbSection(
          title: T('介面與安全'),
          children: [
            MenuPicker(
              T('語言'),
              settings.language,
              [for (final l in AppLanguage.values) (l, l.title)],
              icon: 'fa-language',
              onChanged: (v) => settings.language = v,
            ),
            row(T('主題'), 'fa-palette', ThemeScreen.new),
            SwitchRow(
              T('開啟 App 需驗證'),
              settings.flag('lock.enabled'),
              icon: 'fa-shield-halved',
              onChanged: (on) => settings.set('lock.enabled', on),
            ),
            SwitchRow(
              T('每日記帳提醒'),
              settings.flag('reminder.daily'),
              icon: 'fa-calendar-days',
              onChanged: (on) => reminder('reminder.daily', on),
            ),
            if (settings.flag('reminder.daily'))
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Row(
                  children: [
                    Expanded(child: Text(T('提醒時間'))),
                    DateChip(
                      time.format(context),
                      onTap: (chip) async {
                        void apply(TimeOfDay picked) {
                          settings.set('reminder.hour', picked.hour);
                          settings.set('reminder.minute', picked.minute);
                        }

                        final picked = await pickTime(chip, time, onChanged: apply);
                        if (picked == null) return;
                        apply(picked);
                        await refreshReminders();
                      },
                    ),
                  ],
                ),
              ),
            SwitchRow(
              T('信用卡繳款提醒'),
              settings.flag('reminder.card'),
              icon: 'fa-credit-card',
              onChanged: (on) => reminder('reminder.card', on),
            ),
          ],
        ),
        SmbSection(
          title: T('預算期間'),
          footer: T('關閉時以曆月計算。開啟後，期間從發薪日（含）起算，到下次發薪日前一天為止；29 到 31 日在短月會落在月底。'),
          children: [
            SwitchRow(
              T('依發薪日劃分期間'),
              payDay != null,
              icon: 'fa-sliders',
              onChanged: (on) => setPayDay(on ? (payDay ?? 1) : null),
            ),
            if (payDay != null) StepperRow(T('發薪日：每月 {0} 日', [payDay]), payDay, min: 1, max: 31, onChanged: setPayDay),
          ],
        ),
        SmbSection(
          title: T('會員與關於'),
          footer: T('圖示：Font Awesome Free by Fonticons, Inc.（CC BY 4.0）。'),
          children: [
            row(T('會員權益'), 'fa-money-check-dollar', MembershipScreen.new),
            row(T('執行紀錄'), 'fa-receipt', LogScreen.new),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Expanded(child: FaLabel(T('版本資訊'), 'fa-circle-info')),
                  Text(
                    AppIdentity.current.test ? '$appVersion ${T('測試版')}' : appVersion,
                    style: TextStyle(color: theme.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}
