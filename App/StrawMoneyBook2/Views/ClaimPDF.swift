import PDFKit
import SwiftUI
import UIKit
import StrawCore

/// 匯出前的預覽，右上角分享。
struct ClaimPreview: View {
    let url: URL

    @Environment(\.dismiss) private var dismiss
    @State private var sharing = false

    private struct Document: UIViewRepresentable {
        let url: URL
        func makeUIView(context: Context) -> PDFView {
            let view = PDFView()
            view.autoScales = true
            view.document = PDFDocument(url: url)
            return view
        }
        func updateUIView(_ view: PDFView, context: Context) {}
    }

    var body: some View {
        NavigationView {
            Document(url: url)
                .navigationTitle(T("匯出"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(T("關閉")) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button(T("分享檔案")) { sharing = true } }
                }
                .sheet(isPresented: $sharing) { ShareSheet(url: url) }
        }
        .navigationViewStyle(.stack)
    }
}

/// 請款單 PDF with the layout and colours of SMB `claim-sheet-pdf.service.js`.
/// Drawn as text and shapes (SMB rasterises the page), so it stays sharp, small and selectable.
enum ClaimPDF {
    /// SMB lays the page out in CSS pixels; A4 is three quarters of that in points.
    private static let page = CGSize(width: 794, height: 1123)
    private static let scale: CGFloat = 0.75
    private static let margin: CGFloat = 34
    private static var width: CGFloat { page.width - margin * 2 }
    private static let gap: CGFloat = 14
    private static let bottom: CGFloat = 1123 - 34

    private static func hex(_ value: UInt32, _ alpha: CGFloat = 1) -> UIColor {
        UIColor(red: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255, alpha: alpha)
    }
    private static let ink = hex(0x0F172A), slate = hex(0x475569), muted = hex(0x64748B), blue = hex(0x2563EB)
    private static let line = hex(0x94A3B8, 0.24)

    // MARK: Text

