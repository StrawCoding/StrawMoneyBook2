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

    var body: some View {
        let anchor = picked ?? store.today
        let range = HomeFeed.range(mode, anchor: anchor, payDay: store.activePayDay)
        let result = store.breakdown(kind: kind, range: range)

        NavigationView {
            ZStack {
                theme.bg.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 12) {
                        Picker("期間", selection: $mode) {
                            Text("全部").tag(HomeFilterMode.all)
                            Text("年").tag(HomeFilterMode.year)
                            Text("月").tag(HomeFilterMode.month)
                        }
                        .pickerStyle(.segmented)
                        HStack {
                            step("chevron.left", "上一期", anchor, -1)
                            Spacer()
                            Text(HomeFeed.title(mode, anchor: anchor, payDay: store.activePayDay))
                                .fontWeight(.semibold).foregroundColor(theme.text)
                            Spacer()
                            step("chevron.right", "下一期", anchor, 1)
                        }
                        Picker("類型", selection: $kind) {
                            Text("支出").tag(CategoryKind.expense)
                            Text("收入").tag(CategoryKind.income)
                        }
                        .pickerStyle(.segmented)
                        Card { donut(result.total, result.shares) }
                        ForEach(Array(result.shares.enumerated()), id: \.element.id) { index, share in
                            NavigationLink(destination: CategoryDetailView(categoryId: share.categoryId, range: range)) {
                                row(share, color(index))
                            }
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("分析")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("PDF") {
                    let title = "\(kind == .expense ? "支出" : "收入")分析 \(HomeFeed.title(mode, anchor: anchor, payDay: store.activePayDay))"
                    let lines = [("合計", MoneyFormat.text(result.total))] + result.shares.map {
                        ("\(store.name(ofCategory: $0.categoryId))（\($0.count) 筆，\(String(format: "%.1f%%", $0.ratio * 100))）",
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
                Text(kind == .expense ? "支出" : "收入").font(.caption).foregroundColor(theme.muted)
                Text(MoneyFormat.text(total)).font(.title3.weight(.bold)).foregroundColor(theme.text)
                    .lineLimit(1).minimumScaleFactor(0.5).frame(maxWidth: 120)
            }
        }
        .frame(width: 180, height: 180)
        .padding(20)
        .frame(maxWidth: .infinity)
    }

    private func row(_ share: CategoryShare, _ tint: Color) -> some View {
        Card {
            HStack {
                Circle().fill(tint).frame(width: 10, height: 10)
                CategoryIcon(icon: store.icon(ofCategory: share.categoryId)).foregroundColor(tint).frame(width: 22)
                Text(store.name(ofCategory: share.categoryId)).foregroundColor(theme.text)
                Text("\(share.count) 筆").font(.caption).foregroundColor(theme.muted)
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
            $0.categoryId == categoryId && $0.includeInAnalysis != false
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
