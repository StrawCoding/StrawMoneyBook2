import Foundation

/// One line of a bank statement read from a web page. Parsing follows SMB `HuaNanBankAutomation`.
public struct BankRow: Codable, Equatable, Identifiable {
    /// Same line again (another scrape of the same days) → same id.
    public var id: String
    public let dayKey: String
    /// Signed: money out < 0.
    public let amountMinor: MinorAmount
    public let summary: String
    /// "HH:mm" when the page shows one.
    public var time: String? = nil
    /// The later "card purchase" line of a debit card payment; dropped when its 簽帳扣 line is kept.
    public var isCardRecord: Bool? = nil
    /// May be a line already counted (the card pages cannot say): never booked without the user.
    public var maybeRepeat: Bool? = nil
    /// For a stored-value card's top-up: the account the money came from.
    public var transferFrom: String? = nil
    /// The stored value left after the line, when a card page shows it.
    public var balance: String? = nil

    /// Rows of every table that has a date column and a 支出／存入 column.
    /// Each table is a list of rows, each row a list of cell texts, header first.
    public static func huaNan(tables: [[[String]]], today: CivilDate? = nil) -> [BankRow] {
        var out: [BankRow] = []
        var seen: [String: Int] = [:]
        for table in tables {
            if let cards = cardStatement(table, today: today ?? taipeiToday(), seen: &seen) {
                out += cards
                continue
            }
            // The header is the first row naming the columns; a title row may sit above it.
            guard let start = table.firstIndex(where: { column($0, dateNames) != nil && column($0, outNames + inNames) != nil })
            else { continue }
            let header = table[start]
            let dateColumn = column(header, dateNames)!
            let outColumn = column(header, outNames), inColumn = column(header, inNames)
            let summaryColumn = column(header, ["摘要", "說明", "交易內容", "備註"])
            for cells in table.dropFirst(start + 1) {
                func cell(_ index: Int?) -> String {
                    guard let index, cells.indices.contains(index) else { return "" }
                    return cells[index].split(whereSeparator: \.isWhitespace).joined(separator: " ")
                }
                let line = cells.joined(separator: " ")
                if ["合計", "小計", "查無", "沒有資料"].contains(where: line.contains) { continue }
                guard let day = dayKey(cell(dateColumn)) else { continue }
                let amount = (minor(cell(inColumn)) ?? 0) - (minor(cell(outColumn)) ?? 0)
                guard amount != 0 else { continue }
                var summary = cell(summaryColumn)
                // 簽帳扣 is taken the moment the debit card is used; the note keeps the mark so the
                // later card record can be told apart from a second purchase.
                let advance = line.contains("簽帳扣")
                if advance && !summary.contains("簽帳扣") { summary = "簽帳扣 " + summary }
                let base = "\(day)|\(amount)|\(summary)"
                let occurrence = seen[base, default: 0]
                seen[base] = occurrence + 1
                // A card advance is dated when the card was used, not when the bank booked it
                // (the next working day for a weekend). The id keeps the booking day.
                let used = advance ? column(header, ["交易時間"]).flatMap { dayKey(cell($0)) } : nil
                out.append(BankRow(id: "bank-hncb-" + hash("\(base)|\(occurrence)"), dayKey: used ?? day,
                                   amountMinor: amount, summary: summary,
                                   time: clock(cell(column(header, ["時間"])) ) ?? clock(cell(dateColumn)),
                                   isCardRecord: !advance && isCardText(line) ? true : nil,
                                   balance: column(header, ["餘額"]).map { cell($0) }))
            }
        }
        return out
    }

    public static func amount(_ text: String) -> MinorAmount? {
        minor(text).map { text.contains("-") ? -abs($0) : $0 }
    }

    /// 可用餘額 — what can be spent, with unbilled card purchases already taken off — as a label beside
    /// its value, or as a column. `account` picks the row when a column lists several accounts.
    public static func availableBalance(tables: [[[String]]], account: String) -> MinorAmount? {
        let name = "可用餘額"
        func value(_ text: String) -> MinorAmount? {
            let text = text.filter { !$0.isWhitespace }
            // An account number or a date is not an amount.
            guard !text.contains("/"), text.dropFirst().allSatisfy({ $0 != "-" }) else { return nil }
            return amount(text)
        }
        for table in tables {
            for (r, row) in table.enumerated() {
                guard let c = row.firstIndex(where: { $0.contains(name) }) else { continue }
                if row.indices.contains(c + 1), let found = value(row[c + 1]) { return found }
                let below = table.dropFirst(r + 1).filter { $0.indices.contains(c) && value($0[c]) != nil }
                let digits = account.filter(\.isNumber)
                let own = below.first { line in
                    !digits.isEmpty && line.contains { $0.filter(\.isNumber).contains(digits) }
                }
                if let line = own ?? (below.count == 1 ? below.first : nil) { return value(line[c]) }
            }
        }
        return nil
    }

