import Foundation

/// Where the reading of the debit card statement stands: the periods still to ask for, when to
/// load the page again, and what has been read so far.
public struct CardSync {
    /// A try that has brought nothing after this long loads the page again.
    public static let timeout: TimeInterval = 30
    public static let reloads = 2

    public let ranges: [Int]
    /// The period being read (the value of the page's own option).
    public private(set) var range: Int
    /// The query was sent the ordinary way; the answer is read from the page.
    public private(set) var submitted = false
    /// Steps spent on the current query.
    public private(set) var tries = 0
    /// Times the statement page was asked for, for the period being read.
    public private(set) var opens = 0
    /// The next step loads the statement page again.
    public private(set) var reload = false
    public private(set) var retries = 0
    /// The bank said it is busy: nothing is asked until the page is loaded again.
    public private(set) var busy = false
    /// The bank refused because the page already shows the period asked for.
    private var shown = false
    /// The wait has been restarted by a send in this try.
    private var restarted = false
    /// When the current try began.
    public private(set) var started: Date?
    /// Purchases on the page at the last look.
    private var seen = 0
    /// Looks since the answer showed, and looks in a row with the same number of purchases.
    private var looks = 0, unchanged = 0
    /// The bank said in a message that the period has nothing.
    public private(set) var saidEmpty = false
    /// Looks in a row at a loaded page saying there is nothing, and looks at one still loading.
    private var emptyLooksSeen = 0, loadingLooks = 0
    /// Looks in a row at a statement page without its form.
    private var formless = 0
    /// The latest purchase day in the current period (1); nil when it was not read or had no lines.
    /// An empty answer is no proof that it was read.
    public private(set) var currentLatest: String?
    /// Some period could not be read.
    public private(set) var failed = false
    /// Looks at an answer without a purchase before it is believed: the lines may still be coming.
    static let emptyLooks = 8
    /// The tables of every period read so far.
    private var read: [[[String]]] = []

    /// `ranges` in the order they are asked for; never empty.
    public init(ranges: [Int]) {
        self.ranges = ranges.isEmpty ? [0] : ranges
        range = self.ranges[0]
    }

    public func overdue(now: Date = Date()) -> Bool {
        started.map { now.timeIntervalSince($0) > Self.timeout } ?? false
    }

    public mutating func begin(now: Date = Date()) {
        if started == nil { started = now }
    }

    public mutating func step() { tries += 1 }

    public mutating func opened() { (opens, reload, formless) = (opens + 1, false, 0) }

    public mutating func sent(now: Date = Date()) {
        (submitted, tries, seen, looks, unchanged) = (true, 0, 0, 0, 0)
        // The query may follow a background request that took most of the wait; it gets its own,
        // once per try, so that a page refusing again and again still runs out.
        if !restarted { (restarted, started) = (true, now) }
    }

    /// Loads the page again in a few seconds, counted as one of the reloads.
    public mutating func hold(now: Date = Date()) {
        busy = true
        started = now.addingTimeInterval(5 - Self.timeout)
    }

    /// Whether a page or a message of the bank says that there is nothing. The same words are in the
    /// scripts that look at the pages.
    public static func saysNothing(_ text: String) -> Bool {
        text.split(whereSeparator: \.isNewline).contains { line in
            // The bank may write 查 無 資 料; a longer line is an explanation, not an answer.
            let words = String(line.unicodeScalars.filter { ("一"..."龥").contains($0) }.map(Character.init))
            return words.count <= 20 && words.range(of: "查無.{0,8}(資料|紀錄|記錄|明細|交易)|沒有(符合.{0,6}|任何|相關)?(資料|紀錄|記錄|交易|明細)", options: .regularExpression) != nil
                && words.range(of: "(若|如|倘)(果|有|您)?(查無|沒有)", options: .regularExpression) == nil
        }
    }

    /// The page is visibly loading: the wait goes on, for a minute at most and less after a reload.
    /// False when it has gone on for too long.
    public mutating func stillLoading(now: Date = Date()) -> Bool {
        guard !busy, loadingLooks < (retries == 0 ? 40 : 10) else { return false }
        loadingLooks += 1
        started = max(started ?? now, now.addingTimeInterval(15 - Self.timeout))
        return true
    }

