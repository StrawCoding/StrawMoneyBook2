import WidgetKit
import WebKit
import Foundation
import StrawCore

/// SMB `exchange-rate.service.js` with its default provider (open.er-api.com), at most once per interval.
enum RateSync {
    static let autoKey = "rates.auto"
    static let intervalKey = "rates.interval"
    static let lastKey = "rates.last"

    static var auto: Bool { UserDefaults.standard.object(forKey: autoKey) as? Bool ?? true }
    static var intervalHours: Int { max(1, UserDefaults.standard.object(forKey: intervalKey) as? Int ?? 1) }

    static func fetch() async throws -> [String: Double] {
        let url = URL(string: "https://open.er-api.com/v6/latest/USD")!
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 20))
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let raw = json["rates"] as? [String: Any] else { throw RemoteError(T("匯率來源沒有回應資料")) }
        let units = raw.compactMapValues { ($0 as? NSNumber)?.doubleValue }
        let rates = LedgerBook.twdRates(unitsPerUSD: units, codes: currencyCodes)
        guard !rates.isEmpty else { throw RemoteError(T("匯率來源沒有回應資料")) }
        return rates
    }
}

extension BookStore {
    /// Automatic runs only when some account uses a foreign currency and the last one is old enough.
    /// Returns an error message when the download or save fails.
    @discardableResult
    func syncRates(force: Bool = false) async -> String? {
        let defaults = UserDefaults.standard
        if !force {
            guard RateSync.auto, book.accounts.contains(where: { $0.currencyCode != "TWD" }),
                  Date().timeIntervalSince1970 - defaults.double(forKey: RateSync.lastKey)
                    >= Double(RateSync.intervalHours) * 3600 else { return nil }
        }
        do {
            let rates = try await RateSync.fetch()
            let changed = rates.filter { book.rates?[$0.key] != $0.value }
            if !changed.isEmpty {
                let ok = run { for (code, rate) in changed { try $0.setRate(currency: code, rate: rate) } }
                if !ok { return formResult(false) }
            }
            defaults.set(Date().timeIntervalSince1970, forKey: RateSync.lastKey)
            return nil
        } catch {
            return L(error.localizedDescription)
        }
    }

    /// Removes everything this app keeps on the phone. Cloud backups and synced copies are left alone.
    func eraseAll() {
        BackgroundSync.shared.cancel()
        cloud.disableAll()   // first, so the empty book is never read as deletions
        cloud.forget(keeping: [])
        GoogleDrive().signOut()
        Secrets.deleteAll()
        LoginVault.deleteAll()
        Task { @MainActor in
            CustomBanks.shared.reset()
            AppLog.shared.erase()
            let temp = FileManager.default.temporaryDirectory
            for file in (try? FileManager.default.contentsOfDirectory(at: temp, includingPropertiesForKeys: nil)) ?? [] {
                try? FileManager.default.removeItem(at: file)
            }
            WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                                                    modifiedSince: .distantPast) {}
        }
        PendingInbox.shared.clear()
        BankStore.shared.clear()
        WidgetSnapshot.delete()
        WidgetCenter.shared.reloadAllTimelines()
        let defaults = UserDefaults.standard
        if let domain = Bundle.main.bundleIdentifier {
            for key in (defaults.persistentDomain(forName: domain) ?? [:]).keys { defaults.removeObject(forKey: key) }
        }
        Reminders.removeAll()
        resetBook()
    }
}
