<p align="center">
  <img src="./assets/logo.png" alt="StrawMoneyBook2 logo" width="220">
</p>

# StrawMoneyBook2

[![License: GPL v3](https://img.shields.io/badge/License-GPL%20v3-blue.svg)](./LICENSE)

StrawMoneyBook2（App 名稱 **StrawMB**）是 [StrawMoneyBook](https://github.com/StrawCoding/StrawMoneyBook) 的 iOS 版，以 Flutter 撰寫（少數系統功能用 Swift）。它延續以個人現金流管理為核心的做法：不只記收入與支出，也把預算、資產負債、借貸、報銷、請款、存錢罐、訂閱、同步與備份整合在同一套帳本工作流中。

## 特色

- 📒 **多帳本管理**：以活動帳本為中心切換個人、家庭、專案或副業資料。
- ✍️ **快速記帳**：四則運算鍵盤、文字記帳、自動分類規則與附加項目。
- 📊 **預算與分析**：曆月或發薪週期、日均額度、共享額度池、收支圖表與 PDF 匯出。
- 💰 **資產與負債**：帳戶餘額與群組、多幣別、信用卡帳單與繳款、證券。
- 🤝 **借貸、報銷與請款**：追蹤借出／借入、還款、報銷狀態、代收抵扣與請款單匯出。
- 🫙 **存錢罐與訂閱**：儲蓄目標、預算剩餘自動存入與週期性訂閱扣款。
- ☁️ **同步與備份**：iCloud 帳本同步與共享；備份到 iCloud 雲碟、Google Drive、WebDAV 或 SFTP。
- 📱 **iPhone 功能**：App 鎖、記帳與繳款提醒、電子發票匯入、主題，介面支援繁體中文、English、日本語。

部分功能需要會員（App 內購買）。

## 安裝

需要 iOS 15 以上，目前透過 TestFlight 發佈。[GitHub Releases](https://github.com/StrawCoding/StrawMoneyBook2/releases) 附的 IPA 以 App Store 描述檔簽署，無法直接側載。

## 從 StrawMoneyBook 搬過來

在歡迎頁選「恢復備份」，或到「備份與匯入」匯入 SMB 的 JSON 備份與 CSV。「修復匯入」只補缺少的資料，寫入前列出帳戶餘額變化，並可復原。

## 技術棧

| 區域 | 技術 |
|---|---|
| App | Flutter 3.50（目標平台 iOS 15+） |
| 核心 | `lib/core`：純 Dart，不依賴 Flutter |
| 系統功能 | `ios/Runner/Native.swift`：內購、CloudKit、iCloud 雲碟、鑰匙圈、簽署、小工具 |
| 測試 | `flutter test`：SMB 黃金資料、與 SwiftUI 版的對照資料、各畫面渲染 |
| 建置 | GitHub Actions（macOS） |

## 專案結構

```text
.
├── lib/core/     # 帳本、過帳、預算、信用卡、匯入匯出
├── lib/app/      # 儲存、備份、同步、網站自動化
├── lib/ui/       # 畫面
├── ios/          # Swift 原生部分與小工具
├── test/         # 測試與黃金資料
├── App/ Sources/ Tests/ UITests/ Widget/  # 原 SwiftUI 版，移植期間留作對照
└── tools/        # 從 SMB 的 JavaScript 產生黃金資料
```

## 快速開始

```bash
flutter pub get
flutter analyze
flutter test                          # 任何平台
flutter build ios --release --no-codesign   # 需要 Mac
```

帳本檔（`ledger.json`）、iCloud 同步紀錄、鑰匙圈項目與偏好設定沿用 SwiftUI 版的格式與位置，同一個 bundle id 覆蓋安裝即可接手（尚未在真機驗證）。

重新產生黃金資料（需要本機有 StrawMoneyBook 的 `frontend` 目錄）：

```bash
SMB_FRONTEND=/path/to/StrawMoneyBook/frontend TZ=Asia/Taipei node tools/export-golden.mjs
```

## 測試版

`flutter/rewrite` 目前建的是獨立的「StrawMB 測試」App，和正式版並存安裝，資料、鑰匙圈、小工具、iCloud 與備份檔互不相通。

- 帳本不會自動接手：在正式版匯出備份檔，再到測試版匯入。覆蓋安裝的接手程式仍保留，只有改回正式身分後才用得到。
- App Store 內購不適用（商品屬於正式版），測試版直接開放會員功能（只在實際 bundle id 是 `…strawmoneybook2.test`，或是安裝工具改名後的形式：xtool 加的 `XTL-<team>.` 前綴、側載工具加的 10 碼 Team ID 後綴）。Android 的 applicationId 也加了 `.test`。
- 被重新簽章（bundle id 改寫，或描述檔不含 iCloud 容器）的安裝一律當成沒有 iCloud。
- Google Drive 備份停用；WebDAV／SFTP 只讀寫 `StrawMBTest-` 開頭的檔案。
- 沒有 iCloud 權限的建置（例如側載）：`SMB_ICLOUD_CONTAINER` 留空，iCloud 雲碟、帳本同步與共享會回報不可用。
- 新的 iCloud 容器要先在 CloudKit Dashboard 部署 schema（`Consent`、`Item`）到 Production，TestFlight 版的帳本同步才能用。

沒有 Mac 時可用 `tools/linux-ipa/` 在 Linux 打出未簽章的 IPA（限制見該目錄的 README）。

改回正式 App：

1. `ios/Flutter/AppIdentity.xcconfig`：bundle id 與 iCloud 容器拿掉 `.test`，名稱改 `StrawMB`，scheme 改 `strawmb2`。
2. `ios/Runner/Info.plist` 的 `NSUbiquitousContainers` 鍵名改成正式容器。
3. `lib/app/identity.dart`：`AppIdentity.current = shipping`。
4. `.github/workflows/testflight.yml`：secret 名稱拿掉 `TEST_`，Release 標籤改回 `v<版本>`。

另外把 `android/app/build.gradle.kts` 的 applicationId 拿掉 `.test`。`flutter test` 會檢查前三項是否一致。

## 與 SMB 的差異

- `normalizeMinor` 依 SMB 實際行為使用 JavaScript `Math.round`（`-2.5 → -2`）。
- 訂閱扣款日（刻意修正）：沒有設定扣款日時以起始日為準（1/31 → 2/28 → 3/31），不會停在 28 號。
- 尚未包含：Wear、問答記帳、外幣帳戶用於借貸／請款／證券、同步衝突處理。
- Flutter 版尚未在 Mac 上編譯，也尚未在真機執行。
- PDF 報表的文字是圖片，不能選取。

## 授權

GPL-3.0，見 [LICENSE](./LICENSE)。
