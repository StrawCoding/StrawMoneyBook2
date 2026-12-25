# 版本紀錄

每次 iOS 上傳（TestFlight）都要在這裡新增一個區塊。TestFlight workflow 會把最上面的區塊當成 GitHub Release 的內容。

## v0.1.0

- 首次 TestFlight 版本（P0）。
- 帳本、帳戶、分類、新增交易（金額支援四則運算）、首頁月摘要與交易流。
- 設定：依發薪日劃分預算期間。
- 核心規則以 StrawMoneyBook v1.7.8 黃金測試比對（金額、過帳、發薪週期、信用卡期間、日均與共同日池、貸款、訂閱）。
- 已知變更：訂閱扣款日沿用起始日，不再漂移到 28 號（SMB 行為見 README）。