    /// The account page's 簽帳扣 line. The debit card statement is what books a card purchase, so
    /// this line is matched against but not booked or listed.
    public var isAccountAdvance: Bool { amountMinor < 0 && summary.contains("簽帳扣") }

    /// Money coming back for a card purchase.
    static func isRefundText(_ text: String) -> Bool {
        ["退款", "退貨", "退刷", "沖正", "沖銷", "簽帳", "簽章"].contains(where: text.contains)
    }

    /// Whether the tables hold the card statement, with or without purchases on it.
    public static func hasCardStatement(tables: [[[String]]]) -> Bool {
        tables.contains { cardHeader($0) != nil }
    }

    private static let cardAmountNames = ["新臺幣金額", "新台幣金額", "臺幣金額", "台幣金額"]

    /// Where the column names of a card statement are; nil when the table is not one.
    static func cardHeader(_ table: [[String]]) -> Int? {
        table.firstIndex { column($0, ["消費日"]) != nil && column($0, cardAmountNames) != nil }
    }

    static func isCardText(_ text: String) -> Bool {
        text.contains("金融卡") || text.contains("簽章") || text.contains("刷卡")
    }

    /// The card statement page: 消費日｜入帳日｜消費明細｜…｜新臺幣金額. nil when the table is not one.
    private static func cardStatement(_ table: [[String]], today: CivilDate, seen: inout [String: Int]) -> [BankRow]? {
        guard let start = cardHeader(table) else { return nil }
        let header = table[start]
        let dateColumn = column(header, ["消費日"])!, amountColumn = column(header, cardAmountNames)!
        let detailColumns = header.indices.filter { header[$0].contains("消費明細") }
        let numberColumn = column(header, ["No.", "序號"])
        var out: [BankRow] = []
        for cells in table.dropFirst(start + 1) {
            func cell(_ index: Int) -> String {
                guard cells.indices.contains(index) else { return "" }
                return cells[index].split(whereSeparator: \.isWhitespace).joined(separator: " ")
            }
            // Unnumbered lines are the summary above the purchases (last bill, refunds paid out).
            if let numberColumn, cell(numberColumn).isEmpty { continue }
            guard let day = cardDay(cell(dateColumn), today: today) else { continue }
            let text = cell(amountColumn)
            // A minus is a payment to the card or a refund, not a purchase.
            guard !text.contains("-"), !text.contains("("), let amount = minor(text), amount > 0 else { continue }
            var parts: [String] = []
            for part in detailColumns.map(cell) where !part.isEmpty && !parts.contains(part) { parts.append(part) }
            let summary = (["刷卡"] + parts).joined(separator: " ")
            let base = "card|\(day)|\(amount)|\(summary)"
            let occurrence = seen[base, default: 0]
            seen[base] = occurrence + 1
            out.append(BankRow(id: "bank-hncb-" + hash("\(base)|\(occurrence)"), dayKey: day,
                               amountMinor: -amount, summary: summary, isCardRecord: true))
        }
        return out
    }

    /// Also "12/01" without a year: the latest such day that is not in the future.
    private static func cardDay(_ text: String, today: CivilDate) -> String? {
        if let day = dayKey(text) { return day }
        let parts = text.split(separator: "/").map { Int($0.filter { !$0.isWhitespace }) }
        guard parts.count == 2, let month = parts[0], let day = parts[1], (1...12).contains(month), day >= 1 else { return nil }
        let year = (month, day) > (today.month, today.day) ? today.year - 1 : today.year
        guard day <= CivilDate.daysIn(year: year, month: month) else { return nil }
        return CivilDate(year: year, month: month, day: day).description
    }

    private static func taipeiToday() -> CivilDate {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let c = calendar.dateComponents([.year, .month, .day], from: Date())
        return CivilDate(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1)
    }

