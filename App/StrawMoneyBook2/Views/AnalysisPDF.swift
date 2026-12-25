import UIKit
import StrawCore

/// 分析報表 PDF，版面依 SMB `AnalysisReportDocument.vue`（淺色 A4）：表頭、收入／支出／結餘、
/// 收支圓環與占比條、預算達成、帳戶占比、交易明細、頁碼。
enum AnalysisPDF {
    /// SMB lays the page out in CSS pixels; A4 is three quarters of that in points.
    private static let page = CGSize(width: 794, height: 1123)
    private static let scale: CGFloat = 0.75
    private static let margin: CGFloat = 34
    private static var width: CGFloat { page.width - margin * 2 }
    private static let gap: CGFloat = 16
    private static let bottom: CGFloat = 1123 - 48

    private static func hex(_ value: UInt32) -> UIColor {
        UIColor(red: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }
    private static let ink = hex(0x0F172A), muted = hex(0x64748B), line = hex(0xE2E8F0), track = hex(0xEEF2F7)
    private static let income = hex(0x2F9E44), expense = hex(0xE03131)
    private static let swatches: [UInt32] = [0xff6b6b, 0xffa94d, 0xffd43b, 0x69db7c, 0x38d9a9, 0x4dabf7,
                                             0x748ffc, 0x9775fa, 0xcc5de8, 0xf06595, 0xa9e34b, 0x66d9e8]

    private struct Item {
        let name: String
        let icon: String
        let amount: MinorAmount
        let count: Int?
        let ratio: Double
    }

    // MARK: Drawing

    private static func attributes(_ size: CGFloat, _ color: UIColor, bold: Bool = false,
                                   align: NSTextAlignment = .left) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.alignment = align
        style.lineBreakMode = .byTruncatingTail
        return [.font: UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular), .foregroundColor: color,
                .paragraphStyle: style]
    }

    /// One line, cut with "…" when too long.
    private static func text(_ value: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ size: CGFloat,
                             _ color: UIColor, bold: Bool = false, align: NSTextAlignment = .left) {
        (value.replacingOccurrences(of: "\n", with: " ") as NSString)
            .draw(in: CGRect(x: x, y: y, width: width, height: size * 1.5),
                  withAttributes: attributes(size, color, bold: bold, align: align))
    }

    private static func box(_ rect: CGRect, radius: CGFloat, fill: UIColor, border: UIColor? = nil) {
        let path = UIBezierPath(roundedRect: rect, cornerRadius: radius)
        fill.setFill()
        path.fill()
        if let border {
            border.setStroke()
            path.lineWidth = 1
            path.stroke()
        }
    }

    private static func swatch(_ icon: String, _ color: UIColor, at point: CGPoint) {
        let rect = CGRect(x: point.x, y: point.y, width: 24, height: 24)
        box(rect, radius: 8, fill: color)
        let image = CategoryIcon.image(icon) ?? FA.image(CategoryIcon.faName(icon), side: 13)
        let drawn = CategoryIcon.image(icon) == nil ? image.withTintColor(.white, renderingMode: .alwaysOriginal) : image
        let fit = min(14 / max(drawn.size.width, 1), 14 / max(drawn.size.height, 1))
        let size = CGSize(width: drawn.size.width * fit, height: drawn.size.height * fit)
        drawn.draw(in: CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2,
                              width: size.width, height: size.height))
    }

    private static func bar(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ ratio: Double, _ color: UIColor) {
        box(CGRect(x: x, y: y, width: width, height: 7), radius: 3.5, fill: track)
        let filled = width * CGFloat(min(1, max(0, ratio)))
        if filled > 0 { box(CGRect(x: x, y: y, width: max(7, filled), height: 7), radius: 3.5, fill: color) }
    }

    private static func donut(_ items: [Item], center: CGPoint, label: String, total: String, tone: UIColor) {
        var angle = -CGFloat.pi / 2
        for (index, item) in items.enumerated() where item.ratio > 0 {
            let end = angle + CGFloat(min(1, item.ratio)) * .pi * 2
            let path = UIBezierPath(arcCenter: center, radius: 82, startAngle: angle, endAngle: end, clockwise: true)
            path.lineWidth = 36
            hex(swatches[index % swatches.count]).setStroke()
            path.stroke()
            angle = end
        }
        text(label, center.x - 60, center.y - 20, 120, 11, muted, align: .center)
        text(total, center.x - 62, center.y - 2, 124, 17, tone, bold: true, align: .center)
    }

    // MARK: Report

    @MainActor
    static func write(store: BookStore, title: String, period: String, range: DayRange, budgetKey: String?) -> URL? {
        let ledgerId = store.activeLedgerId
        let book = store.book
        func shares(_ kind: CategoryKind) -> (total: MinorAmount, items: [Item]) {
            let result = store.breakdown(kind: kind, range: range)
            return (result.total, result.shares.map {
                Item(name: store.name(ofCategory: $0.categoryId), icon: store.icon(ofCategory: $0.categoryId),
                     amount: $0.amountMinor, count: $0.count, ratio: $0.ratio)
            })
        }
        let incomes = shares(.income), expenses = shares(.expense)

        let cash = store.activeAccounts.filter { $0.accountKind != .credit && $0.countsInAssets }
            .map { ($0, store.baseBalance(of: $0)) }.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }
        let cashTotal = cash.reduce(MinorAmount(0)) { $0 + $1.1 }
        let accounts = cash.map {
            Item(name: $0.0.name, icon: accountIcon($0.0), amount: $0.1, count: nil,
                 ratio: cashTotal > 0 ? Double($0.1) / Double(cashTotal) : 0)
        }

        var budgets: [(name: String, icon: String, spent: MinorAmount, budget: MinorAmount)] = []
        if let budgetKey {
            budgets = book.budgetPools(ledgerId: ledgerId, periodKey: budgetKey).map {
                let stats = book.poolStats($0, range: range, day: range.end)
                return ($0.name, "fa-vault", stats.spentPeriodMinor, stats.periodBudgetMinor)
            }
            budgets += book.budgetOverview(ledgerId: ledgerId, periodKey: budgetKey, range: range).rows.map {
                (store.name(ofCategory: $0.item.categoryId), store.icon(ofCategory: $0.item.categoryId),
                 $0.spentMinor, $0.budgetMinor)
            }
        }
        let rows = store.transactions(in: range).sorted { ($0.dayKey, $0.time ?? "") > ($1.dayKey, $1.time ?? "") }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("StrawMB-analysis-\(store.today.description).pdf")
        let paper = CGRect(x: 0, y: 0, width: page.width * scale, height: page.height * scale)

        // Drawn twice: the first pass only counts the pages for "n / total".
        func render(_ context: UIGraphicsPDFRendererContext, total: Int) -> Int {
            var number = 0
            var y: CGFloat = 0
            func newPage() {
                context.beginPage()
                context.cgContext.scaleBy(x: scale, y: scale)
                box(CGRect(origin: .zero, size: page), radius: 0, fill: .white)
                number += 1
                if total > 0 { text("\(number) / \(total)", margin, page.height - 30, width, 11, muted, align: .center) }
                y = margin
            }
            func need(_ height: CGFloat) { if y + height > bottom { newPage() } }
            newPage()

            // Header
            box(CGRect(x: margin, y: y, width: width, height: 108), radius: 18, fill: hex(0xF8FAFC), border: line)
            text(title, margin + 20, y + 16, 340, 24, ink, bold: true)
            text(store.activeLedgerName, margin + 20, y + 52, 340, 13, muted)
            let meta = [(T("報表期間"), period), (T("匯出時間"), store.today.description), (T("幣別"), "TWD")]
            for (index, entry) in meta.enumerated() {
                let top = y + 18 + CGFloat(index) * 26
                text(entry.0, margin + 390, top, 90, 11, muted)
                text(entry.1, margin + 480, top, width - 500, 12, ink, bold: true, align: .right)
            }
            y += 108 + gap

            // Big numbers
            let third = (width - 20) / 3
            let balance = incomes.total - expenses.total
            let numbers = [(T("收入"), incomes.total, income), (T("支出"), expenses.total, expense),
                           (T("結餘"), balance, balance >= 0 ? income : expense)]
            for (index, entry) in numbers.enumerated() {
                let x = margin + CGFloat(index) * (third + 10)
                box(CGRect(x: x, y: y, width: third, height: 70), radius: 16, fill: .white, border: line)
                text(entry.0, x + 14, y + 12, third - 28, 11, muted)
                text(MoneyFormat.text(entry.1), x + 14, y + 32, third - 28, 22, entry.2, bold: true)
            }
            y += 70 + gap

            // Donut on the left, bars on the right.
            func pair(_ heading: String, _ totalLabel: String, _ items: [Item], _ sum: MinorAmount, _ tone: UIColor) {
                if items.isEmpty { return }
                need(30 + max(230, CGFloat(min(items.count, 4)) * 54))
                text(heading, margin, y, width * 0.6, 16, ink, bold: true)
                text(T("\(items.count) 項"), margin + width * 0.6, y + 3, width * 0.4, 11, muted, align: .right)
                y += 30
                donut(items, center: CGPoint(x: margin + 115, y: y + 110), label: totalLabel,
                      total: MoneyFormat.text(sum), tone: tone)
                var donutEnd: CGFloat? = y + 230
                let left = margin + 250, barWidth = width - 250
                for (index, item) in items.enumerated() {
                    if y + 54 > bottom { newPage(); donutEnd = nil }
                    let color = hex(swatches[index % swatches.count])
                    swatch(item.icon, color, at: CGPoint(x: left, y: y))
                    text(item.name, left + 34, y + 3, barWidth - 110, 12, ink, bold: true)
                    text(String(format: "%.1f%%", item.ratio * 100), left + barWidth - 70, y + 3, 70, 12, muted, align: .right)
                    bar(left, y + 28, barWidth, item.ratio, color)
                    text(MoneyFormat.text(item.amount), left, y + 38, barWidth / 2, 11, tone)
                    if let count = item.count {
                        text(T("\(count) 筆"), left + barWidth / 2, y + 38, barWidth / 2, 11, muted, align: .right)
                    }
                    y += 54
                }
                if let donutEnd { y = max(y, donutEnd) }
                y += gap
            }
            pair(T("收入分析"), T("收入合計"), incomes.items, incomes.total, income)
            pair(T("支出分析"), T("支出合計"), expenses.items, expenses.total, expense)

            // Budget cards, two across.
            if !budgets.isEmpty {
                need(30 + 82)
                text(T("預算達成"), margin, y, width, 16, ink, bold: true)
                y += 30
                let half = (width - 10) / 2
                for start in stride(from: 0, to: budgets.count, by: 2) {
                    need(82)
                    for (column, card) in budgets[start..<min(start + 2, budgets.count)].enumerated() {
                        let x = margin + CGFloat(column) * (half + 10)
                        let ratio = card.budget > 0 ? Double(card.spent) / Double(card.budget) : 0
                        let color = card.spent > card.budget ? hex(0xFA5252) : hex(0x4DABF7)
                        box(CGRect(x: x, y: y, width: half, height: 74), radius: 14, fill: .white, border: line)
                        swatch(card.icon, color, at: CGPoint(x: x + 10, y: y + 9))
                        text(card.name, x + 42, y + 12, half - 110, 12, ink, bold: true)
                        text("\(Int((ratio * 100).rounded()))%", x + half - 64, y + 12, 52, 12, muted, align: .right)
                        bar(x + 10, y + 41, half - 20, ratio, color)
                        text(T("已花 \(MoneyFormat.text(card.spent))"), x + 10, y + 54, half / 2, 10.5, expense)
                        text(T("預算 \(MoneyFormat.text(card.budget))"), x + half / 2, y + 54, half / 2 - 10, 10.5,
                             ink, align: .right)
                    }
                    y += 82
                }
                y += gap - 8
            }

            pair(T("帳戶占比"), T("帳戶合計"), accounts, cashTotal, ink)

            // Detail table
            if !rows.isEmpty {
                let widths: [CGFloat] = [76, 42, 110, 110, 100, width - 438]
                let headings = [T("日期"), T("類型"), T("分類"), T("帳戶"), T("金額"), T("備註")]
                func tableHead() {
                    box(CGRect(x: margin, y: y, width: width, height: 28), radius: 8, fill: track)
                    var x = margin
                    for (index, heading) in headings.enumerated() {
                        text(heading, x + 6, y + 7, widths[index] - 12, 11, muted, bold: true,
                             align: index == 4 ? .right : .left)
                        x += widths[index]
                    }
                    y += 32
                }
                need(30 + 32 + 26)
                text(T("交易明細"), margin, y, width / 2, 16, ink, bold: true)
                text(T("\(rows.count) 筆"), margin + width / 2, y + 3, width / 2, 11, muted, align: .right)
                y += 30
                tableHead()
                let types: [TransactionKind: String] = [.income: T("收入"), .expense: T("支出"),
                                                        .transfer: T("轉帳"), .adjust: T("調整")]
                for tx in rows {
                    if y + 26 > bottom { newPage(); tableHead() }
                    let tone = tx.kind == .income ? income : tx.kind == .expense ? expense : ink
                    let category = tx.categoryId.isEmpty ? "—" : store.name(ofCategory: tx.categoryId)
                    var account = store.name(ofAccount: tx.accountId)
                    if let peer = tx.peerAccountId { account += " → " + store.name(ofAccount: peer) }
                    let cells = [tx.dayKey, types[tx.kind] ?? "", category, account, MoneyFormat.text(tx.amountMinor),
                                 tx.note.isEmpty ? "—" : tx.note]
                    var x = margin
                    for (index, cell) in cells.enumerated() {
                        text(cell, x + 6, y + 4, widths[index] - 12, 11, index == 4 ? tone : ink,
                             align: index == 4 ? .right : .left)
                        x += widths[index]
                    }
                    box(CGRect(x: margin, y: y + 24, width: width, height: 0.5), radius: 0, fill: line)
                    y += 26
                }
            }
            return number
        }

        do {
            var pages = 0
            _ = UIGraphicsPDFRenderer(bounds: paper).pdfData { pages = render($0, total: 0) }
            try UIGraphicsPDFRenderer(bounds: paper).writePDF(to: url) { _ = render($0, total: pages) }
            return url
        } catch {
            return nil
        }
    }
}
