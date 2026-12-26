import Foundation

// The parts of an SMB JSON backup beyond accounts, categories and transactions.
// The cash rows are already imported as transactions, so records here never post money again.

/// Rows of one SMB ledger.
struct SMBTables {
    let tables: [String: Any]
    let timeZone: TimeZone

    func rows(_ name: String) -> [[String: Any]] {
        ((tables[name] as? [[String: Any]]) ?? []).filter { !($0["deleted_at"] is String) }
    }
    func text(_ row: [String: Any], _ key: String) -> String { row[key] as? String ?? "" }
    func int(_ row: [String: Any], _ key: String) -> Int64? { (row[key] as? NSNumber)?.int64Value }
    func number(_ row: [String: Any], _ key: String) -> Double? { (row[key] as? NSNumber)?.doubleValue }

    /// Date-only values are kept as written; timestamps become local days.
    func day(_ row: [String: Any], _ key: String) -> String? {
        let value = text(row, key)
        if value.count == 10, CivilDate(dayKey: value) != nil { return value }
        return LedgerBook.localDayTime(value, timeZone: timeZone).0
    }

    func setting(_ key: String) -> Any? {
        guard let row = rows("app_settings").first(where: { text($0, "key") == key }),
              let data = text(row, "value_json").data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)
    }
}

/// New ids for SMB rows, chosen before the transactions are imported so that each
/// cash row gets the id that editing or deleting its record expects.
struct SMBLinks {
    var loans: [String: String] = [:]
    var loanPayments: [String: String] = [:]
    var trades: [String: String] = [:]
    var claims: [String: String] = [:]
    var advances: [String: String] = [:]
    var claimPayments: [String: String] = [:]
    /// SMB transaction id → id to use here.
    var transactions: [String: String] = [:]

    init(_ smb: SMBTables) {
        for row in smb.rows("loans") { loans[smb.text(row, "id")] = UUID().uuidString }
        var paymentTransactions = Set<String>()
        for row in smb.rows("loan_payments") {
            let id = UUID().uuidString
            loanPayments[smb.text(row, "id")] = id
            for (column, prefix) in [("generated_tx_id", "pay-"), ("generated_interest_tx_id", "int-")] {
                let old = smb.text(row, column)
                guard !old.isEmpty else { continue }
                transactions[old] = prefix + id
                paymentTransactions.insert(old)
            }
        }
        for row in smb.rows("transactions") {
            guard smb.text(row, "origin_type") == "loan_payment",
                  let loan = loans[smb.text(row, "external_ref_id")],
                  !paymentTransactions.contains(smb.text(row, "id")),
                  !transactions.values.contains("loan-\(loan)") else { continue }
            transactions[smb.text(row, "id")] = "loan-\(loan)"
        }
        for row in smb.rows("security_transactions") {
            let id = UUID().uuidString
            trades[smb.text(row, "id")] = id
            for (column, prefix) in [("cash_principal_tx_id", "trade-"), ("cash_pnl_tx_id", "pnl-")] {
                let old = smb.text(row, column)
                if !old.isEmpty { transactions[old] = prefix + id }
            }
        }
        for row in smb.rows("reimbursement_advances") {
            let id = UUID().uuidString
            advances[smb.text(row, "id")] = id
            let old = smb.text(row, "source_tx_id")
            if !old.isEmpty { transactions[old] = "adv-\(id)" }
        }
        for row in smb.rows("reimbursements") { claims[smb.text(row, "id")] = UUID().uuidString }
        for row in smb.rows("reimbursement_payments") {
            guard let claim = claims[smb.text(row, "reimbursement_id")] else { continue }
            let id = UUID().uuidString
            claimPayments[smb.text(row, "id")] = id
            let old = smb.text(row, "generated_tx_id")
            // With no cash, SMB points this at an advance or repayment entry, which keeps its own id.
            if !old.isEmpty, transactions[old] == nil { transactions[old] = "claim-\(claim)-\(id)" }
        }
        for row in smb.rows("reimbursements") {
            let old = smb.text(row, "paid_tx_id")
            if !old.isEmpty, transactions[old] == nil, let claim = claims[smb.text(row, "id")] {
                transactions[old] = "claim-\(claim)"
            }
        }
    }
}

