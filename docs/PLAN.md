# StrawMoneyBook2（SMB2）計畫書

狀態：**核心與第二批黃金資料完成（Linux `swift test` 18/18 通過）；P0 App 介面已寫、待 macOS 建置驗證**
日期：2026-12-25
基線版本：StrawMoneyBook（SMB）v1.7.8

## 已確定決策（2026-12-25）

| 項目 | 決定 |
|---|---|
| 架構 | 方案 A：SwiftUI + 通用 `StrawCore` Swift Package |
| 資料匯入 | P0 不做；P1 再決定，屆時需要一份 SMB 備份檔作樣本 |
| UX 規則 | 沿用建議：傳統／現代雙版面、四種主題、禁刪 FAB、不超過 4 tab |
| 最低 iOS | 15.0（沿用 SMB） |
| 建置機 | 沒有 Mac，使用 GitHub macOS runner（沿用 `ios-ipa.yml` 模式） |

## P0 進度

- [x] `StrawCore`：金額（`Minor`）、運算式（`AmountExpression`）、過帳符號與轉帳兩腿（`Posting`、`TransferLegs`）、曆月與發薪週期（`PayCycle`、`CivilDate`）
- [x] 黃金資料：`tools/export-golden.mjs` 直接執行 SMB 的 JS，產生 5 組 fixture（共 6,077 筆）
- [x] `swift test`：7 項測試全部通過（Linux，Swift 6.1.3）
- [x] App 骨架與 `project.yml`：已寫檔，**未建置驗證**（需 Mac／Xcode，由 CI 執行）
- [x] `LedgerBook`：帳本、帳戶、分類、交易、餘額、期間彙總（Codable，JSON 檔儲存）
- [x] 第二批黃金資料：信用卡期間（5,848 筆）、到期日與剩餘（5,142 筆）、獨立日均規則與當日指標
- [x] SwiftUI：首頁（月摘要、交易流、浮動新增）、新增交易（金額支援四則運算）、帳戶、分類
- [ ] macOS CI 建置 App（已設定 workflow，待執行）
- [ ] 真機驗證

## 金額換算

SMB 以 `Math.round(金額 × 100)` 存成分，SMB2 `MoneyScale` 同樣處理。

## 已發現的 SMB 行為（黃金測試以實際行為為準）

1. `normalizeMinor` 註解寫「遠離零四捨五入」，實際是 JavaScript `Math.round`：`-2.5 → -2`。SMB2 照實作，待你確認是否要改成遠離零（改了就會與 SMB 不一致）。
2. `assertNonZeroMinor` 回傳未取整的原值（`1.4 → 1.4`），取整要到過帳符號才發生。SMB2 保留此行為。

---

## 1. 目標

1. **iOS 優先**重做 SMB，以 iOS 原生體驗為主（不再以 Capacitor WebView 包 Vue 為主體）。
2. **邏輯通用**：記帳核心規則（金額、過帳、餘額、預算期間、信用卡期間、借貸、報銷、有價證券）抽成與 UI、平台、儲存無關的模組，之後接 Android 時可直接重用，不必重寫規則。
3. **規則以既有 SMB 為準**：SMB 的計算結果是驗收的「標準答案」，不是重新發明。

非目標（本階段不做）：Android 版、共同帳本後端、銀行／載具自動同步（都依賴 Android 原生或後端，留到後續階段評估）。

---

## 2. 現況基線（來自 SMB repo，已實查）

| 項目 | 現況 |
|---|---|
| 版本 | 1.7.8（`frontend/package.json`） |
| 前端 | Vue 3 + Vite + Pinia，約 7.2 萬行 JS、6 萬行 Vue |
| 核心分層 | `frontend/src/core/`：`domain`（約 600 行，純規則）、`utils`（約 3,600 行）、`repositories`（約 7,100 行）、`services`（約 2.3 萬行）、`db`（SQLite 結構與遷移） |
| 資料表 | 約 47 張（交易、過帳、預算、借貸、報銷、信用卡、有價證券、存錢罐、訂閱、電子發票等） |
| iOS 現況 | Capacitor 8 殼 + 4 支 Swift 插件（`NativeNav`、`NativeUI`、`FileShare`、`HomeWidget`，Swift 共約 609 行）；桌面 Widget 用 App Group `group.com.strawcoding.strawmoneybook` |
| 僅 Android 的插件 | `BankAutomation`、`CarrierAutomation`、`SecurityLock`、`SpeechInput`、`WearCompanion`、`GoogleIdentity`，**iOS 沒有實作** |
| 發佈 | 未簽章 IPA，經 GitHub Actions（`ios-ipa.yml`，macOS runner）附到 Release，使用者用 SideStore 安裝；最低 iOS 15.0 |
| 後端 | Node.js + better-sqlite3，負責共同帳本、帳號、銀行、匯率、Google 等 |
| 測試 | Node test runner 約 231 個測試檔（`frontend/test/`），含大量原始碼字串檢查 |

