/// The model shipped with the app, for when the ledger has not taught anything yet: the same naive Bayes,
/// trained on a hand-written list of common Taiwanese merchants and words. No real transactions in it.
public enum SeedModel {
    /// Concept → words, and the category names that concept may go by (first match wins).
    private static let concepts: [(name: String, kind: CategoryKind, categories: [String], words: String)] = [
        ("food", .expense, ["飲食", "餐飲", "伙食", "午餐", "食物"],
         "麥當勞 和德昌 肯德基 富利餐飲 摩斯漢堡 安心食品 漢堡王 必勝客 達美樂 星巴克 悠旅生活 路易莎 咖啡 早餐 早午餐 便當 自助餐 小吃 麵店 牛肉麵 火鍋 燒肉 壽司 爭鮮 拉麵 水餃 鍋貼 八方雲集 五十嵐 清心福全 可不可 迷客夏 手搖 飲料 餐廳 食堂 美食 麵包 foodpanda ubereats"),
        ("transit", .expense, ["交通", "交通費", "車資"],
         "台鐵 臺鐵 高鐵 捷運 公車 客運 悠遊卡加值 一卡通 加油 中油 台塑石油 停車 停車場 計程車 車隊 車票 youbike uber gogoro 換電 通行費"),
        ("daily", .expense, ["生活用品", "日用品", "購物"],
         "全聯 家樂福 大潤發 愛買 美廉社 三商家購 寶雅 屈臣氏 康是美 統一生活 大創 超市 量販 五金 百貨行 好市多"),
        ("shopping", .expense, ["購物", "生活用品"],
         "蝦皮 露天 momo購物 博客來購物 百貨公司 新光三越 遠東百貨 服飾 鞋店 uniqlo net服飾 淘寶 酷澎"),
        ("electronics", .expense, ["電子工具", "3C", "電子產品", "購物"],
         "燦坤 全國電子 順發 光華商場 電腦 手機配件 耳機 apple store"),
        ("fun", .expense, ["娛樂", "休閒"],
         "威秀影城 秀泰影城 國賓影城 電影 ktv 好樂迪 錢櫃 steam 遊戲 netflix spotify youtube premium nintendo playstation"),
        ("medical", .expense, ["醫療", "醫藥", "保健"],
         "醫院 診所 牙醫 眼科 藥局 藥房 掛號費 健保"),
        ("books", .expense, ["書本", "文具", "教育", "學習"],
         "金石堂 誠品書店 墊腳石 書局 書店 文具 影印 參考書 補習班"),
        ("salary", .income, ["薪資", "薪水"], "薪資 薪水 薪資轉帳 工資 打工"),
    ]

    private static let models: [CategoryKind: CategoryModel] = {
        var out: [CategoryKind: CategoryModel] = [:]
        for kind in [CategoryKind.expense, .income] {
            var examples: [(label: String, entry: CategoryModel.Entry)] = []
            for concept in concepts where concept.kind == kind {
                for word in concept.words.split(separator: " ") {
                    // Amount 0 and no date: only the words are learned.
                    examples.append((concept.name, CategoryModel.Entry(text: String(word), amountMinor: 0, dayKey: "")))
                }
            }
            // A classifier needs something to choose against.
            if Set(examples.map(\.label)).count == 1 {
                examples += ["轉帳 提款", "手續費 利息"].map { ("none", CategoryModel.Entry(text: $0, amountMinor: 0, dayKey: "")) }
            }
            out[kind] = CategoryModel(examples)
        }
        return out
    }()

    /// The name of the concept the text belongs to. A single shared character is not enough:
    /// some known word of two or more characters has to appear.
    static func concept(of text: String, kind: CategoryKind) -> String? {
        let lower = text.lowercased()
        let known = concepts.filter { concept in
            concept.kind == kind && concept.words.split(separator: " ").contains { lower.contains($0) }
        }
        guard !known.isEmpty else { return nil }
        let guess = models[kind]?.guess(CategoryModel.Entry(text: text, amountMinor: 0, dayKey: ""))?.categoryId
        return known.contains { $0.name == guess } ? guess : known[0].name
    }

    /// The user's category the shipped model picks, if they have one that goes by a fitting name.
    public static func category(of text: String, kind: CategoryKind, among categories: [LedgerCategory]) -> String? {
        guard let name = concept(of: text, kind: kind),
              let concept = concepts.first(where: { $0.name == name && $0.kind == kind }) else { return nil }
        for wanted in concept.categories {
            if let found = categories.first(where: { $0.kind == kind && $0.archived != true && $0.name == wanted }) {
                return found.id
            }
        }
        return nil
    }
}