    /// The shape of the tables with their contents blanked, for a bug report: digits → 9, other
    /// text → 字, except short cells naming a column. Tables that look like a statement come first,
    /// so the menu tables of the bank's pages do not crowd them out.
    public static func layout(tables: [[[String]]]) -> String {
        let labels = ["日", "時間", "摘要", "說明", "備註", "支出", "存入", "提", "存款", "餘額", "金額", "交易", "帳號", "幣別",
                      "消費", "特店", "商店名稱", "入帳", "授權", "卡號", "國別", "場所", "地點", "類別", "業者"]
        func compact(_ cell: String) -> String { cell.filter { !$0.isWhitespace } }
        // Only a whole column name stays readable; a shop name that merely contains one does not.
        let tails = ["", "日", "日期", "時間", "金額", "摘要", "說明", "類別", "類型", "別", "種類", "項目", "名稱", "場所", "地點",
                     "帳號", "餘額", "序號", "卡號", "註記", "幣別", "機構", "方式", "國別"]
        let heads = labels + ["", "可用", "交易", "消費", "入帳", "授權", "扣款", "加值", "特約", "支出", "存入", "提款", "存款", "起帳", "記帳"]
        let names = Set(heads.flatMap { head in tails.map { head + $0 } }).subtracting([""])
        /// The column name in front of a bracket, if the cell starts with one.
        func label(_ cell: String) -> String {
            String(compact(cell).prefix { $0 != "(" && $0 != "（" })
        }
        func isLabel(_ cell: String) -> Bool { names.contains(label(cell)) }
        func mask(_ cell: String) -> String {
            // Only the name itself: a cell holding a whole inner table may start with one too, and what
            // follows is then the account's own contents.
            let name = isLabel(cell) ? label(cell) : ""
            return name + String(compact(cell).dropFirst(name.count).prefix(12)
                .map { $0.isNumber ? "9" : ($0.isLetter ? "字" : $0) })
        }
        // "115/12/01" or "12/01".
        func isDate(_ cell: String) -> Bool {
            let parts = compact(cell).prefix(10).split(separator: "/", omittingEmptySubsequences: false)
            return (2...3).contains(parts.count) && parts.allSatisfy { !$0.isEmpty && $0.allSatisfy(\.isNumber) }
        }
        // Dated rows count most; then a row naming two or more columns.
        func score(_ table: [[String]]) -> Int {
            let dated = table.filter { $0.contains(where: isDate) }.count
            let header = table.contains { row in Set(row.filter(isLabel).map(compact)).count >= 2 }
            return dated * 10 + (header ? 5 : 0)
        }
        let ranked = tables.enumerated().filter { $0.element.count > 1 }
            .map { (index: $0.offset, table: $0.element, score: score($0.element)) }
            .sorted { ($1.score, $0.index) < ($0.score, $1.index) }
        let shown = ranked.prefix(10).map { item in
            "#\(item.index) \(item.table.count)列 "
                + item.table.prefix(5).map { "[" + $0.prefix(12).map(mask).joined(separator: "|") + "]" }.joined()
        }
        return "表格 \(tables.count) 個；" + shown.joined(separator: "\n")
    }

    /// The first "H:mm" in the text, as "HH:mm".
    static func clock(_ text: String) -> String? {
        for word in text.split(whereSeparator: \.isWhitespace) {
            let parts = word.split(separator: ":")
            guard parts.count >= 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
                  (0..<24).contains(hour), (0..<60).contains(minute) else { continue }
            return String(format: "%02d:%02d", hour, minute)
        }
        return nil
    }

    private static let dateNames = ["交易日", "帳務日", "記帳日", "日期", "交易時間"]
    private static let outNames = ["支出", "提款", "提金", "提匯"]
    private static let inNames = ["存入", "存款金額", "存金"]

    static func column(_ header: [String], _ names: [String]) -> Int? {
        // Earlier names win: 交易日 before any other 日期.
        for name in names {
            if let index = header.firstIndex(where: { $0.filter { !$0.isWhitespace }.contains(name) }) { return index }
        }
        return nil
    }