    public mutating func bankSaidEmpty() { saidEmpty = true }

    /// The statement page is loaded but has no form on it, as after an empty answer: asked for again
    /// shortly rather than waited for.
    public mutating func withoutForm() {
        formless += 1
        if formless >= 2, opens == 0 { reload = true }
    }

    /// Gives up on this period and goes on to the next with one reload less; false when there is none.
    public mutating func skip() -> Bool {
        failed = true
        guard take([]) else { return false }
        (reload, retries) = (true, Self.reloads - 1)
        return true
    }

    public mutating func pageAlreadyShown() { shown = true }

    /// A page that already shows the period has to be loaded afresh before it takes the query.
    public mutating func reloadShown() -> Bool {
        guard shown else { return false }
        (shown, submitted, opens, reload) = (false, false, 0, true)
        return true
    }

    /// Starts the period over on a freshly loaded page; false when there have been enough tries.
    public mutating func retry(now: Date = Date()) -> Bool {
        guard retries < Self.reloads else { return false }
        retries += 1
        restarted = false
        (busy, shown, submitted, tries, opens, reload, started) = (false, false, false, 0, 0, true, now)
        (saidEmpty, formless, emptyLooksSeen, loadingLooks) = (false, 0, 0, 0)
        (seen, looks, unchanged) = (0, 0, 0)
        return true
    }

    /// HuaNan closes the debit card statement inquiry on the first of every month.
    public static func isClosed(on day: CivilDate) -> Bool { day.day == 1 }

    /// The first day of the statement period `day` is in: a new one starts on the second of a month.
    public static func periodStart(on day: CivilDate) -> CivilDate {
        if day.day >= 2 { return CivilDate(year: day.year, month: day.month, day: 2) }
        return day.month == 1 ? CivilDate(year: day.year - 1, month: 12, day: 2)
            : CivilDate(year: day.year, month: day.month - 1, day: 2)
    }

    /// The periods to ask for: the picked ones, and both unposted (0) and current (1) when the
    /// statement was last read before this period began, as what was unposted then may have moved.
    public static func ranges(picked: [Int], lastRead: CivilDate?, today: CivilDate) -> [Int] {
        if let lastRead, lastRead >= periodStart(on: today) { return picked.sorted() }
        return Set(picked).union([0, 1]).sorted()
    }

    private static func purchases(_ tables: [[[String]]], today: CivilDate? = nil) -> [BankRow] {
        BankRow.huaNan(tables: tables, today: today).filter { $0.summary.hasPrefix("刷卡") }
    }

    public static func purchaseCount(_ tables: [[[String]]]) -> Int { purchases(tables).count }

    /// Whether the current period can be left out until the next one begins: it showed purchases from
    /// the chosen day on. With only older ones, what the user is waiting for may still come.
    public func currentReached(_ since: String) -> Bool { currentLatest.map { $0 >= since } ?? false }

    /// Whether the page being watched has finished answering. A statement's column names show before
    /// its lines do: lines count once they stop arriving, and having none only after a wait that
    /// starts when the answer does.
    public mutating func ready(_ tables: [[[String]]], saysEmpty: Bool, loading: Bool = false,
                               now: Date = Date()) -> Bool {
        let count = Self.purchaseCount(tables)
        let headed = BankRow.hasCardStatement(tables: tables)
        // Nothing is concluded from a page that is still loading.
        if loading, stillLoading(now: now) {
            (seen, looks, unchanged, emptyLooksSeen) = (0, 0, 0, 0)
            return false
        }
        // Loading for too long without a word: left to run out and be tried again, not taken as empty.
        if loading, count == 0, !saysEmpty { return false }
        // Loaded, and the bank says there is nothing: the whole answer, looked at once more.
        emptyLooksSeen = count == 0 && saysEmpty ? emptyLooksSeen + 1 : 0
        if emptyLooksSeen >= 2 { return true }
        guard count > 0 || headed else {
            (seen, looks, unchanged) = (0, 0, 0)
            return false
        }
        // A slow answer leaves the lines the full time to arrive.
        if looks == 0 { started = max(started ?? now, now.addingTimeInterval(-5)) }
        looks += 1
        unchanged = count == seen ? unchanged + 1 : 0
        seen = count
        return count > 0 ? unchanged >= 2 : looks >= Self.emptyLooks
    }

