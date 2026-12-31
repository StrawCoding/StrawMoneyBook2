/// 帳本同步與共享（會員功能，同 SMB）.
library;

import 'package:material_ui/material_ui.dart';

import '../scope.dart';
import '../widgets/kit.dart';
import 'membership.dart';

class CloudSyncScreen extends StatelessWidget {
  const CloudSyncScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final services = context.services;
    final store = context.store;
    final theme = context.smb;
    final cloud = services.cloud;
    return ListenableBuilder(
      listenable: Listenable.merge([cloud, services.membership]),
      builder: (context, _) {
        final member = services.membership.isMember;
        final busy = cloud.busy;
        return SmbPage(
          title: T('帳本同步與共享'),
          large: true,
          form: true,
          children: [
            if (!services.native.available)
              Text(T('這個功能只在 iPhone 上提供'))
            else if (!member) ...[
              SmbSection(
                children: [
                  Text(T('帳本同步與共同帳本是會員功能。')),
                  LinkRow(onTap: () => context.push(const MembershipScreen()), child: Text(T('會員權益'))),
                ],
              ),
              // Membership lapsed: what was turned on can still be turned off.
              if (store.book.ledgers.any((l) => cloud.entries[l.id] != null))
                SmbSection(
                  title: T('停止同步與分享'),
                  children: [
                    for (final ledger in store.book.ledgers)
                      if (cloud.entries[ledger.id] case final entry?)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 8,
                            children: [
                              Text(ledger.name),
                              if (entry.enabled)
                                TextLink(
                                  T('關閉同步'),
                                  onTap: busy ? null : () => cloud.setEnabled(store, ledger.id, false),
                                ),
                              if (!entry.shared)
                                TextLink(
                                  T('停止分享'),
                                  color: theme.danger,
                                  onTap: busy
                                      ? null
                                      : () async {
                                          final yes = await confirm(context, T('確定嗎？'), action: T('停止分享'));
                                          if (yes) await cloud.stopSharing(ledger.id);
                                        },
                                ),
                            ],
                          ),
                        ),
                  ],
                ),
            ] else ...[
              SmbSection(
                footer: T('開啟後用你的 iCloud 在裝置間同步。分享出去的帳本，成員也需要是會員。刪除自己的同步帳本會一併刪除雲端資料；還原備份後同步會自動關閉。'),
                children: [
                  for (final ledger in store.book.ledgers)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SwitchRow(
                          ledger.name,
                          cloud.isEnabled(ledger.id),
                          detail: cloud.entries[ledger.id]?.shared == true ? T('別人分享給你的帳本') : null,
                          onChanged: busy ? null : (on) => cloud.setEnabled(store, ledger.id, on),
                        ),
                        if (cloud.isEnabled(ledger.id) && cloud.entries[ledger.id]?.shared != true)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 11),
                            child: TextLink(
                              T('分享／管理成員'),
                              size: 13,
                              onTap: busy ? null : () => cloud.share(store, ledger.id, ledger.name),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
              SmbSection(
                children: [
                  ButtonRow(T('立即同步（含找回其他裝置的帳本）'), onPressed: busy ? null : () => cloud.sync(store, discover: true)),
                ],
              ),
            ],
            if (busy) const ProgressRow(),
            if (cloud.message != null) Text(cloud.message!),
          ],
        );
      },
    );
  }
}