extension LedgerBook {
    mutating func importSMBExtras(_ smb: SMBTables, links: SMBLinks, ledgerRow: [String: Any], ledgerId: String,
                                  accounts accountIds: [String: String], categories categoryIds: [String: String],
                                  categoryGroups: [String: String], transactionIds: [String: String],
                                  report: inout ImportReport) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = smb.timeZone
        let now = calendar.dateComponents([.year, .month, .day], from: Date())
        let today = String(format: "%04d-%02d-%02d", now.year ?? 1970, now.month ?? 1, now.day ?? 1)

        if smb.text(ledgerRow, "budget_period_mode") == "pay_cycle", let day = smb.int(ledgerRow, "budget_pay_day") {
            try? setPayDay(Int(day), ledgerId: ledgerId)
        }

        // Loans
        let people = Dictionary(smb.rows("counterparties").map { (smb.text($0, "id"), smb.text($0, "name")) },
                                uniquingKeysWith: { a, _ in a })
        let payments = Dictionary(grouping: smb.rows("loan_payments"), by: { smb.text($0, "loan_id") })
        for row in smb.rows("loans") {
            let old = smb.text(row, "id")
            guard let id = links.loans[old], let principal = smb.int(row, "principal_minor"), principal > 0,
                  let day = smb.day(row, "start_date") else { report.skipped += 1; continue }
            let paid: [LoanPayment] = (payments[old] ?? []).compactMap { p in
                guard let paymentId = links.loanPayments[smb.text(p, "id")], let paidDay = smb.day(p, "paid_at") else { return nil }
                let interest = abs(smb.int(p, "interest_component_minor") ?? 0)
                let principalPart = smb.int(p, "principal_component_minor").map { abs($0) }
                    ?? max(0, abs(smb.int(p, "amount_minor") ?? 0) - interest)
                return LoanPayment(id: paymentId, dayKey: paidDay, accountId: accountIds[smb.text(p, "account_id")] ?? "",
                                   principalMinor: principalPart, interestMinor: interest)
            }.sorted { $0.dayKey < $1.dayKey }
            // The booking account is the one on the imported opening row.
            let account = transactions.first { $0.id == "loan-\(id)" }?.accountId ?? paid.first?.accountId
                ?? accounts.first { $0.ledgerId == ledgerId }?.id ?? ""
            let rule = (smb.text(row, "interest_rule_json").data(using: .utf8))
                .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let interest = (rule?["presetInterestMinor"] as? NSNumber)?.int64Value ?? 0
            var loan = Loan(id: id, ledgerId: ledgerId, counterparty: people[smb.text(row, "counterparty_id")] ?? "未命名",
                            isLend: smb.text(row, "direction") == "lend", principalMinor: principal, dayKey: day,
                            accountId: account, note: smb.text(row, "note"), payments: paid,
                            presetInterestMinor: interest > 0 ? interest : nil, dueDay: smb.day(row, "due_date"))
            if smb.text(row, "status") == "settled", loan.remainingMinor > 0 { loan.closed = true }
            if smb.text(row, "status") == "void" { loan.voided = true }
            loans = (loans ?? []) + [loan]
            report.loans += 1
        }

        // Securities
        let trades = Dictionary(grouping: smb.rows("security_transactions"), by: { smb.text($0, "security_id") })
        for row in smb.rows("securities") {
            let settlement = accountIds[smb.text(row, "settlement_account_id")]
            let list: [SecurityTrade] = (trades[smb.text(row, "id")] ?? []).compactMap { t in
                guard let id = links.trades[smb.text(t, "id")], let day = smb.day(t, "occurred_at") else { return nil }
                return SecurityTrade(
                    id: id, dayKey: day, isBuy: smb.text(t, "type") == "buy", quantity: smb.number(t, "quantity") ?? 0,
                    priceMajor: (smb.number(t, "price_minor") ?? 0) / 100, feeMinor: smb.int(t, "fee_minor") ?? 0,
                    accountId: accountIds[smb.text(t, "cash_account_id")] ?? settlement ?? "",
                    isFunds: smb.text(t, "record_mode") == "funds",
                    principalMinor: smb.int(t, "principal_minor"), proceedsMinor: smb.int(t, "proceeds_minor"),
                    settleDay: smb.day(t, "settle_at"),
                    statusRaw: TradeStatus(rawValue: smb.text(t, "settlement_status"))?.rawValue,
                    sourceBuyId: links.trades[smb.text(t, "source_buy_tx_id")])
            }.sorted { $0.dayKey < $1.dayKey }
            let price = smb.number(row, "manual_price_minor").flatMap { $0 > 0 ? $0 / 100 : nil }
            var holding = Holding(id: UUID().uuidString, ledgerId: ledgerId, symbol: smb.text(row, "symbol"),
                                  name: smb.text(row, "name"), priceMajor: price,
                                  priceDay: smb.day(row, "manual_price_at"), trades: list)
            holding.assetClass = smb.text(row, "asset_class").isEmpty ? nil : smb.text(row, "asset_class")
            holding.includeInAssets = smb.int(row, "include_in_assets").map { $0 != 0 }
            holding.settlementAccountId = settlement
            holdings = (holdings ?? []) + [holding]
            report.holdings += 1
        }

