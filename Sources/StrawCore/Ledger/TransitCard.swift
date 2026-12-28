import Foundation

/// 電子票證。查詢都在各公司官網，由使用者輸入卡號與驗證碼。
public enum TransitCard: String, CaseIterable, Codable, Identifiable {
    case easycard, ipass, icash

    public var id: String { rawValue }

    private static let dateNames = ["交易時間", "交易日期", "交易日", "日期", "時間"]
    private static let amountNames = ["交易金額", "扣款金額", "金額"]
    private static let typeNames = ["交易類別", "交易類型", "交易別", "交易種類", "類別", "交易項目", "交易名稱"]
    private static let placeNames = ["交易場所", "交易地點", "場所", "地點", "特約機構", "門市", "商店", "業者"]

    /// Rows of every table with a date and an amount column. Money spent is negative; 加值 and
    /// refunds are positive, whatever sign the page prints.
    public func rows(tables: [[[String]]]) -> [BankRow] {
        var out: [BankRow] = []
        var seen: [String: Int] = [:]
        var carried: [String]?
        for table in tables {
            let header: [String], lines: ArraySlice<[String]>
            if let start = table.firstIndex(where: {
                BankRow.column($0, Self.dateNames) != nil && BankRow.column($0, Self.amountNames) != nil
            }) {
                header = table[start]
                lines = table.dropFirst(start + 1)
                carried = header
            } else if let last = carried, table.first?.count == last.count {
                // Later pages of a result may come without the header row.
                header = last
                lines = table[...]
            } else { continue }
            let dateColumn = BankRow.column(header, Self.dateNames)!
            let amountColumn = BankRow.column(header, Self.amountNames)!
            let typeColumn = BankRow.column(header, Self.typeNames)
            let placeColumn = BankRow.column(header, Self.placeNames)
            for cells in lines {
                func cell(_ index: Int?) -> String {
                    guard let index, cells.indices.contains(index) else { return "" }
                    return cells[index].split(whereSeparator: \.isWhitespace).joined(separator: " ")
                }
                guard let day = BankRow.dayKey(cell(dateColumn)),
                      let size = BankRow.minor(cell(amountColumn)), size > 0 else { continue }
                // Without a type column the whole line says what it was.
                let type = typeColumn == nil
                    ? (["加值", "退", "取消", "沖正"].filter { word in cells.contains { $0.contains(word) } }.joined())
                    : cell(typeColumn)
                let topUp = type.contains("加值") && !type.contains("取消")
                let back = !type.contains("加值") && ["退", "取消", "沖正"].contains(where: type.contains)
                let amount = topUp || back ? size : -size
                var summary = [type, cell(placeColumn)].filter { !$0.isEmpty }.joined(separator: " ")
                if summary.isEmpty { summary = "交易" }
                let time = BankRow.clock(cell(dateColumn)) ?? BankRow.clock(cell(BankRow.column(header, ["時間"])))
                let base = "\(day)|\(time ?? "")|\(amount)|\(summary)"
                let occurrence = seen[base, default: 0]
                seen[base] = occurrence + 1
                var row = BankRow(id: "card-\(rawValue)-" + BankRow.hash("\(base)|\(occurrence)"), dayKey: day,
                                  amountMinor: amount, summary: summary, time: time)
                let balance = cell(BankRow.column(header, ["餘額", "卡片餘額", "交易後餘額"]))
                row.balance = balance.isEmpty ? nil : balance
                out.append(row)
            }
        }
        return out
    }
}

extension BankRow {
    /// Adds another page of a result. Two equal payments on different pages have the same id;
    /// their balances tell them apart.
    public static func merge(_ old: [BankRow], _ new: [BankRow]) -> [BankRow] {
        var out = old
        // Each row already held answers for one incoming row, so equal rows of one page all stay.
        var unmatched = old
        for row in new {
            let same = out.filter {
                $0.dayKey == row.dayKey && $0.time == row.time && $0.amountMinor == row.amountMinor && $0.summary == row.summary
            }
            if let index = unmatched.firstIndex(where: {
                $0.dayKey == row.dayKey && $0.time == row.time && $0.amountMinor == row.amountMinor
                    && $0.summary == row.summary && $0.balance == row.balance
            }) {
                unmatched.remove(at: index)
                continue
            }
            var row = row
            // Numbered as a single page holding all of them would number them.
            let prefix = row.id.split(separator: "-").prefix(2).joined(separator: "-")
            let base = "\(row.dayKey)|\(row.time ?? "")|\(row.amountMinor)|\(row.summary)"
            var n = same.count
            row.id = prefix + "-" + BankRow.hash("\(base)|\(n)")
            while out.contains(where: { $0.id == row.id }) {
                n += 1
                row.id = prefix + "-" + BankRow.hash("\(base)|\(n)")
            }
            out.append(row)
        }
        return out
    }

    /// Money put onto a stored-value card: a transfer, not income.
    public var isTopUp: Bool { id.hasPrefix("card-") && amountMinor > 0 && summary.contains("加值") }
}
