# StrawMoneyBook2（SMB2）

StrawMoneyBook 的 iOS 原生版，以 SwiftUI 重寫。App 名稱為 **StrawMB**，支援 iOS 15 以上，
介面語言有繁體中文、English、日本語。

記帳規則獨立成與平台無關的 `StrawCore` Swift Package，計算結果以 StrawMoneyBook 為準（黃金測試比對）。

## 功能

- **記帳**：支出、收入、轉帳、退款、四則運算鍵盤、文字記帳、自動分類規則、附加項目
- **帳戶與資產**：多帳本、多幣別與匯率、信用卡帳單與繳款、存錢筒、證券
- **預算**：曆月或發薪週期、日均額度、共享額度池、結餘自動轉帳
- **往來款**：借貸、報銷、請款單（可匯出 PDF）
- **查閱**：分析圖表與 PDF、交易日曆、搜尋、訂閱追蹤
- **分類**：自訂圖示、拖曳排序、群組管理
- **其他**：電子發票匯入（手機條碼）、主題、App 鎖、記帳與繳款提醒

## 資料、備份與同步

- 帳本存在裝置上。
- 備份到 iCloud 雲碟、Google Drive、WebDAV 或 SFTP：每次一個檔案，保留份數可選，可刪除與還原。
- iCloud 帳本同步與共享。
- 匯入 SMB 的 JSON 備份與 CSV；「修復匯入」只補缺少的資料，寫入前列出餘額變化，並可復原。
- 「執行紀錄」記錄錯誤、卡頓與異常結束，只存在手機上，由使用者自行分享。

部分功能需要會員（App 內購買）。

## 尚未包含

銀行同步、Wear、問答記帳、外幣帳戶用於借貸／請款／證券、同步衝突處理。
許多畫面與外部服務（電子發票、iCloud、內購）尚未在真機完整驗證。

## 結構

| 路徑 | 說明 |
|---|---|
| `Sources/StrawCore` | 純邏輯：帳本模型、過帳、預算、信用卡、匯入匯出 |
| `Tests/StrawCoreTests` | 單元測試與黃金測試 |
| `App/StrawMoneyBook2` | SwiftUI App |
| `UITests` | 模擬器 UI 冒煙測試 |
| `tools/export-golden.mjs` | 從 SMB 的 JavaScript 產生黃金資料 |

## 開發

```bash
swift test                # 核心測試，Linux 與 macOS 皆可

brew install xcodegen     # 在 Mac 上開啟 App
xcodegen generate
open StrawMoneyBook2.xcodeproj
```

GitHub Actions 會跑核心測試與 iOS 模擬器 UI 測試。發版版本在 Linux 上以 [xtool](https://xtool.sh) 編譯後上傳 TestFlight。

重新產生黃金資料（需要本機有 StrawMoneyBook 的 `frontend` 目錄）：

```bash
SMB_FRONTEND=/path/to/StrawMoneyBook/frontend TZ=Asia/Taipei node tools/export-golden.mjs
```

## 與 SMB 的差異

- `normalizeMinor` 依 SMB 實際行為使用 JavaScript `Math.round`（`-2.5 → -2`）。
- 訂閱扣款日（刻意修正）：沒有設定扣款日時以起始日為準（1/31 → 2/28 → 3/31），不會停在 28 號。

## 授權

GPL-3.0，見 [LICENSE](LICENSE)。