        // Budgets
        var groupMembers: [String: [String]] = [:]
        for row in smb.rows("categories") {
            if let id = categoryIds[smb.text(row, "id")] { groupMembers[smb.text(row, "group_id"), default: []].append(id) }
        }
        func saveRule(_ row: [String: Any], prefix: String, period: String, scope: BudgetSaveRule.Scope, ref: String) {
            guard smb.int(row, prefix + "enabled") == 1,
                  let source = accountIds[smb.text(row, prefix + "source_account_id")],
                  let target = accountIds[smb.text(row, prefix + "target_account_id")] else { return }
            // History is already in the balances, so only periods from today on are settled.
            budgetSaveRules = (budgetSaveRules ?? []) + [BudgetSaveRule(
                ledgerId: ledgerId, periodKey: period, scope: scope, refId: ref,
                sourceAccountId: source, targetAccountId: target, fromDay: today)]
        }
        if (smb.setting("securities.unrealized_mode") as? String) == "cost"
            || ((smb.setting("securities.unrealized_mode") as? [String: Any])?["mode"] as? String) == "cost" {
            securitiesCostMode = true
        }
        if (smb.setting("budget_save_preferences") as? [String: Any])?["retroactiveMode"] as? String == "delta" {
            budgetSaveFollowsChanges = true
        }
        var periods: [String: String] = [:]
        for row in smb.rows("budgets") {
            let key = smb.text(row, "period_key")
            let period = key.isEmpty ? smb.text(row, "month_key") : key
            periods[smb.text(row, "id")] = period
            saveRule(row, prefix: "budget_save_total_", period: period, scope: .total, ref: "")
        }
        var containerMembers: [String: [String]] = [:]
        var containerChildren: [String: [(PoolChild, [String: Any])]] = [:]
        for row in smb.rows("budget_items") {
            guard let period = periods[smb.text(row, "budget_id")], let amount = smb.int(row, "amount_minor") else { continue }
            let isGroup = smb.text(row, "scope_type") == "group"
            let members = isGroup ? (groupMembers[smb.text(row, "category_group_id")] ?? [])
                : [categoryIds[smb.text(row, "category_id")]].compactMap { $0 }
            guard !members.isEmpty else { report.skipped += 1; continue }
            let container = smb.text(row, "budget_container_id")
            let daily = smb.text(row, "amount_mode") == "daily_average"
            let values = smb.text(row, "day_rule_values_json").data(using: .utf8)
                .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [NSNumber] }?.map(\.intValue) ?? []
            if !container.isEmpty {
                containerMembers[container, default: []] += members
                if !isGroup && amount > 0 {
                    containerChildren[container, default: []].append((PoolChild(
                        categoryId: members[0], amountMinor: amount, isDaily: daily,
                        ruleUnit: DayRuleUnit(rawValue: smb.text(row, "day_rule_unit")), ruleValues: values), row))
                }
                continue
            }
            if isGroup {
                // One amount shared by the whole group.
                let pool = BudgetPool(
                    ledgerId: ledgerId, periodKey: period,
                    name: categoryGroups[smb.text(row, "category_group_id")] ?? "群組預算",
                    amountMinor: amount, isDaily: daily, categoryIds: members)
                budgetPools = (budgetPools ?? []) + [pool]
                saveRule(row, prefix: "budget_save_", period: period, scope: .pool, ref: pool.id)
            } else {
                let item = BudgetItem(
                    ledgerId: ledgerId, periodKey: period, categoryId: members[0], amountMinor: amount, isDaily: daily,
                    ruleUnit: DayRuleUnit(rawValue: smb.text(row, "day_rule_unit")), ruleValues: values)
                budgetItems = (budgetItems ?? []) + [item]
                saveRule(row, prefix: "budget_save_", period: period, scope: .item, ref: item.id)
            }
            report.budgets += 1
        }
        for row in smb.rows("budget_containers") {
            guard let period = periods[smb.text(row, "budget_id")],
                  let members = containerMembers[smb.text(row, "id")] else { continue }
            var pool = BudgetPool(
                ledgerId: ledgerId, periodKey: period, name: smb.text(row, "name"),
                amountMinor: smb.int(row, "amount_minor") ?? 0,
                isDaily: ["daily", "daily_average"].contains(smb.text(row, "period_mode")), categoryIds: members)
            let children = containerChildren[smb.text(row, "id")] ?? []
            pool.children = children.isEmpty ? nil : children.map(\.0)
            pool.rolls = smb.text(row, "surplus_mode") == "roll" ? nil : smb.int(row, "budget_save_enabled") == 1 ? false : nil
            budgetPools = (budgetPools ?? []) + [pool]
            for (child, source) in children {
                saveRule(source, prefix: "budget_save_", period: period, scope: .item, ref: "\(pool.id)/\(child.categoryId)")
            }
            if smb.text(row, "surplus_mode") != "roll" {
                saveRule(row, prefix: "budget_save_", period: period, scope: .pool, ref: pool.id)
            }
            report.budgets += 1
        }

        // Savings jars. Past auto-saves are already in the transactions.
        for row in smb.rows("savings_jars") {
            guard let accountId = accountIds[smb.text(row, "account_id")] else { continue }
            let source = accountIds[smb.text(row, "auto_save_source_account_id")]
            let amount = smb.int(row, "auto_save_amount_minor").flatMap { $0 > 0 ? $0 : nil }
            var rule: Recurrence?
            if source != nil, amount != nil, let start = smb.day(row, "auto_save_start_date") {
                rule = Recurrence(startDay: start, intervalValue: Int(smb.int(row, "auto_save_interval_value") ?? 1),
                                  unit: smb.text(row, "auto_save_interval_unit").isEmpty ? "month"
                                      : smb.text(row, "auto_save_interval_unit"),
                                  chargeDay: smb.int(row, "auto_save_charge_day").map(Int.init),
                                  paused: smb.int(row, "auto_save_paused") == 1, doneThrough: today)
            }
            jars = (jars ?? []) + [SavingsJar(
                id: accountId, ledgerId: ledgerId,
                targetMinor: smb.int(row, "target_amount_minor").flatMap { $0 > 0 ? $0 : nil },
                autoSourceAccountId: rule == nil ? nil : source, autoAmountMinor: rule == nil ? nil : amount, autoRule: rule)]
            report.jars += 1
        }

        // Subscriptions
        // Same fallbacks as SMB `normalizeItem`, so items saved by older versions survive.
        var stored = smb.setting("subscription_tracker.items")
        if let text = stored as? String { stored = text.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) } }
        for item in (stored as? [[String: Any]]) ?? [] {
            func string(_ key: String) -> String { smb.text(item, key).trimmingCharacters(in: .whitespacesAndNewlines) }
            func value(_ key: String) -> Double? {
                (item[key] as? NSNumber)?.doubleValue ?? Double(string(key))
            }
            let name = string("name")
            guard !name.isEmpty, !string("accountId").isEmpty else { report.skipped += 1; continue }
            let start = ["startDate", "lastPaidAt", "nextDueAt", "createdAt"]
                .lazy.compactMap { smb.day(item, $0) }.first ?? today
            let paused = (item["paused"] as? NSNumber)?.boolValue
                ?? ["1", "true", "yes", "on"].contains(string("paused").lowercased())
            let charge = value("chargeDay").flatMap { (1...31).contains(Int($0)) ? Int($0) : nil }
            let rule = Recurrence(startDay: start, intervalValue: max(1, Int(min(value("intervalValue") ?? 1, 1000))),
                                  unit: SubscriptionUnit(raw: string("intervalUnit")).rawValue,
                                  chargeDay: charge ?? CivilDate(dayKey: start)?.day, paused: paused, doneThrough: today)
            // A removed account keeps the item (SMB still lists it); it charges again once an account is chosen.
            subscriptions = (subscriptions ?? []) + [Subscription(
                ledgerId: ledgerId, name: name,
                amountMinor: MinorAmount(max(0, min(value("amountMinor") ?? 0, Double(Self.maxAmountMinor))).rounded()),
                accountId: accountIds[string("accountId")] ?? "",
                categoryId: categoryIds[string("categoryId")] ?? "", note: string("note"), rule: rule)]
            report.subscriptions += 1
        }

        // Add-on names and auto-fill rules
        for item in (smb.setting("transaction.addon_templates") as? [[String: Any]]) ?? [] {
            let name = smb.text(item, "label")
            guard !name.isEmpty, !(addons ?? []).contains(where: { $0.ledgerId == ledgerId && $0.name == name })
            else { continue }
            addons = (addons ?? []) + [AddonTemplate(
                id: UUID().uuidString, ledgerId: ledgerId, name: name, amountMinor: 0,
                isMinus: smb.text(item, "defaultDirection") == "minus")]
        }
        for item in (smb.setting("ai_bookkeeping.auto_fill_rules") as? [[String: Any]]) ?? [] {
            let keyword = smb.text(item, "keyword")
            guard !keyword.isEmpty else { continue }
            func minor(_ value: Any?) -> MinorAmount? {
                guard let major = (value as? NSNumber)?.doubleValue ?? (value as? String).flatMap(Double.init),
                      major > 0, major * 100 <= Double(Self.maxAmountMinor) else { return nil }
                return MinorAmount((major * 100).rounded())
            }
            let ruleAddons: [RuleAddon] = ((item["addonItems"] as? [[String: Any]]) ?? []).compactMap { row in
                let name = smb.text(row, "label")
                guard !name.isEmpty, let amount = minor(row["deltaMajor"] ?? row["amountMajor"]) else { return nil }
                let isMinus = (addons ?? []).first { $0.ledgerId == ledgerId && $0.name == name }?.isMinus ?? false
                return RuleAddon(name: name, amountMinor: amount, isMinus: isMinus)
            }
            let type = TransactionKind(rawValue: smb.text(item, "type")) ?? .expense
            let note = smb.text(item, "note")
            autoRules = (autoRules ?? []) + [AutoRule(
                ledgerId: ledgerId, keyword: keyword,
                categoryId: type == .transfer ? "" : categoryIds[smb.text(item, "categoryId")] ?? "",
                accountId: accountIds[smb.text(item, "accountId")], type: type,
                peerAccountId: accountIds[smb.text(item, "peerAccountId")], amountMinor: minor(item["amountMajor"]),
                note: note.isEmpty ? nil : note,
                reimbursable: (item["isReimbursable"] as? NSNumber)?.boolValue,
                addons: ruleAddons.isEmpty ? nil : ruleAddons)]
        }

        // Advances
        for row in smb.rows("reimbursement_advances") {
            guard let id = links.advances[smb.text(row, "id")], let account = accountIds[smb.text(row, "account_id")],
                  let amount = smb.int(row, "amount_minor"), amount > 0,
                  let day = smb.day(row, "received_at") else { report.skipped += 1; continue }
            advances = (advances ?? []) + [Advance(
                id: id, ledgerId: ledgerId, accountId: account, amountMinor: amount,
                usedMinor: min(amount, max(0, smb.int(row, "used_minor") ?? 0)), dayKey: day, note: smb.text(row, "note"),
                returnMinor: smb.int(row, "return_amount_minor").flatMap { $0 > 0 ? $0 : nil })]
        }

        // Claim sheets
        let items = Dictionary(grouping: smb.rows("reimbursement_items"), by: { smb.text($0, "reimbursement_id") })
        let claimPayments = Dictionary(grouping: smb.rows("reimbursement_payments"), by: { smb.text($0, "reimbursement_id") })
        // Imported lent-loan items point at the loan's own transaction.
        var loanOfTransaction: [String: String] = [:]
        for tx in smb.rows("transactions") where smb.text(tx, "origin_type") == "loan_payment" {
            if let loan = links.loans[smb.text(tx, "external_ref_id")] { loanOfTransaction[smb.text(tx, "id")] = loan }
        }
        // What receiving a claim did besides the cash, so reopening it can undo all of it.
        let usages = Dictionary(grouping: smb.rows("reimbursement_advance_usages"), by: { smb.text($0, "expense_tx_id") })
        let sources = Dictionary(smb.rows("transactions").map { (smb.text($0, "id"), $0) }, uniquingKeysWith: { a, _ in a })
        for row in smb.rows("reimbursements") {
            let old = smb.text(row, "id")
            guard let id = links.claims[old] else { continue }
            let status = smb.text(row, "status")
            var ids: [String] = []
            var lines: [ClaimLine] = []
            var amounts: [String: MinorAmount] = [:]
            var order: [String] = []
            let created = (items[old] ?? []).enumerated()
                .sorted { (smb.text($0.element, "created_at"), $0.offset) < (smb.text($1.element, "created_at"), $1.offset) }
                .map(\.element)
            for item in created {
                let amount = smb.int(item, "amount_minor") ?? 0
                let source = smb.text(item, "source_type")
                let isIncome = smb.text(item, "entry_type") == "income"
                let linked = smb.text(item, "transaction_id")
                if source != "advance", !isIncome, let tx = transactionIds[linked] {
                    ids.append(tx)
                    order.append(tx)
                    // Draft sheets follow the expense unless the amount was typed by hand.
                    if amount > 0, status != "draft" || smb.int(item, "amount_manual_override") == 1 { amounts[tx] = amount }
                } else if amount > 0 {
                    let title = smb.text(item, "description")
                    let loan = isIncome ? loanOfTransaction[linked] : nil
                    lines.append(ClaimLine(
                        title: title.isEmpty ? (source == "advance" ? "代收項目" : isIncome ? "收入項目" : "支出項目") : title,
                        amountMinor: amount, loanId: loan, isAdvance: source == "advance" ? true : nil,
                        isIncome: isIncome && source != "advance" ? true : nil,
                        categoryId: categoryIds[smb.text(item, "category_id")], dayKey: smb.day(item, "occurred_at")))
                    order.append(lines[lines.count - 1].id)
                } else { report.droppedClaimLines += 1 }
            }
            let paid: [ClaimPayment] = (claimPayments[old] ?? []).compactMap { p in
                guard let paymentId = links.claimPayments[smb.text(p, "id")], let day = smb.day(p, "paid_at") else { return nil }
                return ClaimPayment(id: paymentId, dayKey: day, accountId: accountIds[smb.text(p, "account_id")] ?? "",
                                    amountMinor: abs(smb.int(p, "amount_minor") ?? 0))
            }
            var received = paid
            var spent: [String: MinorAmount] = [:]
            for item in items[old] ?? [] {
                for usage in usages[smb.text(item, "transaction_id")] ?? [] {
                    if let advance = links.advances[smb.text(usage, "advance_id")], let amount = smb.int(usage, "amount_minor") {
                        spent[advance, default: 0] += amount
                    }
                }
            }
            /// The payment a generated entry belongs to, told by SMB's idempotency key; nil when not this claim's.
            func payment(forKey key: String) -> Int? {
                if key.hasPrefix("reim_paid_\(old)") { return received.count - 1 }
                guard key.hasPrefix("reim_pay_\(old)_") else { return nil }
                let match = (claimPayments[old] ?? []).first { key.hasPrefix("reim_pay_\(old)_\(smb.text($0, "id"))") }
                let newId = match.flatMap { links.claimPayments[smb.text($0, "id")] }
                return received.firstIndex { $0.id == newId } ?? received.count - 1
            }
            var repaid: [(Int, String, String)] = []
            for p in smb.rows("loan_payments") {
                let key = sources[smb.text(p, "generated_tx_id")].map { smb.text($0, "idempotency_key") } ?? ""
                if let index = payment(forKey: key), let repayment = links.loanPayments[smb.text(p, "id")],
                   let loan = links.loans[smb.text(p, "loan_id")] { repaid.append((index, repayment, loan)) }
            }
            var made: [(Int, String)] = []
            for advance in smb.rows("reimbursement_advances") {
                guard let source = sources[smb.text(advance, "source_tx_id")],
                      smb.text(source, "origin_type") == "reimbursement", smb.text(source, "external_ref_id") == old,
                      let newId = links.advances[smb.text(advance, "id")] else { continue }
                made.append((payment(forKey: smb.text(source, "idempotency_key")) ?? received.count - 1, newId))
            }
            if received.isEmpty && !(spent.isEmpty && repaid.isEmpty && made.isEmpty) {
                received = [ClaimPayment(id: UUID().uuidString, dayKey: smb.day(row, "paid_at") ?? today, accountId: "",
                                         amountMinor: (items[old] ?? []).reduce(0) { $0 + (smb.int($1, "amount_minor") ?? 0) })]
            }
            if !received.isEmpty {
                let last = received.count - 1
                if !spent.isEmpty { received[last].advances = spent }
                for (index, repayment, loan) in repaid {
                    let i = index < 0 ? last : index
                    received[i].loanPayments = (received[i].loanPayments ?? [:]).merging([repayment: loan]) { a, _ in a }
                }
                for (index, advance) in made {
                    let i = index < 0 ? last : index
                    received[i].createdAdvances = (received[i].createdAdvances ?? []) + [advance]
                }
            }

            var sheet = ClaimSheet(id: id, ledgerId: ledgerId, title: smb.text(row, "title"),
                                   createdDay: smb.day(row, "created_at") ?? today, transactionIds: ids)
            sheet.payments = received.isEmpty ? nil : received
            sheet.lines = lines.isEmpty ? nil : lines
            sheet.amounts = amounts.isEmpty ? nil : amounts
            if order != ids + lines.map(\.id) { sheet.order = order }
            sheet.counterparty = Self.cleanText(people[smb.text(row, "counterparty_id")])
            sheet.note = Self.cleanText(smb.text(row, "note"))
            sheet.updatedDay = smb.day(row, "updated_at")
            if status == "paid" {
                sheet.paidDay = smb.day(row, "paid_at") ?? received.last?.dayKey ?? sheet.createdDay
                sheet.paidAccountId = paid.last?.accountId
                    ?? transactions.first { $0.id == "claim-\(id)" }?.accountId
            } else {
                sheet.status = status
            }
            claims = (claims ?? []) + [sheet]
            report.claims += 1
        }

        // Expenses reimbursed on their own: custom amounts, the money received and the advances spent.
        var records: [String: Reimbursement] = [:]
        let settlements = Dictionary(grouping: smb.rows("transactions").filter {
            smb.text($0, "origin_type") == "reimbursement" && smb.text($0, "deleted_at").isEmpty
        }, by: { smb.text($0, "external_ref_id") })
        for row in smb.rows("transactions") {
            let old = smb.text(row, "id")
            guard let id = transactionIds[old], (smb.int(row, "is_reimbursable") ?? 0) != 0 else { continue }
            var record = Reimbursement(id: id, ledgerId: ledgerId, targetMinor: smb.int(row, "reimburse_target_minor"))
            var used: [String: MinorAmount] = [:]
            for usage in usages[old] ?? [] {
                if let advance = links.advances[smb.text(usage, "advance_id")], let amount = smb.int(usage, "amount_minor") {
                    used[advance, default: 0] += amount
                }
            }
            let income = settlements[old]?.first
            if smb.text(row, "reimbursement_state") == "reimbursed" && !claimPaidTransactionIds().contains(id) {
                record.settledDay = income.flatMap { smb.day($0, "occurred_at") } ?? smb.day(row, "reimbursed_at")
                    ?? smb.day(row, "occurred_at")
                record.advances = used.isEmpty ? nil : used
                if let income, let newId = transactionIds[smb.text(income, "id")],
                   let i = transactions.firstIndex(where: { $0.id == newId }) {
                    // The cash becomes a managed adjustment, like the ones made here.
                    let cash = transactions.remove(at: i)
                    transactions.append(Transaction(id: "reim-\(id)", ledgerId: ledgerId, accountId: cash.accountId,
                                                    categoryId: "", kind: .adjust, amountMinor: abs(cash.amountMinor),
                                                    dayKey: cash.dayKey, note: cash.note))
                    record.accountId = cash.accountId
                    record.cashMinor = abs(cash.amountMinor)
                }
            }
            if record.targetMinor != nil || record.settled { records[id] = record }
        }
        if !records.isEmpty { reimbursements = (reimbursements ?? []) + records.values.sorted { $0.id < $1.id } }
    }
}