    /// "115/09/01", "2026-09-01 12:30" → "2026-09-01". Years below 1911 are ROC years.
    static func dayKey(_ text: String) -> String? {
        var parts = text.split(whereSeparator: { !$0.isNumber }).prefix(3).compactMap { Int($0) }
        // Written without separators: 1150901 or 20260901.
        if let whole = parts.first, whole >= 1_000_000 { parts = [whole / 10000, whole / 100 % 100, whole % 100] }
        guard parts.count == 3 else { return nil }
        let year = parts[0] < 1911 ? parts[0] + 1911 : parts[0]
        guard (1...12).contains(parts[1]), parts[2] >= 1, year >= 2000, year < 2200,
              parts[2] <= CivilDate.daysIn(year: year, month: parts[1]) else { return nil }
        return CivilDate(year: year, month: parts[1], day: parts[2]).description
    }

    /// "1,234.50" → 123450; nil when the cell holds no number.
    static func minor(_ text: String) -> MinorAmount? {
        let digits = text.filter { $0.isASCII && ($0.isNumber || $0 == ".") }
        guard let value = Double(digits), value.isFinite, value < 1e11 else { return nil }
        return MinorAmount((value * 100).rounded())
    }

    /// FNV-1a; only has to be stable between runs.
    static func hash(_ text: String) -> String {
        var value: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 { value = (value ^ UInt64(byte)) &* 0x100000001b3 }
        return String(value, radix: 16)
    }
}

extension LedgerBook {
    /// The rows that are not in the account yet: neither imported before, nor matched by an entry
    /// of the same day and amount (each entry accounts for one row).
    public func newBankRows(_ rows: [BankRow], accountId: String, force: Set<String> = []) -> [BankRow] {
        matchBankRows(rows, accountId: accountId, force: force).fresh
    }

    /// `newBankRows`, also telling which rows were left out because an entry of the same day and
    /// amount stands for them. Rows in `force` are the user's word that they are not in the book.
    func matchBankRows(_ rows: [BankRow], accountId: String, force: Set<String> = [])
        -> (fresh: [BankRow], recorded: [(row: BankRow, match: String)]) {
        let ids = Set(transactions.map(\.id))
        var have: [String: [String]] = [:]
        // A refund or claim receipt that took a bank line's place cannot stand for another one.
        let spent = Set((importLog ?? []).filter { $0.id.hasPrefix("bank-") }.compactMap(\.pairedWith))
        // Transfers that stand for this account's line, and the lines of its own already dealt with.
        var across: [String: [String]] = [:], own: [String: Int] = [:]
        let removed = (importLog ?? []).filter { $0.revoked && !ids.contains($0.id) }.map(\.entry)
        for tx in transactions + removed {
            guard tx.id.hasPrefix("bank-") && tx.id.hasSuffix("-\(accountId)") else { continue }
            let signed = tx.kind == .transfer && tx.accountId == accountId ? -tx.amountMinor : tx.amountMinor
            own["\(tx.dayKey)|\(signed)", default: 0] += 1
        }
        for tx in transactions {
            let signed: MinorAmount
            if tx.kind == .transfer {
                if tx.accountId == accountId { signed = -tx.amountMinor }
                else if tx.peerAccountId == accountId { signed = tx.peerAmountMinor ?? tx.amountMinor }
                else { continue }
            } else {
                guard tx.accountId == accountId else { continue }
                signed = tx.amountMinor
            }
            // Entries already tied to a bank or card row are matched by id below, not by amount. A card
            // top-up does count for the account it took the money from.
            // Card top-ups are matched by `topUpPairs`, which allows the bank to post days later.
            // A bank entry that became a transfer also stands for the other account's line.
            let otherSide = tx.kind == .transfer && tx.id.hasPrefix("bank-") && !tx.id.hasSuffix("-\(accountId)")
            if otherSide {
                across["\(tx.dayKey)|\(signed)", default: []].append(tx.id)
            } else if !tx.id.hasPrefix("bank-") && !tx.id.hasPrefix("card-") && !spent.contains(tx.id) {
                have["\(tx.dayKey)|\(signed)", default: []].append(tx.id)
            }
        }
        // Where the account has its own line for a transfer, the transfer does not take a second one.
        for (key, found) in across { have[key, default: []] += found.prefix(max(0, found.count - (own[key] ?? 0))) }
        let revoked = (importLog ?? []).filter(\.revoked).map(\.id)
        let doubled = cardDoubles(rows, accountId: accountId).doubled
            .union(topUpPairs(rows, accountId: accountId).keys)
        var listed: Set<String> = []
        var recorded: [(row: BankRow, match: String)] = []
        let fresh = rows.filter { row in
            if !listed.insert(row.id).inserted { return false }
            if doubled.contains(row.id) { return false }
            // Taken back by the user: stays out, whichever account it was in.
            if revoked.contains(where: { $0.hasPrefix(row.id + "-") }) { return false }
            if ids.contains("\(row.id)-\(accountId)") { return false }
            let key = "\(row.dayKey)|\(row.amountMinor)"
            guard !force.contains(row.id),
                  let at = have[key]?.lastIndex(where: { !(row.movesMoney && $0.hasPrefix("einvoice-")) }),
                  let match = have[key]?.remove(at: at) else { return true }
            recorded.append((row, match))
            return false
        }
        return (fresh, recorded)
    }

