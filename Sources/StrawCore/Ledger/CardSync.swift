import Foundation

/// Where the reading of the debit card statement stands: the periods still to ask for, when to
/// load the page again, and what has been read so far.
public struct CardSync {
    /// A try that has brought nothing after this long loads the page again.
    public static let timeout: TimeInterval = 30
    public static let reloads = 2

    private let ranges: [Int]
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

    public mutating func opened() { (opens, reload) = (opens + 1, false) }

    public mutating func sent(now: Date = Date()) {
        (submitted, tries) = (true, 0)
        // The query may follow a background request that took most of the wait; it gets its own,
        // once per try, so that a page refusing again and again still runs out.
        if !restarted { (restarted, started) = (true, now) }
    }

    /// Loads the page again in a few seconds, counted as one of the reloads.
    public mutating func hold(now: Date = Date()) {
        busy = true
        started = now.addingTimeInterval(5 - Self.timeout)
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
        return true
    }

    /// One period's answer; false when that was the last period.
    public mutating func take(_ tables: [[[String]]], today: CivilDate? = nil) -> Bool {
        read += tables
        (submitted, tries, opens, reload, retries) = (false, 0, 0, false, 0)
        (busy, shown, restarted, started) = (false, false, false, nil)
        guard let next = ranges.first(where: { $0 > range }) else { return false }
        range = next
        return true
    }

    /// The purchases of every period read so far, from `since` on ("" for all). The periods are
    /// parsed together, so that equal purchases in two of them are numbered apart; the first of
    /// each keeps the id it has when read alone. A purchase that has left the periods being read
    /// cannot be told from an equal one that appears later: the pages carry nothing to do it with.
    public func rows(since: String, today: CivilDate? = nil) -> [BankRow] {
        BankRow.huaNan(tables: read, today: today).filter { $0.summary.hasPrefix("刷卡") && $0.dayKey >= since }
    }
}
