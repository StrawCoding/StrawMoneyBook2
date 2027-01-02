import SwiftUI
import Vision
import WebKit
import StrawCore

/// The app's own screen over the website: progress, the captcha, then the result.
struct PortalCover: View {
    let status: String
    let captcha: UIImage?
    let finished: Bool
    let hasLogin: Bool
    let submit: (String) -> Void
    let setUpLogin: () -> Void
    let reload: () -> Void
    @Binding var start: Date
    let earliest: Date
    /// Nothing is asked for until the user has looked at the day and pressed the button.
    let needsStart: Bool
    let confirmStart: () -> Void
    /// Something about this site worth knowing today.
    var note: String? = nil
    /// Whether the page listing what the bank showed is offered after the run.
    var listsLines = false
    /// Under the button that starts the sync.
    var startHint: String? = T("同步完會換成當天，下次從那天接著查。自己改日期的話，只取那天之後的明細。")

    @State private var code = ""

    var body: some View {
        VStack(spacing: 16) {
            if !hasLogin && !needsStart {
                Text(T("請儲存帳密並開啟自動登入，之後只需要輸入驗證碼。")).multilineTextAlignment(.center)
                Button(T("帳號設定"), action: setUpLogin).buttonStyle(PrimaryButtonStyle())
            } else if needsStart {
                Text(T("從哪一天開始查詢？")).font(.headline)
                StartDateRow(start: $start, earliest: earliest)
                Button(T("開始同步"), action: confirmStart).buttonStyle(PrimaryButtonStyle())
                if let startHint { Text(startHint).font(.footnote).themeColor(\.muted) }
            } else if let captcha {
                StartDateRow(start: $start, earliest: earliest)
                Text(T("請輸入驗證碼")).font(.headline)
                Image(uiImage: captcha).resizable().scaledToFit().frame(height: 60)
                TextField(T("驗證碼"), text: $code)
                    .keyboardType(.asciiCapableNumberPad)
                    .multilineTextAlignment(.center)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
                Button(T("登入並同步")) { submit(code); code = "" }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(code.isEmpty)
                Text(T("登入失敗時會換一張驗證碼。")).font(.footnote).themeColor(\.muted)
            } else {
                StartDateRow(start: $start, earliest: earliest)
                if finished {
                    // For a day changed after the run.
                    Button(T("開始同步"), action: reload).buttonStyle(PrimaryButtonStyle())
                    Image(systemName: "checkmark.circle.fill").font(.largeTitle).themeColor(\.ok)
                    let waiting = PendingInbox.shared.items.count
                    if waiting > 0 { NavigationLink(T("確認待匯入（\(waiting)）")) { PendingView() } }
                    if listsLines { NavigationLink(T("銀行讀到的明細")) { BankLinesView() } }
                    NavigationLink(T("匯入紀錄")) { ImportLogView() }
                } else {
                    ProgressView()
                    Text(T("同步中請勿離開 App")).font(.footnote).themeColor(\.muted)
                }
                Text(status).multilineTextAlignment(.center).themeColor(\.muted)
            }
            if let note {
                Text(note).font(.footnote).themeColor(\.muted)
            }
            if hasLogin { Button(T("重新連線"), action: reload).font(.footnote) }
            Divider()
            // A sheet: a page pushed from here would close with this cover.
            Button(action: setUpLogin) { FALabel(T("帳號設定"), "fa-gear") }
        }
        .padding()
        .themedPage()
        // A reloaded captcha makes what was typed useless.
        .onChange(of: captcha?.pngData()) { _ in code = "" }
    }
}

struct StartDateRow: View {
    @Binding var start: Date
    let earliest: Date

    var body: some View {
        DatePicker(T("起始日期"), selection: $start, in: earliest...Date(), displayedComponents: .date)
            .frame(maxWidth: 280)
    }
}

/// Dates as the bank and the platform see them.
enum Taipei {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Taipei") ?? .current
        return calendar
    }

    static func day(_ date: Date) -> CivilDate {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return CivilDate(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1)
    }
}

extension WKWebView {
    /// The picture already loaded in the page (not a new request), from whichever frame has it.
    @MainActor
    func captchaImage(_ selector: String) async -> UIImage? {
        let script = """
        (function visit(win) {
          try {
            var img = win.document.querySelector(\(jsLiteral(selector)));
            if (img && img.complete && img.naturalWidth) {
              var c = win.document.createElement('canvas');
              c.width = img.naturalWidth; c.height = img.naturalHeight;
              var g = c.getContext('2d'); g.fillStyle = '#fff'; g.fillRect(0, 0, c.width, c.height);
              g.drawImage(img, 0, 0);
              return c.toDataURL('image/png');
            }
            for (var i = 0; i < win.frames.length; i++) { var r = visit(win.frames[i]); if (r) return r; }
          } catch (e) {}
          return '';
        })(window);
        """
        let text: String = await withCheckedContinuation { done in
            evaluateJavaScript(script) { result, _ in done.resume(returning: result as? String ?? "") }
        }
        guard let comma = text.firstIndex(of: ","),
              let data = Data(base64Encoded: String(text[text.index(after: comma)...])) else { return nil }
        return UIImage(data: data)
    }
}

