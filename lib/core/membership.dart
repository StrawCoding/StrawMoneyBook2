/// SMB `membership.service.js`: free-tier limits and their messages. Members have no limits.
library;

import 'ledger_book.dart';

enum MembershipFeature {
  ledger(1, '免費版最多可建立 1 個帳本'),
  account(3, '免費版帳戶最多 3 個'),
  savingsJar(1, '免費版存錢罐最多 1 個'),
  loan(5, '免費版借貸最多 5 筆'),
  reimbursement(5, '免費版報銷最多 5 筆'),
  claimSheet(5, '免費版請款單最多 5 張'),
  subscription(1, '免費版訂閱項目最多 1 個'),
  aiBookkeeping(5, '免費版 AI 記帳每日最多 5 次');

  const MembershipFeature(this.freeLimit, this.limitMessage);
  final int freeLimit;
  final String limitMessage;
}

extension Membership on LedgerBook {
  /// How many of the limited things already exist.
  int usage(MembershipFeature feature, String ledgerId) => switch (feature) {
    MembershipFeature.ledger => ledgers.length,
    // Savings jars have their own limit.
    MembershipFeature.account =>
      accounts.where((a) => a.ledgerId == ledgerId && a.deleted != true && !jars.any((j) => j.id == a.id)).length,
    MembershipFeature.savingsJar => jars.where((j) => j.ledgerId == ledgerId).length,
    MembershipFeature.loan => loans.where((v) => v.ledgerId == ledgerId).length,
    MembershipFeature.reimbursement =>
      transactions.where((t) => t.ledgerId == ledgerId && t.isReimbursable == true).length,
    MembershipFeature.claimSheet => claims.where((v) => v.ledgerId == ledgerId).length,
    MembershipFeature.subscription => subscriptions.where((v) => v.ledgerId == ledgerId).length,
    MembershipFeature.aiBookkeeping => 0,
  };

  /// The first free limit that [next] would newly exceed compared with this book.
  /// Data already over a limit (after a membership lapses) stays usable.
  MembershipFeature? exceededLimit(LedgerBook next) {
    for (final feature in MembershipFeature.values) {
      if (feature == MembershipFeature.aiBookkeeping) continue;
      final ids = feature == MembershipFeature.ledger ? const [''] : [for (final l in next.ledgers) l.id];
      for (final id in ids) {
        final after = next.usage(feature, id);
        if (after > feature.freeLimit && after > usage(feature, id)) return feature;
      }
    }
    return null;
  }
}