    /// Words by which a bank line says it paid for a stored-value card.
    private static let topUpWords = ["加值", "悠遊", "一卡通", "icash", "愛金卡"]
    private static func namesTopUp(_ text: String) -> Bool { topUpWords.contains { text.lowercased().contains($0) } }

    private static func gap(_ a: String, _ b: String) -> Int? {
        guard let x = CivilDate(dayKey: a)?.dayNumber, let y = CivilDate(dayKey: b)?.dayNumber, abs(x - y) <= 3 else { return nil }
        return abs(x - y)
    }

    /// Imported bank spending out of `account` that could be the source side of a top-up.
    private func debits(account: String, amount: MinorAmount, dayKey: String) -> [(tx: Transaction, gap: Int)] {
        transactions.compactMap { tx in
            guard tx.kind == .expense, tx.accountId == account, tx.id.hasPrefix("bank-"), abs(tx.amountMinor) == abs(amount),
                  let gap = Self.gap(tx.dayKey, dayKey) else { return nil }
            return (tx, gap)
        }
    }

    func replaceable(_ tx: Transaction) -> Bool {
        !isManaged(tx.id) && !transactions.contains { $0.refundSourceId == tx.id }
    }

    private var freeTopUps: [Transaction] {
        let used = Set((importLog ?? []).compactMap(\.pairedWith))
        return transactions.filter { $0.kind == .transfer && $0.id.hasPrefix("card-") && !used.contains($0.id) }
    }

    /// Bank debits that a card top-up transfer already stands for: bank row id → transfer id. Only
    /// lines that name a stored-value card are paired by themselves, the nearest days first.
    func topUpPairs(_ rows: [BankRow], accountId: String) -> [String: String] {
        let free = freeTopUps.filter { $0.accountId == accountId }
        let gone = Set((importLog ?? []).filter(\.revoked).map(\.id))
        let entries = Set(transactions.map(\.id))
        // The second line of one card payment is not another debit.
        let doubled = cardDoubles(rows, accountId: accountId).doubled
        var candidates: [(gap: Int, row: String, transfer: String)] = []
        for row in rows where row.amountMinor < 0 && row.id.hasPrefix("bank-") && Self.namesTopUp(row.summary) && !doubled.contains(row.id) {
            let id = "\(row.id)-\(accountId)"
            if entries.contains(id) || gone.contains(id) { continue }
            for transfer in free where abs(transfer.amountMinor) == abs(row.amountMinor) {
                if let gap = Self.gap(transfer.dayKey, row.dayKey) { candidates.append((gap, row.id, transfer.id)) }
            }
        }
        var pairs: [String: String] = [:]
        var taken: Set<String> = []
        for item in candidates.sorted(by: { ($0.gap, $0.row, $0.transfer) < ($1.gap, $1.row, $1.transfer) })
        where pairs[item.row] == nil && !taken.contains(item.transfer) {
            pairs[item.row] = item.transfer
            taken.insert(item.transfer)
        }
        return pairs
    }

    /// Lines that may be one side of a top-up without saying so: left for the user to decide.
    public func doubtfulTopUps(_ rows: [BankRow], accountId: String) -> Set<String> {
        Set(rows.filter { row in
            if row.isTopUp, let source = row.transferFrom {
                return debits(account: source, amount: row.amountMinor, dayKey: row.dayKey)
                    .contains { !Self.namesTopUp($0.tx.note) || !replaceable($0.tx) }
            }
            return row.id.hasPrefix("bank-") && row.amountMinor < 0 && !Self.namesTopUp(row.summary)
                && freeTopUps.contains {
                    $0.accountId == accountId && abs($0.amountMinor) == abs(row.amountMinor)
                        && Self.gap($0.dayKey, row.dayKey) != nil
                }
        }.map(\.id))
    }