/// Which sites can be synced on opening the app: signed, saved and switched on.
enum AutoSync {
    enum Source: Equatable, Identifiable {
        case bank, invoice, card(TransitCard)
        var id: String { AutoSync.key(self) }
        var name: String {
            switch self {
            case .bank: return T("華南銀行")
            case .invoice: return T("電子發票")
            case .card(let card): return card.name
            }
        }
    }

    fileprivate static func key(_ source: Source) -> String {
        switch source {
        case .bank: return "hncb"
        case .invoice: return "einvoice"
        case .card(let card): return card.rawValue
        }
    }

    static func tried(_ source: Source) {
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "auto.try." + key(source))
    }

    static func failed(_ source: Source, why: String) {
        UserDefaults.standard.set(why, forKey: "auto.why." + key(source))
        let count = "auto.fail." + key(source)
        UserDefaults.standard.set(UserDefaults.standard.integer(forKey: count) + 1, forKey: count)
    }

    static func succeeded(_ source: Source) {
        UserDefaults.standard.removeObject(forKey: "auto.fail." + key(source))
        UserDefaults.standard.removeObject(forKey: "auto.why." + key(source))
        UserDefaults.standard.removeObject(forKey: "auto.told." + key(source))
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "auto.ok." + key(source))
    }

    /// The sources that sync by themselves, due or not.
    static func eligible(member: Bool) -> [Source] {
        func on(_ site: String) -> Bool { Automation.login(site) && Automation.sync(site) && LoginVault.has(site) }
        guard member, Consent.record != nil else { return [] }
        var sources: [Source] = []
        if on("hncb") { sources.append(.bank) }
        if on("einvoice") { sources.append(.invoice) }
        // A card joins once its account is known, from an import by hand or its settings.
        // iPASS is left out: its query button is for the user to press.
        for card in [TransitCard.easycard, .icash]
        where on(card.rawValue) && UserDefaults.standard.string(forKey: card.accountKey)?.isEmpty == false {
            sources.append(.card(card))
        }
        return sources
    }

    /// Those of these whose last try failed, and what each said.
    static func failures(_ sources: [Source]) -> [(source: Source, reason: String)] {
        let defaults = UserDefaults.standard
        return sources.filter { defaults.integer(forKey: "auto.fail." + key($0)) > 0 }.map {
            // Failures recorded by an earlier version carry no reason.
            ($0, defaults.string(forKey: "auto.why." + key($0)) ?? T("\($0.name)：上次沒有完成"))
        }
    }

    /// The same failure is said once, until the source has worked again or fails for another reason.
    static func told(_ source: Source, _ reason: String) -> Bool {
        UserDefaults.standard.string(forKey: "auto.told." + key(source)) == reason
    }

    static func tell(_ source: Source, _ reason: String) {
        UserDefaults.standard.set(reason, forKey: "auto.told." + key(source))
    }

    /// When the oldest of those that have worked last did; nil when none has.
    static func lastSuccess(_ sources: [Source]) -> Date? {
        let times = sources.map { UserDefaults.standard.double(forKey: "auto.ok." + key($0)) }.filter { $0 > 0 }
        return times.min().map { Date(timeIntervalSince1970: $0) }
    }

    /// The sources to run now that the app was opened.
    /// `opened`: the app has just come to the front, not merely lost an overlay such as Control Center.
    static func due(member: Bool, opened: Bool) -> [Source] {
        let sources = eligible(member: member)
        let defaults = UserDefaults.standard
        return sources.filter {
            let every = Double(Automation.hours(key($0))) * 3600
            guard every > 0 || opened else { return false }
            return SyncThrottle.due(now: Date().timeIntervalSince1970, succeeded: defaults.double(forKey: "auto.ok." + key($0)),
                             tried: defaults.double(forKey: "auto.try." + key($0)),
                             failures: defaults.integer(forKey: "auto.fail." + key($0)), every: every)
        }
    }
}

extension UIImage {
    /// The letters and digits of a picture code, read on this phone.
    func readCode() async -> String {
        // The pictures are small; enlarged they read better.
        let large = CGSize(width: size.width * 4, height: size.height * 4)
        let enlarged = UIGraphicsImageRenderer(size: large).image { _ in draw(in: CGRect(origin: .zero, size: large)) }
        guard let picture = enlarged.cgImage else { return "" }
        return await Task.detached { () -> String in
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            try? VNImageRequestHandler(cgImage: picture).perform([request])
            let found = (request.results ?? []).sorted { $0.boundingBox.minX < $1.boundingBox.minX }
            return found.compactMap { $0.topCandidates(1).first?.string }.joined()
                .filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        }.value
    }
}