**對計畫的含意**
- 既有核心規則已有很多測試，可作為 SMB2 的「黃金測試資料」（同一組輸入，比對 SMB 與 SMB2 輸出一致）。
- SMB 的 Android 專屬功能（銀行、載具、Wear、安全鎖）與 iOS 能力不對稱，SMB2 第一階段不把它們當必要範圍。
- 目前開發環境是 Linux，**iOS 編譯必須在 macOS（本機 Mac 或 GitHub macOS runner）完成**，這是流程上的硬限制。

---

## 3. 架構方案（需要你確認）

### 方案 A（建議）：SwiftUI 原生 App + 通用核心模組

- **UI**：SwiftUI（iOS 15+ 起，依實際需求決定最低版本）。
- **通用核心（Core）**：獨立的 Swift Package，只含純規則、資料模型、計算，不 import UIKit／SwiftUI。
- **儲存**：SQLite（GRDB 或系統 SQLite），由 Core 定義 Repository 介面，App 層實作。
- **Android 之後**：以同一份「規則規格 + 黃金測試資料（JSON）」用 Kotlin 重寫 Core，兩邊都跑同一組測試。這比「跨平台 UI」更可控，也符合「邏輯通用」的目標。

優點：iOS 體驗最好、Widget／通知／Face ID 原生支援、Core 可獨立測試。
缺點：兩套 UI 程式；Android 要另外重寫 Core（用測試資料保證一致）。

### 方案 B：Flutter / React Native 跨平台

- 一套 UI 同時服務 iOS 與 Android。
- 缺點：Widget、App Group、SideStore 簽署流程、Capacitor 既有插件都要重接；與「iOS 優先」目標的風險較高。

### 方案 C：保留 Capacitor + Vue，只整理核心

- 成本最低，但仍是 WebView，與「重做」的目標不符，且 SMB 現況的程式量很大，整理成本接近重寫。

**建議採方案 A。** 若你偏好方案 B 或 C，請告訴我，後續章節會相應調整。

---

## 4. 通用核心（Core）範圍

與 UI、平台、儲存無關，全部有黃金測試：

1. **金額**：整數最小單位（分），禁止浮點；匯率換算規則；四則運算表達式解析（對應 SMB 的計算機輸入）。
2. **過帳（posting）**：一筆交易產生的分錄；轉帳、退款、附加項目、借貸還款的歸屬規則。
3. **餘額與資產**：帳戶餘額、帳戶群組、可支配金額、負債摘要。
4. **預算期間**：
   - 曆月期間（既有）。
   - **發薪週期**：發薪日當天 00:00 起屬新期，前一日屬舊期；短月 29／30／31 規則；跨年；只向前遷移。
   - 固定額、日均、日池（含「共同池」）、已花費、剩餘、預算存款結算、同週期重複結算防護。
5. **信用卡期間**：帳單日、繳款日、分期與還款分配（`credit-card-apply`、`credit-period`）。
6. **借貸、報銷、請款**：狀態機、還款分配、代收抵扣。
7. **有價證券**：買賣批次（lot）、賣出成本、交割、持倉（`securities-*`）。
8. **存錢罐與訂閱**：自動存入、週期排程（`subscription-schedule`）。
9. **分析彙總**：分類、帳戶、時間軸彙總（SQL 聚合的結果需與 SMB 相同）。

**原則**：Core 的每個函式都是「輸入 → 輸出」，不讀時鐘（時間由呼叫端注入）、不讀檔案、不直接存取資料庫。

---

## 5. 資料與遷移