    /// Replaces the imported bank expense that paid for `transfer`, when there is one.
    mutating func pairDebit(of transfer: Transaction) {
        guard let debit = debits(account: transfer.accountId, amount: transfer.amountMinor, dayKey: transfer.dayKey)
            .filter({ Self.namesTopUp($0.tx.note) && replaceable($0.tx) }).min(by: { $0.gap < $1.gap })?.tx,
            (try? deleteTransaction(id: debit.id)) != nil else { return }
        keepPair(bankEntry: debit, transferId: transfer.id, batch: Self.batchStamp())
    }

    /// Keeps a paired debit out for good.
    private mutating func keepPair(bankEntry: Transaction, transferId: String, batch: String) {
        var list = importLog ?? []
        list.removeAll { $0.id == bankEntry.id }
        list.append(ImportRecord(id: bankEntry.id, ledgerId: bankEntry.ledgerId, batch: batch, entry: bankEntry,
                                 revoked: true, pairedWith: transferId))
        importLog = list
    }

    /// A debit card payment shows twice or three times: 簽帳扣 when the card is used, the card record on
    /// the account page, and the card statement. Pairs them by amount, in this scrape or an earlier import, and
    /// returns the ids of the rows that must not be booked again.
    private func cardDoubles(_ rows: [BankRow], accountId: String)
        -> (doubled: Set<String>, redated: [String: String]) {
        /// `rowId`: a row not booked yet. `booked`: the id of the entry already in the book.
        struct Line { let day: Int; let dayKey: String; let amount: MinorAmount; let rowId: String?; var booked: String? = nil }
        // A deleted line is still one the book knows: its other lines must not book it again.
        let booked = Set(transactions.map(\.id)).union((importLog ?? []).filter(\.revoked).map(\.id))
        var advances: [Line] = [], records: [Line] = [], statement: [Line] = []
        var listed: Set<String> = []
        // 簽帳扣 lines that a top-up transfer stands for.
        var toppedUp: Set<String> = []
        let topUps = freeTopUps.filter { $0.accountId == accountId }
        for row in rows where row.amountMinor < 0 {
            guard let day = CivilDate(dayKey: row.dayKey)?.dayNumber else { continue }
            let id = "\(row.id)-\(accountId)"
            listed.insert(id)
            let line = Line(day: day, dayKey: row.dayKey, amount: row.amountMinor,
                            rowId: booked.contains(id) ? nil : row.id, booked: booked.contains(id) ? id : nil)
            if row.summary.contains("簽帳扣") {
                advances.append(line)
                if Self.namesTopUp(row.summary), topUps.contains(where: {
                    abs($0.amountMinor) == abs(row.amountMinor) && Self.gap($0.dayKey, row.dayKey) != nil
                }) { toppedUp.insert(row.id) }
            }
            else if row.summary.hasPrefix("刷卡") { statement.append(line) }
            else if row.isCardRecord == true { records.append(line) }
        }
        // Imported earlier and no longer on the page, or deleted since: the other lines of a
        // deleted purchase must not book it again.
        let removed = (importLog ?? []).filter(\.revoked).map(\.entry)
        let present = Set(transactions.map(\.id))
        for tx in transactions + removed.filter({ !present.contains($0.id) })
        where tx.accountId == accountId && tx.id.hasPrefix("bank-") && !listed.contains(tx.id) {
            guard tx.amountMinor < 0, let day = CivilDate(dayKey: tx.dayKey)?.dayNumber else { continue }
            let line = Line(day: day, dayKey: tx.dayKey, amount: tx.amountMinor, rowId: nil, booked: tx.id)
            if tx.note.contains("簽帳扣") { advances.append(line) }
            else if tx.note.hasPrefix("刷卡") { statement.append(line) }
            else if BankRow.isCardText(tx.note) { records.append(line) }
        }
        var doubled: Set<String> = [], redated: [String: String] = [:]
        /// One to one, nearest days first so that equal amounts on other days are left alone.
        /// Returns the later lines that found no purchase.
        func pair(_ purchases: [Line], _ later: [Line], within days: ClosedRange<Int>,
                  laterWins: Bool = false, taken: ((Int, Int) -> Void)? = nil) -> [Line] {
            var candidates: [(gap: Int, purchase: Int, record: Int)] = []
            for (r, record) in later.enumerated() {
                for (p, purchase) in purchases.enumerated()
                where purchase.amount == record.amount && days.contains(record.day - purchase.day) {
                    candidates.append((abs(record.day - purchase.day), p, r))
                }
            }
            var usedPurchases: Set<Int> = [], usedRecords: Set<Int> = []
            for c in candidates.sorted(by: { ($0.gap, $0.record, $0.purchase) < ($1.gap, $1.record, $1.purchase) })
            where !usedPurchases.contains(c.purchase) && !usedRecords.contains(c.record) {
                usedPurchases.insert(c.purchase)
                usedRecords.insert(c.record)
                let purchase = purchases[c.purchase], record = later[c.record]
                // Whichever is not booked yet is left out; of two new lines, the one that loses.
                var drop = [record.rowId, purchase.rowId]
                if laterWins { drop.reverse() }
                if let taken { taken(c.purchase, c.record) }
                else if let id = drop.compactMap({ $0 }).first { doubled.insert(id) }
                // The statement's 消費日 also corrects an entry booked from the account page.
                if laterWins, let id = purchase.booked, record.dayKey != purchase.dayKey { redated[id] = record.dayKey }
            }
            return later.indices.filter { !usedRecords.contains($0) }.map { later[$0] }
        }
        // The account page and the card statement can each repeat the same purchase. The account page
        // may date its record when the bank posts it, a week or so after the statement's 消費日.
        // A booked 簽帳扣 stands for the purchase. One not booked never will be, so there the card
        // record stands for it: it is what books the purchase when the statement does not.
        var matched: [Int: Int] = [:]
        let unadvanced = pair(advances, records, within: -5...14) { matched[$0] = $1 }
        var purchases = unadvanced
        for (index, advance) in advances.enumerated() {
            let record = matched[index].map { records[$0] }
            if advance.booked != nil || advance.rowId.map(toppedUp.contains) == true {
                if let id = record?.rowId { doubled.insert(id) }
                purchases.append(advance)
            } else if let record {
                if let id = advance.rowId { doubled.insert(id) }
                purchases.append(Line(day: advance.day, dayKey: record.dayKey, amount: record.amount,
                                      rowId: record.rowId, booked: record.booked))
            } else {
                purchases.append(advance)
            }
        }
        // The statement wins: its 消費日 is the day of the swipe.
        _ = pair(purchases, statement, within: -14...14, laterWins: true)
        return (doubled, redated)
    }

