# StrawMoneyBook2（SMB2）

StrawMoneyBook 的 iOS 原生重做版。與平台無關的記帳規則抽成 `StrawCore` Swift Package，
規則以 StrawMoneyBook v1.7.8 的實際計算結果為準（黃金測試比對）。

**狀態：** 核心規則與 P0 介面已寫完；App 介面尚未在真機驗證。

## 結構

| 路徑 | 說明 |
|---|---|
| `Sources/StrawCore` | 純邏輯：金額、四則運算式、過帳符號、曆月／發薪週期、信用卡期間、日均預算、帳本資料模型 |
| `Tests/StrawCoreTests` | 單元測試與黃金測試（`Fixtures/` 由 SMB 實際程式輸出） |
| `App/StrawMoneyBook2` | SwiftUI App：首頁、帳戶、分類、新增交易、設定（發薪日） |
| `UITests` | XCUITest 冒煙測試 |
| `tools/export-golden.mjs` | 從 SMB 的 JavaScript 產生黃金資料 |
| `docs/PLAN.md` | 計畫與進度 |

## 測試

```bash
swift test    # 核心測試，Linux 與 macOS 皆可
```

GitHub Actions（`macos-15`）會跑 `swift test`，並用 XcodeGen 產生專案後建置 iOS 模擬器版本。

## 重新產生黃金資料

需要本機有 StrawMoneyBook 的 `frontend` 目錄：

```bash
SMB_FRONTEND=/path/to/StrawMoneyBook/frontend TZ=Asia/Taipei node tools/export-golden.mjs
```

## 在 Mac 上開啟 App

```bash
brew install xcodegen
xcodegen generate
open StrawMoneyBook2.xcodeproj
```

## 已知差異（相對於 SMB）

- `normalizeMinor` 實際為 JavaScript `Math.round`（`-2.5 → -2`），與 SMB 註解不符，SMB2 照實作。
- `assertNonZero` 回傳未取整的原值，取整發生在過帳時。
- 獨立日均規則的 `none` 單位會保留數值，但不影響結果，SMB2 直接丟棄。
- **訂閱扣款日（刻意修正）**：SMB 在沒有設定扣款日時，會沿用上一期已被截短的日期，1/31 的月繳之後一直停在 28 號。SMB2 改用起始日的「日」作為錨點（1/31 → 2/28 → 3/31）。單步計算 `addInterval` 仍與 SMB 完全一致，以供黃金測試比對。

## 尚未包含

有價證券、報銷與請款、存錢罐、借貸還款分配、分析報表與 PDF、同步與備份、電子發票、銀行同步。真機驗證。

## 授權

GPL-3.0，見 [LICENSE](LICENSE)。
