import SwiftUI
import StrawCore

/// 分析，依 SMB `analysis.vue`：期間、支出／收入、圓環圖、分類占比（PDF 報表尚未移植）。
struct AnalysisView: View {
    @EnvironmentObject private var store: BookStore
    @Environment(\.theme) private var theme
    @State private var mode: HomeFilterMode = .month
    @State private var picked: CivilDate?
    @State private var kind: CategoryKind = .expense
    @State private var report: DataView.SharedFile?
    @State private var byAccount = false

    var body: some View {
        let anchor = picked ?? store.today
        let range = HomeFeed.range(mode, anchor: anchor, payDay: store.activePayDay)
        let result = byAccount
            ? store.book.accountBreakdown(ledgerId: store.activeLedgerId, kind: kind, range: range)
            : store.breakdown(kind: kind, range: range)
        let income = store.breakdown(kind: .income, range: range).total
        let expense = store.breakdown(kind: .expense, range: range).total
        let name: (String) -> String = { byAccount ? store.name(ofAccount: $0) : store.name(ofCategory: $0) }

        NavigationView {
            ZStack {
                theme.bg.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 12) {
                        Picker(T("期間"), selection: $mode) {
                            Text(T("全部")).tag(HomeFilterMode.all)
                            Text(T("年")).tag(HomeFilterMode.year)
                            Text(T("月")).tag(HomeFilterMode.month)
                        }
                        .pickerStyle(.segmented)
                        HStack {
                            step("chevron.left", T("上一期"), anchor, -1)
                            Spacer()
                            Text(L(HomeFeed.title(mode, anchor: anchor, payDay: store.activePayDay)))
                                .fontWeight(.semibold).foregroundColor(theme.text)
                            Spacer()
                            step("chevron.right", T("下一期"), anchor, 1)
                        }
                        Picker(T("類型"), selection: $kind) {
                            Text(T("支出")).tag(CategoryKind.expense)
                            Text(T("收入")).tag(CategoryKind.income)
                        }
                        .pickerStyle(.segmented)
                        Card {
                            HStack {
                                figure(T("收入"), income, theme.ok)
                                figure(T("支出"), expense, theme.danger)
                                figure(T("結餘"), income - expense, theme.text)
                            }
                        }
                        Picker(T("分析對象"), selection: $byAccount) {
                            Text(T("依分類")).tag(false)
                            Text(T("依帳戶")).tag(true)
                        }
                        .pickerStyle(.segmented)
                        Card { donut(result.total, result.shares) }
                        ForEach(Array(result.shares.enumerated()), id: \.element.id) { index, share in
                            if byAccount {
                                row(share, color(index), name: name(share.categoryId),
                                    icon: store.activeAccounts.first { $0.id == share.categoryId }.map(accountIcon) ?? "fa-wallet")
                            } else {
                                NavigationLink(destination: CategoryDetailView(categoryId: share.categoryId, range: range)) {
                                    row(share, color(index), name: name(share.categoryId),
                                        icon: store.icon(ofCategory: share.categoryId))
                                }
                            }
                        }
                        assetCards
                    }
                    .padding(16)
                }
            }
            .navigationTitle(T("分析"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("CSV") {
                    let rows = [[T("名稱"), T("筆數"), T("占比"), T("金額")]] + result.shares.map {
                        [name($0.categoryId), String($0.count), String(format: "%.1f%%", $0.ratio * 100),
                         String(format: "%.2f", Double($0.amountMinor) / 100)]
                    }
                    // Quoted, and a leading apostrophe keeps spreadsheets from running a name as a formula.
                    let text = rows.map { row in
                        row.map { cell in
                            let safe = cell.first.map { "=+@\t\r".contains($0) } == true ? "'" + cell : cell
                            return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
                        }.joined(separator: ",")
                    }.joined(separator: "\r\n")
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent("StrawMB-analysis.csv")
                    if (try? Data(("\u{FEFF}" + text).utf8).write(to: url, options: .atomic)) != nil {
                        report = DataView.SharedFile(url: url)
                    }
                }
                Button("PDF") {
                    let title = T("\(kind == .expense ? T("支出") : T("收入"))分析 \(L(HomeFeed.title(mode, anchor: anchor, payDay: store.activePayDay)))")
                    let lines = [(T("合計"), MoneyFormat.text(result.total))] + result.shares.map {
                        (T("\(name($0.categoryId))（\($0.count) 筆，\(String(format: "%.1f%%", $0.ratio * 100))）"),
                         MoneyFormat.text($0.amountMinor))
                    }
                    report = ReportPDF.write(title: title, lines: lines).map { DataView.SharedFile(url: $0) }
                }
            }
            .sheet(item: $report) { ShareSheet(url: $0.url) }
        }
        .navigationViewStyle(.stack)
    }

    private func step(_ icon: String, _ label: String, _ anchor: CivilDate, _ direction: Int) -> some View {
        Button {
            picked = HomeFeed.step(mode, anchor: anchor, payDay: store.activePayDay, by: direction)
        } label: {
            Image(systemName: icon).frame(width: 44, height: 32)
        }
        .disabled(mode == .all)
        .accessibilityLabel(label)
    }

    private func color(_ index: Int) -> Color {
        // SMB chart swatches.
        let swatches: [UInt32] = [0xff6b6b, 0xffa94d, 0xffd43b, 0x69db7c, 0x38d9a9, 0x4dabf7,
                                  0x748ffc, 0x9775fa, 0xcc5de8, 0xf06595, 0xa9e34b, 0x66d9e8]
        return Color(hex: swatches[index % swatches.count])
    }

    private func donut(_ total: MinorAmount, _ shares: [CategoryShare]) -> some View {
        var start = 0.0
        let slices = shares.enumerated().map { index, share -> (Int, Double, Double) in
            let slice = (index, start, min(1, start + share.ratio))
            start = slice.2
            return slice
        }
        return ZStack {
            Circle().stroke(theme.muted.opacity(0.2), lineWidth: 26)
            ForEach(slices, id: \.0) { slice in
                Circle().trim(from: CGFloat(slice.1), to: CGFloat(slice.2))
                    .stroke(color(slice.0), lineWidth: 26)
                    .rotationEffect(.degrees(-90))
            }
            VStack {
                Text(kind == .expense ? T("支出") : T("收入")).font(.caption).foregroundColor(theme.muted)
                Text(MoneyFormat.text(total)).font(.title3.weight(.bold)).foregroundColor(theme.text)
                    .lineLimit(1).minimumScaleFactor(0.5).frame(maxWidth: 120)
            }
        }
        .frame(width: 180, height: 180)
        .padding(20)
        .frame(maxWidth: .infinity)
    }

    private func figure(_ title: String, _ minor: MinorAmount, _ tint: Color) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.caption).foregroundColor(theme.muted)
            Text(MoneyFormat.text(minor)).foregroundColor(tint).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
    }

    /// 帳戶資產占比、信用卡與證券摘要 (current balances, not limited to the period).
    @ViewBuilder
    private var assetCards: some View {
        let cash = store.activeAccounts.filter { $0.accountKind != .credit && $0.countsInAssets }
            .map { ($0.name, store.baseBalance(of: $0)) }.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }
        let total = cash.reduce(MinorAmount(0)) { $0 + $1.1 }
        if total > 0 {
            summary(T("帳戶資產占比"), cash.map {
                ($0.0, T("\(String(format: "%.1f%%", Double($0.1) / Double(total) * 100))　\(MoneyFormat.text($0.1))"))
            })
        }
        let card = cardLines
        if !card.isEmpty { summary(T("信用卡"), card) }
        let lines = securityLines
        if !lines.isEmpty { summary(T("證券"), lines) }
    }

    private var cardLines: [(String, String)] {
        let cards: [Account] = store.activeAccounts.filter { $0.accountKind == .credit }
        if cards.isEmpty { return [] }
        var debt: MinorAmount = 0
        var limit: MinorAmount = 0
        var limited: MinorAmount = 0
        for card in cards {
            let balance: MinorAmount = store.baseBalance(of: card)
            if balance < 0 { debt -= balance }
            if let value = card.creditLimitMinor, value > 0 {
                limit += value
                limited += max(0, -balance)
            }
        }
        var lines: [(String, String)] = [(T("總欠款"), MoneyFormat.text(debt))]
        if limit > 0 {
            lines.append((T("平均額度使用率"), "\(Int((Double(limited) / Double(limit) * 100).rounded()))%"))
        }
        return lines
    }

    private var securityLines: [(String, String)] {
        let positions: [SecurityPosition] = (store.book.holdings ?? [])
            .filter { $0.ledgerId == store.activeLedgerId }
            .map { $0.position(includeScheduled: true, costMode: store.book.securitiesCostMode ?? false) }
        if positions.isEmpty { return [] }
        var invested: MinorAmount = 0, value: MinorAmount = 0, delta: MinorAmount = 0
        for position in positions {
            invested += position.investedMinor
            value += position.displayValueMinor
            delta += position.deltaMinor
        }
        return [(T("投入成本"), MoneyFormat.text(invested)), (T("目前價值"), MoneyFormat.text(value)),
                (T("損益"), MoneyFormat.text(delta))]
    }

    private func summary(_ title: String, _ lines: [(String, String)]) -> some View {
        Card {
            VStack(spacing: 8) {
                Text(title).font(.headline).foregroundColor(theme.text).frame(maxWidth: .infinity, alignment: .leading)
                ForEach(lines.indices, id: \.self) { index in
                    HStack {
                        Text(lines[index].0).foregroundColor(theme.muted)
                        Spacer()
                        Text(lines[index].1).foregroundColor(theme.text).monospacedDigit()
                    }
                    .font(.subheadline)
                }
            }
        }
    }

    private func row(_ share: CategoryShare, _ tint: Color, name: String, icon: String) -> some View {
        Card {
            HStack {
                Circle().fill(tint).frame(width: 10, height: 10)
                CategoryIcon(icon: icon).foregroundColor(tint).frame(width: 22)
                Text(name).foregroundColor(theme.text)
                Text(T("\(share.count) 筆")).font(.caption).foregroundColor(theme.muted)
                Spacer()
                Text(String(format: "%.1f%%", share.ratio * 100)).font(.footnote).foregroundColor(theme.muted)
                Text(MoneyFormat.text(share.amountMinor)).foregroundColor(theme.text).monospacedDigit()
            }
        }
    }
}

/// 分類明細（SMB `AnalysisCategoryDetailPage.vue`）。
struct CategoryDetailView: View {
    let categoryId: String
    let range: DayRange

    @EnvironmentObject private var store: BookStore
    @Environment(\.theme) private var theme
    @State private var editing: StrawCore.Transaction?

    var body: some View {
        let rows = store.transactions(in: range).filter {
            $0.includeInAnalysis != false && (categoryId.hasPrefix(addonSharePrefix)
                ? AddonNote.items($0.note).contains { $0.minor > 0 && addonSharePrefix + $0.label == categoryId }
                : $0.categoryId == categoryId)
        }
        ZStack {
            theme.bg.ignoresSafeArea()
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(rows) { tx in
                        Button { editing = tx } label: { TransactionCard(tx: tx) }
                    }
                }
                .padding(16)
            }
        }
        .navigationTitle(store.name(ofCategory: categoryId))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { EntryView(editing: $0) }
    }
}