    /// Moves entries booked from the account page to the day the card statement gives for them.
    public mutating func redateCardEntries(_ rows: [BankRow], accountId: String) {
        for (id, dayKey) in cardDoubles(rows, accountId: accountId).redated {
            if let i = transactions.firstIndex(where: { $0.id == id }) { transactions[i].dayKey = dayKey }
        }
    }

    func isRefund(_ row: BankRow) -> Bool {
        row.amountMinor > 0 && !row.isTopUp && row.id.hasPrefix("bank-hncb-")
            && BankRow.isRefundText(row.summary)
    }

    /// Only wording that names the card is paired without asking: a reversed transfer is not a refund.
    static func isCardBack(_ text: String) -> Bool { BankRow.isCardText(text) || text.contains("簽帳") || text.contains("退刷") }

    /// The card purchase of the same account and amount that money coming back belongs to: the
    /// latest one within 90 days before it that has not been refunded.
    func refundSource(of row: BankRow, accountId: String) -> String? {
        guard Self.isCardBack(row.summary), let day = CivilDate(dayKey: row.dayKey)?.dayNumber else { return nil }
        return transactions.filter { tx in
            guard tx.accountId == accountId, tx.kind == .expense, tx.id.hasPrefix("bank-"), tx.amountMinor == -row.amountMinor,
                  Self.paysByCard(tx.note), refund(of: tx.id) == nil, !isManaged(tx.id),
                  let bought = CivilDate(dayKey: tx.dayKey)?.dayNumber else { return false }
            return (0...90).contains(day - bought)
        }.max { ($0.dayKey, $0.id) < ($1.dayKey, $1.id) }?.id
    }

