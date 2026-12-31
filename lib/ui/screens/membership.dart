/// 會員權益 and 執行紀錄.
library;

import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_log.dart';
import '../../app/identity.dart';
import '../../app/services.dart';
import '../scope.dart';
import '../widgets/kit.dart';
import '../widgets/report.dart';

class MembershipScreen extends StatelessWidget {
  const MembershipScreen({super.key});

  @override
  Widget build(BuildContext context) => SmbPage(title: T('會員權益'), large: true, children: const [MembershipBody()]);
}

/// Also the last page of the introduction.
class MembershipBody extends StatefulWidget {
  const MembershipBody({super.key});

  @override
  State<MembershipBody> createState() => _MembershipBodyState();
}

class _MembershipBodyState extends State<MembershipBody> {
  var _asked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_asked) return;
    _asked = true;
    final membership = context.services.membership;
    WidgetsBinding.instance.addPostFrameCallback((_) => membership.loadProducts());
  }

  @override
  Widget build(BuildContext context) {
    final membership = context.services.membership;
    final native = context.services.native.available;
    final theme = context.smb;
    // Name, what the free plan gets, what members get.
    final comparison = [
      (T('帳本同步與共同帳本'), T('不可使用'), T('可使用')),
      (T('銀行同步（華南銀行）'), T('不可使用'), T('可使用')),
      (T('電子發票載具同步'), T('不可使用'), T('可使用')),
      (T('多帳本'), T('最多 1 個'), T('無限制')),
      (T('AI 記帳每日次數'), T('每天 5 次'), T('無限制')),
      (T('帳戶數'), T('最多 3 個'), T('無限制')),
      (T('存錢筒數'), T('最多 1 個'), T('無限制')),
      (T('借貸筆數'), T('最多 5 筆'), T('無限制')),
      (T('報銷筆數'), T('最多 5 筆'), T('無限制')),
      (T('請款單'), T('最多 5 張'), T('無限制')),
      (T('訂閱項目'), T('最多 1 個'), T('無限制')),
    ];
    Future<void> open(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (AppIdentity.current.membershipUnlocked) {
      return SmbCard(child: Text(T('這是測試版，無法購買；會員功能全部開放供測試。')));
    }

    return ListenableBuilder(
      listenable: membership,
      builder: (context, _) {
        final plan = membership.plan;
        final monthly = membership.product(MembershipService.monthlyId);
        final lifetime = membership.product(MembershipService.lifetimeId);

        Widget buy(String title, String price, String unit, String note, {required bool filled, required String id}) {
          final color = filled ? theme.onPrimary : theme.primary;
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: filled ? theme.primary : theme.primary.withValues(alpha: 0.08),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: theme.primary, width: 1.5),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: membership.busy ? null : () => membership.buy(id),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: TextStyle(color: color, fontSize: 17, fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 4),
                            Text(note, style: TextStyle(color: color, fontSize: 12.5)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text('$price$unit', style: amountStyle(color, 20, FontWeight.w700)),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SmbCard(
              child: InfoRow(T('目前方案'), switch (plan) {
                Plan.lifetime => T('永久會員'),
                Plan.monthly => T('會員'),
                null => T('免費版'),
              }),
            ),
            const SizedBox(height: 12),
            SmbSection(
              title: T('方案對比（免費版 / 會員）'),
              footer: T('帳戶數含封存帳戶；各項上限（帳本除外）以每本帳本計；借貸與報銷含已結清的。小工具、備份、匯出、預算與分析免費使用。'),
              children: [
                for (final (name, free, member) in comparison)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    child: Row(
                      children: [
                        Expanded(flex: 2, child: Text(name)),
                        Expanded(
                          child: Text(
                            free,
                            textAlign: TextAlign.end,
                            style: TextStyle(color: theme.muted, fontSize: 12.5),
                          ),
                        ),
                        Expanded(
                          child: Text(member, textAlign: TextAlign.end, style: const TextStyle(fontSize: 12.5)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (!native) Text(T('會員購買只在 iPhone 上提供'), style: TextStyle(color: theme.muted)),
            if (native && plan != Plan.lifetime) ...[
              if (monthly != null && plan != Plan.monthly)
                buy(
                  T('1 個月會員'),
                  monthly.price,
                  T('／月'),
                  membership.trialEligible ? T('首次 3 天免費，之後自動續訂') : T('自動續訂，可隨時取消'),
                  filled: false,
                  id: monthly.id,
                ),
              if (lifetime != null) buy(T('永久會員'), lifetime.price, '', T('付一次，永久使用'), filled: true, id: lifetime.id),
              if (membership.products.isEmpty)
                WideButton(T('讀取商店價格'), secondary: true, onPressed: membership.loadProducts),
              Text(
                plan == Plan.monthly ? T('改買永久會員不會停止月訂閱，請另外到「管理訂閱」取消。') : T('月訂閱到期前 24 小時自動續訂，可隨時在 Apple ID 的訂閱項目取消。'),
                style: TextStyle(color: theme.muted, fontSize: 12.5),
              ),
            ],
            const SizedBox(height: 12),
            SmbSection(
              children: [
                if (native) ...[
                  EntryRow(title: T('恢復購買'), onTap: membership.busy ? null : membership.restore),
                  EntryRow(title: T('優惠代碼兌換'), onTap: membership.redeemCode),
                  EntryRow(
                    title: T('管理訂閱'),
                    chevron: true,
                    onTap: () => open('https://apps.apple.com/account/subscriptions'),
                  ),
                ],
                EntryRow(
                  title: T('使用條款'),
                  chevron: true,
                  onTap: () => open('https://www.apple.com/legal/internet-services/itunes/dev/stdeula/'),
                ),
                EntryRow(
                  title: T('隱私權政策'),
                  chevron: true,
                  onTap: () => open('https://github.com/StrawCoding/StrawMoneyBook2/blob/main/PRIVACY.md'),
                ),
              ],
            ),
            if (membership.message != null)
              Padding(padding: const EdgeInsets.only(top: 10), child: Text(membership.message!)),
          ],
        );
      },
    );
  }
}

class LogScreen extends StatefulWidget {
  const LogScreen({super.key});

  @override
  State<LogScreen> createState() => _LogScreenState();
}

class _LogScreenState extends State<LogScreen> {
  // Lines are written newest last; the newest are shown first.
  late var _text = _read();

  String _read() {
    final lines = AppLog.read().split('\n').where((l) => l.isNotEmpty).toList();
    return lines.reversed.take(300).join('\n');
  }

  @override
  Widget build(BuildContext context) => SmbPage(
    title: T('執行紀錄'),
    large: true,
    actions: [
      Builder(
        builder: (context) => IconButton(
          tooltip: T('分享'),
          onPressed: _text.isEmpty ? null : () => shareBytes(context, 'StrawMB-log.txt', utf8.encode(AppLog.read())),
          icon: const Icon(Icons.share),
        ),
      ),
      IconButton(
        tooltip: T('清除'),
        onPressed: () {
          AppLog.clear();
          setState(() => _text = '');
        },
        icon: const Icon(Icons.delete_outline),
      ),
    ],
    children: [
      SelectableText(
        _text.isEmpty ? T('目前沒有紀錄') : _text,
        style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
      ),
    ],
  );
}