    /// One period's answer; false when that was the last period.
    public mutating func take(_ tables: [[[String]]], today: CivilDate? = nil) -> Bool {
        if range == 1 { currentLatest = Self.purchases(tables, today: today).map(\.dayKey).max() }
        read += unseen(tables)
        (submitted, tries, opens, reload, retries) = (false, 0, 0, false, 0)
        (busy, shown, restarted, started) = (false, false, false, nil)
        (saidEmpty, formless, emptyLooksSeen, loadingLooks) = (false, 0, 0, 0)
        (seen, looks, unchanged) = (0, 0, 0)
        guard let next = ranges.first(where: { $0 > range }) else { return false }
        range = next
        return true
    }

    /// A period may answer with lines another one already gave (the same page again, or an overlap):
    /// a line equal in everything but its number is that line.
    private func unseen(_ tables: [[[String]]]) -> [[[String]]] {
        func key(_ row: [String], without number: Int?) -> [String] {
            row.indices.filter { $0 != number }.map { row[$0].split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        }
        var left: [[String]: Int] = [:]
        for table in read {
            guard let start = BankRow.cardHeader(table) else { continue }
            let number = BankRow.column(table[start], ["No.", "序號"])
            for row in table.dropFirst(start + 1) { left[key(row, without: number), default: 0] += 1 }
        }
        return tables.map { table in
            guard let start = BankRow.cardHeader(table) else { return table }
            let number = BankRow.column(table[start], ["No.", "序號"])
            return Array(table.prefix(start + 1)) + table.dropFirst(start + 1).filter { row in
                let line = key(row, without: number)
                guard let count = left[line], count > 0 else { return true }
                left[line] = count - 1
                return false
            }
        }
    }

    /// The purchases of every period read so far, from `since` on ("" for all). The periods are
    /// parsed together, so that equal purchases in two of them are numbered apart; the first of
    /// each keeps the id it has when read alone.
    ///
    /// Where one day, amount and shop show both unposted and posted, it may be one purchase that
    /// posted between the two queries: the extra lines are marked `maybeRepeat`. A purchase that
    /// has left the periods being read cannot be told from an equal one that appears later.
    public func rows(since: String, today: CivilDate? = nil) -> [BankRow] {
        func purchases(_ tables: [[[String]]]) -> [BankRow] {
            BankRow.huaNan(tables: tables, today: today).filter { $0.summary.hasPrefix("刷卡") }
        }
        func content(_ row: BankRow) -> String { "\(row.dayKey)|\(row.amountMinor)|\(row.summary)" }
        var posted: [String: Int] = [:], unposted: [String: Int] = [:]
        for table in read {
            guard let start = BankRow.cardHeader(table) else { continue }
            let date = BankRow.column(table[start], ["入帳日"])
            for line in table.dropFirst(start + 1) {
                guard let row = purchases([[table[start], line]]).first else { continue }
                // A posting date may come without a year; any digit counts.
                if let date, line.indices.contains(date), line[date].contains(where: \.isNumber) {
                    posted[content(row), default: 0] += 1
                } else {
                    unposted[content(row), default: 0] += 1
                }
            }
        }
        var extra = posted.merging(unposted) { min($0, $1) }.filter { posted[$0.key] != nil && unposted[$0.key] != nil }
        var rows = purchases(read)
        for i in rows.indices.reversed() {
            let key = content(rows[i])
            if let count = extra[key], count > 0 {
                rows[i].maybeRepeat = true
                extra[key] = count - 1
            }
        }
        return rows.filter { $0.dayKey >= since }
    }
}
