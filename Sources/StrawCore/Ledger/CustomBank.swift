import Foundation

/// A bank the user added: the app fills its login, walks to the statement and reads it.
public struct CustomBank: Codable, Equatable, Identifiable {
    public let id: String
    public var name: String
    public var url: String
    /// Labels of the links pressed to reach the statement, in order.
    public var steps: [String] = []

    public init(id: String = UUID().uuidString, name: String, url: String) {
        (self.id, self.name, self.url) = (id, name, url)
    }

    /// The site's own domain; nil unless the address is https with a host name.
    public var domain: String? {
        guard let parts = URLComponents(string: url), parts.scheme == "https", let host = parts.host?.lowercased() else { return nil }
        let labels = host.split(separator: ".")
        guard labels.count >= 2, labels.last?.contains(where: \.isLetter) == true else { return nil }
        // bank.com.tw keeps three labels, bank.com two.
        // Country addresses such as com.tw or com.hk keep one label more.
        let shared = labels.count >= 3 && labels.last?.count == 2
            && ["com", "net", "org", "gov", "edu", "co", "idv", "ne", "or"].contains(String(labels[labels.count - 2]))
        let keep = shared ? 3 : 2
        return labels.suffix(keep).joined(separator: ".")
    }

    /// The saved login is only written into pages of this site.
    public func owns(host: String) -> Bool {
        guard let domain else { return false }
        return host.lowercased() == domain || host.lowercased().hasSuffix("." + domain)
    }

    /// Only links that look up things are remembered and pressed again; anything that could move
    /// money or agree to something never is.
    public static func isSafeStep(_ label: String) -> Bool {
        let text = label.filter { !$0.isWhitespace }
        // Four digits in a row may be part of an account number.
        guard !text.isEmpty, text.count <= 16, text.range(of: "[0-9]{4}", options: .regularExpression) == nil else { return false }
        let never = ["轉帳", "轉出", "匯款", "繳", "付款", "支付", "申購", "贖回", "買", "賣", "約定", "確認", "確定",
                     "同意", "送出", "刪除", "變更", "修改", "設定", "申請", "掛失", "提款", "換匯", "結購", "結售"]
        let look = ["查詢", "明細", "帳戶", "帳務", "存款", "交易紀錄", "總覽"]
        return !never.contains(where: text.contains) && look.contains(where: text.contains)
    }

    /// Statement rows under this bank's own ids, so two banks never cancel each other out.
    public func rows(tables: [[[String]]]) -> [BankRow] {
        BankRow.huaNan(tables: tables).map { row in
            BankRow(id: row.id.replacingOccurrences(of: "bank-hncb-", with: "bank-\(id)-"), dayKey: row.dayKey,
                    amountMinor: row.amountMinor, summary: row.summary, time: row.time, isCardRecord: row.isCardRecord)
        }
    }
}