    /// Books the new rows as income or expense, categorised by the import rules. Returns how many were added.
    @discardableResult
    public mutating func importBankRows(_ rows: [BankRow], ledgerId: String, accountId: String,
                                        batch: String = LedgerBook.batchStamp(), learn: Bool = true,
                                        choices: [String: ImportChoice] = [:], skip: Set<String> = [],
                                        force: Set<String> = [],
                                        minimum: Double = CategoryModel.threshold) throws -> Int {
        guard let account = accounts.first(where: { $0.id == accountId && $0.ledgerId == ledgerId }) else {
            throw LedgerBookError.notFound("帳戶")
        }
        guard account.archived != true && account.deleted != true else { throw StrawCoreError("帳戶已封存或刪除，請重新對應帳戶") }
        guard account.currencyCode == Self.baseCurrency else { throw StrawCoreError("銀行明細只能匯入台幣帳戶") }
        redateCardEntries(rows, accountId: accountId)
        for (rowId, transferId) in topUpPairs(rows, accountId: accountId) {
            guard let row = rows.first(where: { $0.id == rowId }),
                  !(importLog ?? []).contains(where: { $0.id == "\(rowId)-\(accountId)" }) else { continue }
            keepPair(bankEntry: Transaction(id: "\(rowId)-\(accountId)", ledgerId: ledgerId, accountId: accountId,
                                            categoryId: "", kind: .expense, amountMinor: row.amountMinor,
                                            dayKey: row.dayKey, note: row.summary, time: row.time),
                     transferId: transferId, batch: batch)
        }
        let fresh = newBankRows(rows, accountId: accountId, force: force)
        var before = transactions.count
        var paired: [(Transaction, String)] = []
        // Guessed once, before this batch adds its own entries to the book.
        let guessed = bankChoices(fresh, ledgerId: ledgerId, accountId: accountId, learn: learn, minimum: minimum)
        // Skipped here rather than before, so that duplicates are still matched against every row.
        // Refunds come last, so that a purchase of the same batch is there to be found.
        for row in fresh.filter({ !isRefund($0) }) + fresh.filter(isRefund) where !skip.contains(row.id) {
            if isRefund(row), choices[row.id]?.categoryId.isEmpty != false,
               let source = refundSource(of: row, accountId: accountId) {
                try addRefund(of: source, amountMinor: row.amountMinor, accountId: accountId, dayKey: row.dayKey)
                // The bank line is spent: the refund stands for it.
                keepPair(bankEntry: Transaction(id: "\(row.id)-\(accountId)", ledgerId: ledgerId, accountId: accountId,
                                                categoryId: "", kind: .income, amountMinor: row.amountMinor,
                                                dayKey: row.dayKey, note: row.summary, time: row.time),
                         transferId: "refund-\(source)", batch: batch)
                continue
            }
            let choice = choices[row.id] ?? guessed[row.id] ?? ImportChoice(categoryId: "", reimbursable: false)
            var entry = Transaction(id: "\(row.id)-\(accountId)", ledgerId: ledgerId, accountId: accountId,
                                    categoryId: choice.categoryId, kind: row.amountMinor < 0 ? .expense : .income,
                                    amountMinor: row.amountMinor, dayKey: row.dayKey, note: row.summary, time: row.time)
            if choice.reimbursable && row.amountMinor < 0 { entry.isReimbursable = true }
            var debit: String?
            if row.isTopUp {
                // A top-up is never income: without a usable source account it is left out.
                guard let source = row.transferFrom, source != accountId,
                      accounts.contains(where: { $0.id == source && $0.ledgerId == ledgerId && $0.deleted != true
                          && $0.archived != true && $0.currencyCode == Self.baseCurrency }) else { continue }
                debit = debits(account: source, amount: row.amountMinor, dayKey: row.dayKey)
                    .filter { Self.namesTopUp($0.tx.note) && replaceable($0.tx) }
                    .min { $0.gap < $1.gap }?.tx.id
                entry = Transaction(id: entry.id, ledgerId: ledgerId, accountId: source, categoryId: "",
                                    kind: .transfer, amountMinor: row.amountMinor, dayKey: row.dayKey,
                                    note: row.summary, time: row.time, peerAccountId: accountId)
            }
            // The bank side was booked first as spending: the transfer replaces it.
            if let debit, let expense = transactions.first(where: { $0.id == debit }) {
                try deleteTransaction(id: debit)
                paired.append((expense, entry.id))
                before -= 1
            }
            append(entry)
        }
        let added = transactions.count - before
        logImports(after: before, batch: batch)
        for pair in paired { keepPair(bankEntry: pair.0, transferId: pair.1, batch: batch) }
        return added
    }
}