    private static func attributes(_ size: CGFloat, _ color: UIColor, bold: Bool = false,
                                   align: NSTextAlignment = .left, kern: CGFloat = 0) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.alignment = align
        style.lineSpacing = 2
        return [.font: UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular), .foregroundColor: color,
                .paragraphStyle: style, .kern: kern]
    }

    private static func height(_ text: String, _ width: CGFloat, _ attributes: [NSAttributedString.Key: Any]) -> CGFloat {
        ceil((text as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                             options: .usesLineFragmentOrigin, attributes: attributes,
                                             context: nil).height)
    }

    @discardableResult
    private static func draw(_ text: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat,
                             _ attributes: [NSAttributedString.Key: Any]) -> CGFloat {
        let h = height(text, width, attributes)
        (text as NSString).draw(with: CGRect(x: x, y: y, width: width, height: h),
                                options: .usesLineFragmentOrigin, attributes: attributes, context: nil)
        return h
    }

    // MARK: Shapes

    private static func box(_ rect: CGRect, radius: CGFloat, fill: UIColor, to: UIColor? = nil,
                            border: UIColor? = nil) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let path = UIBezierPath(roundedRect: rect, cornerRadius: radius)
        context.saveGState()
        path.addClip()
        if let to, let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                             colors: [fill.cgColor, to.cgColor] as CFArray, locations: nil) {
            context.drawLinearGradient(gradient, start: rect.origin, end: CGPoint(x: rect.maxX, y: rect.maxY),
                                       options: [])
        } else {
            fill.setFill()
            path.fill()
        }
        context.restoreGState()
        if let border {
            border.setStroke()
            path.lineWidth = 1
            path.stroke()
        }
    }

    private static func background() {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        box(CGRect(origin: .zero, size: page), radius: 0, fill: .white, to: hex(0xF8FAFC))
        // SMB's 10% blue glow. PDF gradients drop alpha, so both stops are already blended onto white.
        let colors = [hex(0xECF3FE).cgColor, hex(0xFEFEFF).cgColor] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: nil) {
            context.drawRadialGradient(gradient, startCenter: CGPoint(x: page.width, y: 0), startRadius: 0,
                                       endCenter: CGPoint(x: page.width, y: 0), endRadius: 320, options: [])
        }
    }

    // MARK: Content

    private struct Content {
        let title: String
        let status: String
        let counterparty: String
        let updated: String
        let note: String
        let total: String
        let paid: String
        let remaining: String
        let hasPaid: Bool
        let partial: Bool
        let payments: [(String, String, String)]
        let rows: [Row]
    }

    /// One table row, or the continuation of a long note.
    private struct Row {
        var index: String
        var title: String
        var type: String
        var category: String
        var source: String
        var date: String
        var amount: String
        var settled: String
        var remaining: String
        var note: String
        var continuation = false
    }

    private static func money(_ minor: MinorAmount) -> String {
        let formatter = NumberFormatter()
        formatter.locale = AppLanguage.locale
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = max(0, minor) % 100 == 0 ? 0 : 2
        formatter.maximumFractionDigits = 2
        return formatter.string(from: NSNumber(value: Double(max(0, minor)) / 100)) ?? "0"
    }

    private static func date(_ key: String?) -> String { key?.replacingOccurrences(of: "-", with: "/") ?? "-" }

    @MainActor
    private static func content(_ sheet: ClaimSheet, store: BookStore) -> Content {
        let items = store.book.claimItems(sheet)
        let paid = store.book.claimPaid(sheet)
        let rows = items.enumerated().map { index, item in
            Row(index: String(format: "%02d", index + 1), title: item.displayTitle, type: item.typeLabel,
                category: store.claimCategoryName(item), source: item.sourceLabel, date: date(item.dayKey),
                amount: money(item.amountMinor), settled: money(item.settledMinor),
                remaining: money(item.remainingMinor), note: item.note)
        }
        return Content(
            title: sheet.title, status: claimStatusLabel(sheet, store.book), counterparty: sheet.counterparty ?? "-",
            updated: date(sheet.updatedDay ?? sheet.createdDay), note: sheet.note ?? "",
            total: money(store.book.claimTotal(sheet)), paid: money(paid),
            remaining: money(store.book.claimRemaining(sheet)), hasPaid: paid > 0,
            partial: items.contains { $0.settledMinor > 0 } && store.book.claimRemaining(sheet) > 0,
            payments: (sheet.payments ?? []).map {
                let account = store.name(ofAccount: $0.accountId)
                return (date($0.dayKey), account.isEmpty ? T("未指定帳戶") : account, money($0.amountMinor))
            },
            rows: rows)
    }

    // MARK: Header blocks (each draws at `y` and returns the next free y)

    private static func firstHeader(_ c: Content) -> CGFloat {
        var y = margin
        let inner = width - 40
        let hint = T("匯入報銷備註與手動代收項目均已納入此 PDF。")
        let titleHeight = height(c.title, inner, attributes(28, ink, bold: true))
        let heroHeight = 18 + 16 + 8 + titleHeight + 10 + height(hint, inner, attributes(12, slate)) + 18
        box(CGRect(x: margin, y: y, width: width, height: heroHeight), radius: 24, fill: hex(0xEFF6FF), to: .white,
            border: line)
        var inside = y + 18
        inside += draw(T("請款單"), margin + 20, inside, inner, attributes(11, blue, kern: 1.5)) + 8
        inside += draw(c.title, margin + 20, inside, inner, attributes(28, ink, bold: true)) + 10
        draw(hint, margin + 20, inside, inner, attributes(12, slate))
        y += heroHeight + gap

        let third = (width - 20) / 3
        let metrics: [(String, String, UIColor, UIColor, UIColor, UIColor)] = [
            (T("請款淨額"), c.total, ink, hex(0x1E293B), .clear, hex(0xF8FAFC)),
            (T("已入帳"), c.paid, hex(0xECFDF5), .white, hex(0x10B981, 0.28), ink),
            (T("剩餘未收"), c.remaining, hex(0xFFFBEB), .white, hex(0xF59E0B, 0.28), ink),
        ]
        for (i, m) in metrics.enumerated() {
            let x = margin + CGFloat(i) * (third + 10)
            box(CGRect(x: x, y: y, width: third, height: 76), radius: 18, fill: m.2, to: m.3, border: m.4)
            draw(m.0, x + 16, y + 14, third - 32, attributes(11, i == 0 ? hex(0xF8FAFC, 0.72) : muted))
            draw(m.1, x + 16, y + 36, third - 32, attributes(22, m.5, bold: true))
        }
        y += 76 + gap

        let half = (width - 10) / 2
        let cards = [(T("狀態"), c.status), (T("請款對象"), c.counterparty), (T("更新時間"), c.updated),
                     (T("項目數"), "\(c.rows.count)")]
        for (i, card) in cards.enumerated() {
            let x = margin + CGFloat(i % 2) * (half + 10)
            let top = y + CGFloat(i / 2) * 68
            box(CGRect(x: x, y: top, width: half, height: 58), radius: 18, fill: .white, border: line)
            draw(card.0, x + 14, top + 11, half - 28, attributes(11, muted))
            draw(card.1, x + 14, top + 31, half - 28, attributes(13, ink, bold: true))
        }
        y += 58 + 68 + gap

        // The summary has one page; a very long note or list is cut there, the totals stay complete.
        let short = c.note.split(separator: "\n", omittingEmptySubsequences: false).prefix(6).joined(separator: "\n").prefix(240)
        let note = short.count < c.note.count ? short + "…" : c.note
        if !note.isEmpty {
            let h = 12 + 16 + 6 + height(note, width - 28, attributes(13, ink)) + 12
            box(CGRect(x: margin, y: y, width: width, height: h), radius: 18, fill: .white, border: line)
            draw(T("備註"), margin + 14, y + 12, width - 28, attributes(11, muted))
            draw(note, margin + 14, y + 34, width - 28, attributes(13, ink))
            y += h + gap
        }

        if c.hasPaid || !c.payments.isEmpty {
            let rowHeight: CGFloat = 32
            let listed = Array(c.payments.suffix(8))
            let hidden = c.payments.count - listed.count
            let h = 12 + 20 + 8 + rowHeight * CGFloat(max(1, listed.count) + (hidden > 0 ? 2 : 1)) + 12
            box(CGRect(x: margin, y: y, width: width, height: h), radius: 18, fill: .white, border: line)
            draw(T("入帳紀錄"), margin + 14, y + 12, width - 28, attributes(14, ink, bold: true))
            var top = y + 40
            let inner = width - 28 - 24
            let widths = [1.4, 1, 1.2].map { (inner - 20) * CGFloat($0) / 3.6 }
            func paymentRow(_ values: [String], head: Bool) {
                box(CGRect(x: margin + 14, y: top, width: width - 28, height: rowHeight), radius: head ? 8 : 0,
                    fill: head ? hex(0xF1F5F9) : .white)
                var x = margin + 26
                for (i, value) in values.enumerated() {
                    draw(value, x, top + 9, widths[i],
                         attributes(head ? 11 : 12, ink, bold: head || i == 2, align: i == 2 ? .right : .left))
                    x += widths[i] + 10
                }
                top += rowHeight
            }
            paymentRow([T("入帳時間"), T("帳戶"), T("入帳金額")], head: true)
            if c.payments.isEmpty {
                draw(T("尚無入帳紀錄"), margin + 26, top + 9, inner, attributes(12, muted))
            }
            if hidden > 0 {
                draw(T("另有較早的 \(hidden) 筆入帳"), margin + 26, top + 9, inner, attributes(12, muted))
                top += rowHeight
            }
            for payment in listed { paymentRow([payment.0, payment.1, payment.2], head: false) }
            y += h + gap
        }
        return y
    }

    private static func continuationHeader(_ c: Content) -> CGFloat {
        let left = width - 40 - 230
        let titleHeight = height(c.title, left, attributes(22, ink, bold: true))
        let h = max(18 + 16 + 8 + titleHeight + 18, 92)
        box(CGRect(x: margin, y: margin, width: width, height: h), radius: 24, fill: .white, border: line)
        draw(T("請款單明細"), margin + 20, margin + 18, left, attributes(11, blue, kern: 1.5))
        draw(c.title, margin + 20, margin + 42, left, attributes(22, ink, bold: true))
        let x = margin + width - 250
        for (i, pair) in [(T("請款淨額"), c.total), (T("已入帳"), c.paid), (T("剩餘未收"), c.remaining)].enumerated() {
            let top = margin + 18 + CGFloat(i) * 20
            draw(pair.0, x, top, 110, attributes(12, slate, align: .right))
            draw(pair.1, x + 114, top, 116, attributes(12, ink, bold: true, align: .right))
        }
        return margin + h + gap
    }

    // MARK: Table

    private static let tableWidth: CGFloat = 794 - 34 * 2 - 32
    /// Panel padding + heading + table head.
    private static let panelTop: CGFloat = 14 + 40 + 10 + 34

    private static func columns(_ partial: Bool) -> [CGFloat] {
        // Same proportions as SMB's grid templates.
        let fixed: [CGFloat?] = partial ? [36, nil, nil, 78, 72, 72, 72] : [46, nil, nil, nil, 98, 94]
        let fractions: [CGFloat] = partial ? [2, 1] : [2.25, 1.15, 1.3]
        let free = tableWidth - 28 - fixed.compactMap { $0 }.reduce(0, +) - 12 * CGFloat(fixed.count - 1)
        var next = 0
        return fixed.map { width in
            if let width { return width }
            defer { next += 1 }
            return free * fractions[next] / fractions.reduce(0, +)
        }
    }

    private static func rowHeight(_ row: Row, partial: Bool) -> CGFloat {
        let widths = columns(partial)
        var h = height(row.title, widths[1], attributes(13, ink, bold: true)) + 4
            + height(row.type, widths[1], attributes(11, muted))
        if !row.continuation {
            h = max(h, height(row.category, widths[2], attributes(13, ink)))
        }
        if !row.note.isEmpty {
            h += 8 + 8 + 14 + 6 + height(row.note, tableWidth - 48, attributes(13, ink)) + 8
        }
        return h + 20
    }

    private static func drawRow(_ row: Row, x: CGFloat, y: CGFloat, partial: Bool) {
        let widths = columns(partial)
        var left = x + 14
        let starts: [CGFloat] = widths.map { w in
            defer { left += w + 12 }
            return left
        }
        let top = y + 10
        draw(row.index, starts[0], top, widths[0], attributes(12, blue, bold: true))
        var below = top + draw(row.title, starts[1], top, widths[1], attributes(13, ink, bold: true)) + 4
        below += draw(row.type, starts[1], below, widths[1], attributes(11, muted))
        if !row.continuation {
            let categoryBottom = top + draw(row.category, starts[2], top, widths[2], attributes(13, ink))
            if partial {
                draw(row.date, starts[3], top, widths[3], attributes(12, ink))
                draw(row.amount, starts[4], top, widths[4], attributes(13, ink, bold: true, align: .right))
                draw(row.settled, starts[5], top, widths[5], attributes(12, hex(0x047857), align: .right))
                draw(row.remaining, starts[6], top, widths[6], attributes(12, hex(0xB45309), align: .right))
            } else {
                draw(row.source, starts[3], top, widths[3], attributes(13, ink))
                draw(row.date, starts[4], top, widths[4], attributes(13, ink))
                draw(row.amount, starts[5], top, widths[5], attributes(14, ink, bold: true, align: .right))
            }
            below = max(below, categoryBottom)
        }
        if !row.note.isEmpty {
            let label = row.continuation ? T("報銷備註（續）") : T("報銷備註")
            let h = 8 + 14 + 6 + height(row.note, tableWidth - 48, attributes(13, ink)) + 8
            box(CGRect(x: x + 14, y: below + 8, width: tableWidth - 28, height: h), radius: 12,
                fill: hex(row.continuation ? 0xEEF2FF : 0xEFF6FF))
            draw(label, x + 24, below + 16, tableWidth - 48, attributes(11, muted))
            draw(row.note, x + 24, below + 36, tableWidth - 48, attributes(13, ink))
        }
    }

    /// Cuts a note that cannot fit in `room` and returns the rest as a continuation row.
    private static func split(_ row: Row, room: CGFloat, partial: Bool) -> (Row, Row)? {
        let characters = Array(row.note)
        var low = 0, high = characters.count
        while low < high {
            let mid = (low + high + 1) / 2
            var part = row
            part.note = String(characters[..<mid])
            if rowHeight(part, partial: partial) <= room { low = mid } else { high = mid - 1 }
        }
        guard low > 0, low < characters.count else { return nil }
        var head = row, tail = row
        head.note = String(characters[..<low])
        tail.note = String(characters[low...])
        tail.continuation = true
        return (head, tail)
    }

    private static func drawPanel(_ c: Content, rows: [Row], at y: CGFloat) {
        let heights = rows.map { rowHeight($0, partial: c.partial) }
        let body = rows.isEmpty ? 44 : heights.reduce(0, +)
        box(CGRect(x: margin, y: y, width: width, height: panelTop + body + 16), radius: 22, fill: .white, border: line)
        draw(T("請款單明細"), margin + 16, y + 14, tableWidth - 120, attributes(11, muted))
        draw(c.title, margin + 16, y + 30, tableWidth - 120, attributes(18, ink, bold: true))
        draw(T("項目數：\(c.rows.count)"), margin + 16 + tableWidth - 120, y + 32, 120,
             attributes(12, hex(0x1E293B), bold: true, align: .right))

        let x = margin + 16
        var top = y + 14 + 40 + 10
        box(CGRect(x: x, y: top, width: tableWidth, height: 34), radius: 10, fill: hex(0xE2E8F0))
        let titles = c.partial
            ? ["#", T("說明"), T("分類"), T("日期"), T("請款金額"), T("已請款"), T("剩餘")]
            : ["#", T("說明"), T("分類"), T("來源"), T("日期"), T("金額")]
        var left = x + 14
        for (i, w) in columns(c.partial).enumerated() {
            let right = c.partial ? i >= 4 : i == 5
            draw(titles[i], left, top + 10, w, attributes(11, hex(0x334155), bold: true, align: right ? .right : .left))
            left += w + 12
        }
        top += 34
        if rows.isEmpty { draw(T("尚未加入項目"), x + 14, top + 14, tableWidth - 28, attributes(13, muted)) }
        for (i, row) in rows.enumerated() {
            if i > 0 {
                hex(0xE2E8F0).setFill()
                UIRectFill(CGRect(x: x, y: top, width: tableWidth, height: 1))
            }
            drawRow(row, x: x, y: top, partial: c.partial)
            top += heights[i]
        }
    }

    // MARK: File

    @MainActor
    static func write(_ sheet: ClaimSheet, store: BookStore) -> URL? {
        let c = content(sheet, store: store)
        let name = c.title.components(separatedBy: CharacterSet(charactersIn: "\\/:*?\"<>|"))
            .joined(separator: "_").trimmingCharacters(in: .whitespacesAndNewlines)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(name.isEmpty ? "claim-sheet" : name)_\(sheet.id.prefix(8)).pdf")
        let bounds = CGRect(x: 0, y: 0, width: page.width * scale, height: page.height * scale)

        // Lay out first, so the pages can be numbered.
        var pages: [[Row]] = []
        var queue = c.rows
        repeat {
            // Header heights depend on text only, so measuring draws into a throwaway image.
            var start: CGFloat = 0
            UIGraphicsImageRenderer(size: page).image { _ in
                start = pages.isEmpty ? firstHeader(c) : continuationHeader(c)
            }
            var room = bottom - 18 - start - panelTop - 16
            var rows: [Row] = []
            while let row = queue.first {
                let h = rowHeight(row, partial: c.partial)
                if h <= room {
                    rows.append(row)
                    queue.removeFirst()
                    room -= h
                    continue
                }
                // Keep rows whole unless one cannot fit even on an empty continuation page.
                let fresh = bottom - 18 - margin - 110 - panelTop - 16
                if rows.isEmpty && !pages.isEmpty || h > fresh, let (head, tail) = split(row, room: room, partial: c.partial) {
                    rows.append(head)
                    queue[0] = tail
                } else if rows.isEmpty && !pages.isEmpty {
                    rows.append(queue.removeFirst())
                }
                break
            }
            pages.append(rows)
        } while !queue.isEmpty

        do {
            try UIGraphicsPDFRenderer(bounds: bounds).writePDF(to: url) { context in
                for (number, rows) in pages.enumerated() {
                    // A first page too full for any item holds only the summary.
                    context.beginPage()
                    context.cgContext.scaleBy(x: scale, y: scale)
                    background()
                    let start = number == 0 ? firstHeader(c) : continuationHeader(c)
                    if !rows.isEmpty || c.rows.isEmpty { drawPanel(c, rows: rows, at: start) }
                    draw("\(number + 1) / \(pages.count)", margin, page.height - 28, width,
                         attributes(11, muted, align: .center))
                }
            }
            return url
        } catch {
            return nil
        }
    }
}