- SMB2 採新的 SQLite schema（由 Core 定義的 Model 反推），不沿用 SMB 的 47 張表結構。
- **待確認**：是否需要從 SMB 匯入既有資料。若需要，要先確認 SMB 的備份格式（SMB 已有 Google Drive、WebDAV 備份與 SQLite 匯出），再寫單向匯入工具並以黃金測試比對匯入前後的餘額與預算。
- 金額一律存整數分，日期存 ISO 字串加時區，避免 DST 與時區錯誤。

---

## 6. 功能範圍（分期）

| 階段 | 內容 | 驗收重點 |
|---|---|---|
| **P0 基礎** | Core 規則、SQLite、帳本、帳戶、分類、手動新增交易、首頁總覽 | 黃金測試全綠；首頁數字與 SMB 一致 |
| **P1 日常記帳** | 交易列表與搜尋、日曆、編輯刪除（含回收）、曆月預算、發薪週期預算與自動 rollover | 發薪日邊界前後；跨年；app 從背景回前景時重算期間 |
| **P2 進階** | 借貸、報銷、請款、存錢罐、訂閱、信用卡、有價證券、分析與報表（PDF） | 與 SMB 的計算結果逐項比對 |
| **P3 系統整合** | Widget（App Group）、通知提醒、Face ID 鎖、語音或 AI 記帳（視 API 而定） | 真機驗證；免費 Apple ID 的 App Group 限制需先確認 |
| **延後** | 共同帳本、Google Drive 同步、銀行／載具同步、Android 版 | 依後端與原生能力另案評估 |

---

## 7. UX 規則（沿用或重定，需你決定）

SMB 目前有已確認的 UX 決策，SMB2 要先決定是否沿用：

- 傳統／現代兩種版面，四種主題（charcoal、morning-dew、sunny-harvest、midnight-forest）。
- 禁止刪除浮動新增按鈕（FAB）與首頁區塊；導覽不超過 4 個 tab、不做 `/more`。
- 同步類入口放在功能頁「進階功能」。
- 你的全域偏好：不用玻璃擬態、光暈、emoji；介面以繁體中文為主。

建議：**沿用上述規則**，但傳統版面改用 SwiftUI 原生清單樣式，現代版面的色彩以 token 管理，避免 WebView 時代的硬編碼顏色。

---

## 8. 測試與驗收

1. **黃金測試**：從 SMB 的 `frontend/test` 與 `src/core` 抽取輸入／輸出案例，轉成 JSON 固定資料，SMB2 Core 必須全部通過。
2. **Core 單元測試**：邊界值（發薪日前一天與當天、2 月、跨年、零元、負數退款、分期最後一期尾差）。
3. **UI 測試**：XCUITest，覆蓋首頁、記帳、預算三條主流程。
4. **真機測試**：需要實體 iPhone；目前環境沒有，因此在真機完成前，所有 UI 驗收標記為「模擬器通過、真機未驗」。
5. **發版前**：Core 測試、UI 測試、IPA 產生、SideStore 安裝、版本號與 `sidestore.json` 同步。

---

## 9. 發佈

- 沿用 SideStore 的未簽章 IPA 流程（GitHub Actions macOS runner），並建立 `sidestore.json`。
- 版本號從 `0.1.0` 起，P0 完成後才發內部測試版。
- 注意：免費 Apple ID 簽署的 App 每 7 天需重簽；App Group 在免費帳號下可能不可用（SMB 既有 README 已有相同說明）。

---

## 10. 風險

| 風險 | 影響 | 對策 |
|---|---|---|
| 規則不一致（SMB2 算錯） | 帳目錯誤 | 黃金測試，以 SMB 輸出為準 |
| 沒有 macOS 環境 | 無法編譯 iOS | 使用 GitHub macOS runner；或你提供 Mac |
| 功能範圍過大 | 進度拖延 | 分 P0–P3，P0 完成才進下一期 |
| Android 功能不對稱 | iOS 缺功能 | 明列延後清單，不在 P0–P2 承諾 |
| 沒有真機 | UI 與 Widget 問題漏網 | 明確標記未驗項目，請你在真機驗證 |

---

## 11. 待決定問題（已於 2026-12-25 依建議定案，見文件開頭）

## 12. 下一步

1. P0 UI：帳本、帳戶、分類、手動新增交易、首頁總覽（沿用 SMB 的首頁數字，以黃金測試對照）。
2. 在 Mac 或 GitHub macOS runner 建置 App 骨架並跑 XCUITest。
3. 第二批黃金資料：信用卡期間、預算日均與日池、借貸與還款分配。
