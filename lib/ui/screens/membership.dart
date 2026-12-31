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

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            SmbSection(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  child: Row(
                    children: [
                      Expanded(child: Text(T('目前方案'))),
                      Text(switch (plan) {
                        Plan.lifetime => T('永久會員'),
                        Plan.monthly => T('會員'),
                        null => T('免費版'),
                      }, style: TextStyle(color: theme.muted)),
                    ],
                  ),
                ),
              ],
            ),
            SmbSection(
              title: T('方案對比（免費版 / 會員）'),
              children: [
                for (final (name, free, member) in comparison)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    child: Row(
                      spacing: 8,
                      children: [
                        Expanded(child: Text(name)),
                        Text(free, style: TextStyle(color: theme.muted, fontSize: 12)),
                        Text(member, style: const TextStyle(fontSize: 12)),
                      ],
                    ),
                  ),
              ],
            ),
            SmbSection(
              children: [
                Text(
                  T('帳戶數含封存帳戶；各項上限（帳本除外）以每本帳本計；借貸與報銷含已結清的。小工具、備份、匯出、預算與分析免費使用。'),
                  style: TextStyle(color: theme.muted, fontSize: 13),
                ),
              ],
            ),
            if (!native) Text(T('會員購買只在 iPhone 上提供'), style: TextStyle(color: theme.muted)),
            if (native && plan != Plan.lifetime) ...[
              if (monthly != null && plan != Plan.monthly)
                _PlanButton(
                  title: T('1 個月會員'),
                  price: monthly.price,
                  unit: T('／月'),
                  note: membership.trialEligible ? T('首次 3 天免費，之後自動續訂') : T('自動續訂，可隨時取消'),
                  badge: membership.trialEligible ? T('3 天免費') : null,
                  filled: false,
                  onTap: membership.busy ? null : () => membership.buy(monthly.id),
                ),
              if (lifetime != null)
                _PlanButton(
                  title: T('永久會員'),
                  price: lifetime.price,
                  note: T('付一次，永久使用'),
                  badge: T('一次買斷'),
                  filled: true,
                  onTap: membership.busy ? null : () => membership.buy(lifetime.id),
                ),
              if (membership.products.isEmpty)
                Center(
                  child: TextButton(
                    style: TextButton.styleFrom(backgroundColor: theme.primary.withValues(alpha: 0.16)),
                    onPressed: membership.busy ? null : membership.loadProducts,
                    child: Text(T('讀取商店價格')),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  plan == Plan.monthly
                      ? T('改買永久會員不會停止月訂閱，請另外到「管理訂閱」取消。')
                      : T('月訂閱到期前 24 小時自動續訂，可隨時在 Apple ID 的訂閱項目取消。'),
                  style: TextStyle(color: theme.muted, fontSize: 13),
                ),
              ),
            ],
            SmbSection(
              children: [
                if (native) ...[
                  ButtonRow(T('恢復購買'), onPressed: membership.busy ? null : membership.restore),
                  ButtonRow(T('優惠代碼兌換'), onPressed: membership.busy ? null : membership.redeemCode),
                  ButtonRow(T('管理訂閱'), onPressed: () => open('https://apps.apple.com/account/subscriptions')),
                ],
                ButtonRow(
                  T('使用條款'),
                  onPressed: () => open('https://www.apple.com/legal/internet-services/itunes/dev/stdeula/'),
                ),
                ButtonRow(
                  T('隱私權政策'),
                  onPressed: () => open('https://github.com/StrawCoding/StrawMoneyBook2/blob/main/PRIVACY.md'),
                ),
              ],
            ),
            if (membership.message case final message?) SmbSection(children: [Text(message)]),
          ],
        );
      },
    );
  }
}

/// A purchase card: what it is, what it costs, and one clear tap target.
class _PlanButton extends StatelessWidget {
  const _PlanButton({
    required this.title,
    required this.price,
    this.unit = '',
    required this.note,
    this.badge,
    required this.filled,
    required this.onTap,
  });
  final String title, price, unit, note;
  final String? badge;
  final bool filled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = context.smb;
    final color = filled ? theme.onPrimary : theme.primary;
    return Material(
      color: filled ? theme.primary : theme.primary.withValues(alpha: 0.08),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: filled ? BorderSide.none : BorderSide(color: theme.primary, width: 1.5),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 76),
          padding: const EdgeInsets.all(16),
          child: Row(
            spacing: 12,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          title,
                          style: TextStyle(color: color, fontWeight: FontWeight.w600),
                        ),
                        if (badge != null)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: ShapeDecoration(
                              color: color.withValues(alpha: filled ? 0.18 : 0.15),
                              shape: const StadiumBorder(),
                            ),
                            child: Text(
                              badge!,
                              style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700),
                            ),
                          ),
                      ],
                    ),
                    Text(note, style: TextStyle(color: color.withValues(alpha: 0.8), fontSize: 12)),
                  ],
                ),
              ),
              Text.rich(
                TextSpan(
                  text: price,
                  style: TextStyle(color: color, fontSize: 22, fontWeight: FontWeight.w700),
                  children: [
                    if (unit.isNotEmpty)
                      TextSpan(
                        text: ' $unit',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w400),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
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
    actions: [
      Builder(
        builder: (context) => IconButton(
          tooltip: T('分享'),
          onPressed: _text.isEmpty ? null : () => shareBytes(context, 'StrawMB-log.txt', utf8.encode(AppLog.read())),
          icon: const Icon(CupertinoIcons.share),
        ),
      ),
      IconButton(
        tooltip: T('清除'),
        onPressed: () {
          AppLog.clear();
          setState(() => _text = '');
        },
        icon: const Icon(CupertinoIcons.trash),
      ),
    ],
    children: [
      SelectableText(
        _text.isEmpty ? T('目前沒有紀錄') : _text,
        style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
      ),
    ],
  );
}
