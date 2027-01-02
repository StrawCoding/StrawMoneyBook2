// zh-TW|en|ja, one string per line. {0}, {1} are interpolated values.
let translationRows = #"""
找不到備份檔|Backup file not found|バックアップファイルが見つかりません
現金|Cash|現金
。可到「設定 → 會員權益」升級。|. Upgrade in Settings → Membership.|。「設定 → メンバーシップ」でアップグレードできます。
儲存失敗：{0}|Save failed: {0}|保存に失敗しました：{0}
還原失敗：{0}|Restore failed: {0}|復元に失敗しました：{0}
操作失敗|Operation failed|操作に失敗しました
轉帳|Transfer|振替
未分類|Uncategorized|未分類
請先在系統設定登入 iCloud|Sign in to iCloud in system Settings first|先に本体の設定で iCloud にサインインしてください
同步完成|Sync complete|同期が完了しました
同步失敗：{0}|Sync failed: {0}|同期に失敗しました：{0}
請先完成同步|Finish syncing first|先に同期を完了してください
這是別人分享給你的帳本|This ledger was shared with you|これは他の人から共有された帳簿です
建立分享失敗|Could not create the share|共有を作成できませんでした
已加入共享帳本；開通會員後才會同步|Joined the shared ledger. Syncing needs a membership.|共有帳簿に参加しました。同期にはメンバー登録が必要です。
加入共享帳本失敗：{0}|Could not join the shared ledger: {0}|共有帳簿に参加できませんでした：{0}
登入已取消|Sign-in cancelled|サインインがキャンセルされました
無法開啟登入畫面|Could not open the sign-in screen|サインイン画面を開けません
Google 授權失敗|Google authorization failed|Google の認証に失敗しました
Google 沒有提供長期授權|Google did not grant offline access|Google から長期の認証が得られませんでした
Google 授權已失效，請重新登入|Google authorization expired. Sign in again.|Google の認証が切れました。もう一度サインインしてください。
Google 授權失敗：{0}|Google authorization failed: {0}|Google の認証に失敗しました：{0}
未知錯誤|Unknown error|不明なエラー
請先登入 Google|Sign in to Google first|先に Google にサインインしてください
Google Drive 回應 {0}{1}|Google Drive responded {0}{1}|Google Drive の応答 {0}{1}
：{0}|: {0}|：{0}
請先在系統設定登入 iCloud 並開啟 iCloud 雲碟|Sign in to iCloud and turn on iCloud Drive in system Settings|本体の設定で iCloud にサインインし、iCloud Drive をオンにしてください
讀取失敗|Read failed|読み込みに失敗しました
目前無法連線 App Store，請稍後再試|The App Store is unreachable. Try again later.|現在 App Store に接続できません。しばらくしてからお試しください。
訂閱失敗|Subscription failed|登録に失敗しました
已開通永久會員|Lifetime membership activated|永久メンバーシップを有効化しました
已開通 1 個月會員|1-month membership activated|1か月メンバーシップを有効化しました
你已取消購買|Purchase cancelled|購入をキャンセルしました
購買等待核准中|Purchase is awaiting approval|購入は承認待ちです
訂閱失敗：{0}|Subscription failed: {0}|登録に失敗しました：{0}
已完成恢復購買|Purchases restored|購入を復元しました
找不到可恢復的購買|No purchases to restore|復元できる購入はありません
恢復購買失敗|Restore purchases failed|購入の復元に失敗しました
{0} 年 {1} 月|{0}-{1}|{0}年{1}月
記得記下今天的收支|Remember to record today's spending|今日の収支を記録しましょう
{0} 明天繳款，尚未繳清 {1}|{0} is due tomorrow, {1} unpaid|{0} の支払日は明日です。未払い {1}
解鎖 StrawMB|Unlock StrawMB|StrawMB のロックを解除
WebDAV 網址需以 https:// 開頭|The WebDAV URL must start with https://|WebDAV の URL は https:// で始めてください
帳號或密碼錯誤|Wrong user name or password|ユーザー名またはパスワードが違います
找不到資料夾或備份檔|Folder or backup file not found|フォルダーまたはバックアップが見つかりません
伺服器回應 {0}|Server responded {0}|サーバーの応答 {0}
伺服器金鑰與上次不同，已中止連線|The server key changed since last time. Connection stopped.|サーバー鍵が前回と異なるため接続を中止しました
解鎖|Unlock|ロック解除
錯誤|Error|エラー
好|OK|OK
無法開啟帳本|Could not open the ledger|帳簿を開けません
原始帳本檔沒有被修改。請先不要刪除 App，更新版本後再試一次。|Your ledger file was not changed. Do not delete the app; update it and try again.|帳簿ファイルは変更されていません。アプリを削除せず、更新してからもう一度お試しください。
高級炭灰|Charcoal|チャコール
深海靜謐|Deep Sea|深海
森林暗夜|Forest Night|夜の森
晨露青禾|Morning Dew|朝露
日暖豐收|Warm Harvest|実りの陽
科技森綠|Tech Green|テックグリーン
恢復帳戶|Restore account|口座を復元
封存帳戶|Archive account|口座をアーカイブ
帳戶詳情|Account details|口座の詳細
編輯|Edit|編集
封存這個帳戶？交易紀錄會保留。|Archive this account? Its history is kept.|この口座をアーカイブしますか？取引履歴は残ります。
此帳戶已封存|This account is archived|この口座はアーカイブ済みです
帳戶類型|Account type|口座の種類
信用帳戶|Credit account|クレジット口座
現金帳戶|Cash account|現金口座
目前欠款|Current debt|現在の未払い
信用額度|Credit limit|利用限度額
可用額度|Available credit|利用可能額
結帳日|Closing day|締め日
每月 {0} 日|Day {0} monthly|毎月{0}日
未設定|Not set|未設定
繳款日|Payment day|支払日
所屬群組|Group|グループ
未分組|Ungrouped|グループなし
列入群組統計|Count in group totals|グループ集計に含める
是|Yes|はい
否|No|いいえ
列入資產|Count as asset|資産に含める
交易紀錄（{0} 筆）|History ({0})|取引履歴（{0}件）
餘額 {0}|Balance {0}|残高 {0}
帳戶名稱|Account name|口座名
幣別|Currency|通貨
所屬群組（選填）|Group (optional)|グループ（任意）
圖示|Icon|アイコン
期初金額|Opening balance|開始残高
信用卡|Credit cards|クレジットカード
信用額度（選填）|Credit limit (optional)|利用限度額（任意）
新增帳戶|New account|口座を追加
編輯帳戶|Edit account|口座を編集
取消|Cancel|キャンセル
儲存|Save|保存
{0} 日|Day {0}|{0}日
金額格式錯誤|Invalid amount|金額の形式が正しくありません
信用額度格式錯誤|Invalid credit limit|利用限度額の形式が正しくありません
資產|Assets|資産
管理帳戶|Manage accounts|口座を管理
總資產|Total assets|総資産
總資產 = 可支配 + 借出 - 借入 + 未報銷 + 有價證券市值（計入者）。信用卡等負債另外顯示。|Total assets = available + lent - borrowed + unreimbursed + counted securities. Card debt is shown separately.|総資産 = 利用可能 + 貸付 - 借入 + 未精算 + 対象の有価証券。カードなどの負債は別に表示します。
查看總資產說明|About total assets|総資産の説明
可支配|Available|利用可能
負債|Liabilities|負債
資產簡表|Summary|資産サマリー
借出|Lent|貸付
借入|Borrowed|借入
有價證券|Securities|有価証券
信用卡欠款|Card debt|カード未払い
資產帳戶|Accounts|口座
不計入資產|Not counted as asset|資産に含めない
不計入群組統計|Not in group totals|グループ集計に含めない
已封存|Archived|アーカイブ済み
群組名稱（點一下改名）|Groups (tap to rename)|グループ（タップで名前変更）
帳戶管理|Manage accounts|口座管理
關閉|Close|閉じる
群組改名|Rename group|グループ名を変更
群組名稱|Group name|グループ名
期間|Period|期間
全部|All|すべて
年|Year|年
月|Month|月
上一期|Previous|前へ
下一期|Next|次へ
類型|Type|種類
支出|Expense|支出
收入|Income|収入
結餘|Balance|収支
分析對象|Analyze by|分析の対象
依分類|By category|カテゴリ別
依帳戶|By account|口座別
分析|Analysis|分析
名稱|Name|名前
筆數|Count|件数
占比|Share|割合
金額|Amount|金額
{0}分析 {1}|{0} analysis {1}|{0}分析 {1}
合計|Total|合計
{0}（{1} 筆，{2}）|{0} ({1} entries, {2})|{0}（{1}件、{2}）
帳戶資產占比|Assets by account|口座別の資産割合
{0}　{1}|{0}  {1}|{0}　{1}
證券|Securities|証券
總欠款|Total debt|未払い合計
平均額度使用率|Average utilization|平均利用率
投入成本|Invested|投資額
目前價值|Current value|現在の価値
損益|Profit / loss|損益
{0} 筆|{0} entries|{0}件
啟用自動備份|Automatic backup|自動バックアップ
自動備份間隔|Backup interval|バックアップ間隔
{0} 小時|{0} hours|{0}時間
{0} 天|{0} days|{0}日
資料更動後自動備份|Back up after changes|変更後に自動バックアップ
自動備份|Automatic backup|自動バックアップ
App 開啟時執行。每次備份存成一個檔案，超過保留份數時刪除最舊的；舊版的每日備份不會刪除。|Runs while the app is open. Each backup is its own file; the oldest beyond the number kept are deleted. Daily files from older versions are not deleted.|アプリの起動中に実行します。バックアップごとに1ファイルを作り、保存数を超えた古いものを削除します。旧バージョンの日別ファイルは削除しません。
保留份數|Backups to keep|保存数
{0} 份|{0}|{0}件
上次備份：{0}|Last backup: {0}|前回のバックアップ：{0}
上次失敗：{0}|Last error: {0}|前回のエラー：{0}
立即備份|Back up now|今すぐバックアップ
重新讀取備份清單|Reload backup list|一覧を再読み込み
從備份還原（點一下）|Restore from backup (tap)|バックアップから復元（タップ）
還沒有備份|No backups yet|バックアップはまだありません
還原會取代目前所有資料|Restoring replaces all current data|復元すると現在のデータはすべて置き換わります
取代並還原|Replace and restore|置き換えて復元
已還原|Restored|復元しました
匯出失敗|Export failed|書き出しに失敗しました
備份完成|Backup complete|バックアップが完了しました
失敗：{0}|Failed: {0}|失敗：{0}
預算範圍|Budget range|予算の範囲
本期|This period|今期
當日可用|Today|本日分
查看|View|表示
剩餘 · 已用 {0}%|left · {0}% used|残り · {0}% 使用
預算 {0}|Budget {0}|予算 {0}
已用 {0}|Spent {0}|使用 {0}
剩餘|Remaining|残り
新增共享額度池|New shared pool|共有枠を追加
結餘自動轉帳|Auto-save leftovers|残額の自動振替
結餘存入帳戶|Move leftover to account|残額を口座へ
這一期還沒有預算|No budget for this period|この期間の予算はまだありません
沿用上期預算|Copy previous budget|前期の予算をコピー
預算|Budget|予算
新增預算|New budget|予算を追加
剩 {0}|{0} left|残り {0}
今日可用 {0}|Today {0}|本日分 {0}
日均|Daily|日割り
分類|Category|カテゴリ
金額方式|Amount type|金額の方式
固定金額|Fixed|固定額
每日金額|Amount per day|1日の金額
本期金額|Amount for period|期間の金額
適用日期|Days|適用日
規則|Rule|ルール
依星期|Weekdays|曜日
依日期|Dates|日付
刪除預算|Delete budget|予算を削除
編輯預算|Edit budget|予算を編集
請選擇分類|Choose a category|カテゴリを選んでください
整期結餘|Whole period leftover|期間全体の残額
固定預算在期間結束後轉帳；日均預算每天結算前一天。轉出帳戶餘額不足時，下次開啟 App 再試。|Fixed budgets transfer after the period ends; daily budgets settle the previous day. If the source lacks money, it retries next launch.|固定予算は期間終了後、日割り予算は前日分を毎日振り替えます。残高不足の場合は次回起動時に再試行します。
存到 {0}|To {0}|{0} へ
轉出帳戶|From account|出金口座
轉入帳戶|To account|入金口座
啟用|Turn on|有効にする
關閉自動轉帳|Turn off auto-transfer|自動振替をオフ
自動轉帳|Auto-transfer|自動振替
上個月|Previous month|前の月
下個月|Next month|次の月
{0} 的交易|Entries on {0}|{0} の取引
這一天沒有交易|No entries on this day|この日の取引はありません
交易日曆|Calendar|カレンダー
還沒有信用卡|No credit cards yet|クレジットカードはまだありません
新增信用卡|New card|カードを追加
繳款|Pay|支払う
額度使用率|Utilization|利用率
帳單（{0} 結帳）|Statement (closed {0})|請求（{0} 締め）
尚未繳清|Unpaid|未払い
已逾期，繳款日|Overdue, due|支払期限超過
在帳戶詳情設定結帳日後顯示帳單|Set a closing day in account details to see statements|口座の詳細で締め日を設定すると請求が表示されます
帳單紀錄|Statements|請求履歴
本期消費|Charged this period|今期の利用額
明細 {0} 筆|{0} entries|明細 {0}件
{0} 至 {1}{2}|{0} to {1}{2}|{0} 〜 {1}{2}
（未出帳）| (open)|（未確定）
新增分類|New category|カテゴリを追加
分類名稱|Category name|カテゴリ名
目前使用匯入的圖片|Using an imported picture|取り込んだ画像を使用中
從照片匯入圖示|Import from Photos|写真から取り込む
從檔案匯入圖示|Import from Files|ファイルから取り込む
無法讀取這個圖片|Could not read this image|この画像を読み込めません
新增交易時的預設值|Defaults for new entries|新規取引の初期値
報銷|Reimbursable|精算対象
紀錄預算|Count in budget|予算に含める
紀錄收支|Count in analysis|集計に含める
恢復分類|Restore category|カテゴリを復元
封存分類|Archive category|カテゴリをアーカイブ
分類詳情|Category details|カテゴリの詳細
待請款支出|Expenses to claim|未請求の支出
記帳時在附加資訊開啟「報銷」，就會出現在這裡|Turn on Reimbursable in an entry's details and it appears here|記帳の詳細で「精算対象」をオンにするとここに表示されます
手動明細|Manual lines|手入力の明細
項目|Item|項目
加入|Add|追加
請款單名稱|Claim title|請求書名
建立請款單（{0} 筆）|Create claim ({0})|請求書を作成（{0}件）
代收款（收款時可沖銷）|Advances (can offset payments)|預り金（入金時に相殺可）
代收|Advance|預り金
刪除|Delete|削除
新增代收款|New advance|預り金を追加
請款單|Claims|請求書
還沒有請款單|No claims yet|請求書はまだありません
收款|Receive|入金
報銷與請款單|Claims|経費精算
刪除請款單？支出會回到待請款，收款紀錄一併刪除。|Delete this claim? Expenses return to the unclaimed list and payments are removed.|請求書を削除しますか？支出は未請求に戻り、入金記録も削除されます。
已收款 {0}|Received {0}|入金済み {0}
部分收款 · 剩餘 {0}|Partly received · {0} left|一部入金 · 残り {0}
草稿|Draft|下書き
已送出|Submitted|提出済み
審核中|In review|審査中
已核准|Approved|承認済み
已退回|Rejected|差し戻し
{0} · {1} 筆|{0} · {1} items|{0} · {1}件
開始審核|Start review|審査開始
撤回|Withdraw|取り下げ
核准|Approve|承認
退回|Reject|差し戻す
改回草稿|Back to draft|下書きに戻す
送出|Submit|提出
請選擇帳戶|Choose an account|口座を選んでください
{0}　剩餘 {1}|{0}  {1} left|{0}　残り {1}
入帳金額（空白＝全部）|Amount (blank = all)|入金額（空欄＝全額）
收款帳戶|Receiving account|入金口座
用代收款沖銷（可用 {0}）|Offset with advances ({0} available)|預り金で相殺（利用可能 {0}）
日期|Date|日付
入帳帳戶|Booking account|入金口座
備註|Note|メモ
編輯請款單|Edit claim|請求書を編集
移除明細|Remove line|明細を削除
帳本同步與共同帳本是會員功能。|Ledger sync and sharing are member features.|帳簿の同期と共有はメンバー限定機能です。
會員權益|Membership|メンバーシップ
別人分享給你的帳本|Ledger shared with you|共有された帳簿
分享／管理成員|Share / manage members|共有・メンバー管理
開啟後用你的 iCloud 在裝置間同步。分享出去的帳本，成員也需要是會員。刪除自己的同步帳本會一併刪除雲端資料；還原備份後同步會自動關閉。|Syncs across your devices through your iCloud. People you share with need a membership too. Deleting your synced ledger also deletes its cloud data; restoring a backup turns sync off.|オンにすると iCloud で端末間を同期します。共有相手もメンバー登録が必要です。同期中の自分の帳簿を削除するとクラウドのデータも削除され、バックアップを復元すると同期はオフになります。
立即同步（含找回其他裝置的帳本）|Sync now (also fetches ledgers from other devices)|今すぐ同期（他の端末の帳簿も取得）
帳本同步與共享|Sync and sharing|同期と共有
分享失敗：{0}|Sharing failed: {0}|共有に失敗しました：{0}
帳本|Ledger|帳簿
匯出完整備份|Export full backup|完全バックアップを書き出す
從完整備份還原|Restore full backup|完全バックアップから復元
匯出時也可以選「儲存到檔案」自己挑位置。|You can also choose Save to Files to pick a location.|「ファイルに保存」で保存先を選ぶこともできます。
匯出|Export|書き出し
匯出目前帳本 CSV|Export this ledger as CSV|この帳簿を CSV で書き出す
匯入 SMB 的 JSON 備份|Import SMB JSON backup|SMB の JSON バックアップを取り込む
匯入 CSV 到目前帳本|Import CSV into this ledger|この帳簿に CSV を取り込む
匯入|Import|取り込み
SMB 備份會新增成另一個帳本，包含帳戶、分類、交易、借貸、證券、預算、存錢筒、訂閱和請款單。CSV 使用 SMB 匯出的欄位；重複匯入同一個檔案會產生重複交易。|An SMB backup is added as a new ledger, including loans, securities, budgets, jars, subscriptions and claims. CSV uses SMB's columns; importing the same file twice duplicates entries.|SMB のバックアップは新しい帳簿として追加され、貸借・証券・予算・貯金箱・サブスク・請求書も取り込みます。CSV は SMB の列形式です。同じファイルを二度取り込むと重複します。
備份與匯入|Backup and import|バックアップと取り込み
已匯入：{0}|Imported: {0}|取り込みました：{0}
CSV 需為 UTF-8 編碼|The CSV must be UTF-8|CSV は UTF-8 にしてください
讀取失敗：{0}|Read failed: {0}|読み込みに失敗しました：{0}
刪除退款|Delete refund|返金を削除
這筆由借貸、請款單或證券管理，請到該功能內修改|Managed by loans, claims or securities. Change it there.|貸借・請求書・証券で管理されています。各機能で変更してください。
退款|Refund|返金
快速新增|Quick add|クイック入力
編輯交易|Edit entry|取引を編集
刪除這筆交易？|Delete this entry?|この取引を削除しますか？
AI 記帳|AI bookkeeping|AI 記帳
金額（元）|Amount|金額
交易時間|Date and time|取引日時
附加資訊|Details|詳細
帳戶|Account|口座
倒退|Backspace|1文字削除
再記|Add another|続けて記帳
建立交易|Create|作成
附加項目|Add-ons|追加項目
減|Subtract|減算
加|Add|加算
新增附加項目|New add-on|追加項目を追加
完成|Done|完了
、|, |、
請輸入大於 0 的金額|Enter an amount above 0|0 より大きい金額を入力してください
請選擇轉入帳戶|Choose the receiving account|入金口座を選んでください
請填寫附加項目金額|Fill in the add-on amounts|追加項目の金額を入力してください
加上附加項目後金額需大於 0|The total with add-ons must be above 0|追加項目を含めた金額は 0 より大きくしてください
附加項目：{0}|Add-ons: {0}|追加項目：{0}
退款金額（空白＝{0}）|Refund amount (blank = {0})|返金額（空欄＝{0}）
退款帳戶|Refund account|返金先口座
儲存匯率|Save rates|レートを保存
不會自動更新。已記的交易沿用記帳當時的匯率，資產總額用目前匯率換算。|Not updated automatically. Past entries keep their rate; totals use the current one.|自動更新されません。過去の取引は記帳時のレート、資産合計は現在のレートで換算します。
匯率|Exchange rates|為替レート
{0} 匯率格式錯誤|Invalid rate for {0}|{0} のレートが正しくありません
已儲存|Saved|保存しました
新增|New|追加
方向|Direction|方向
加 +|Add +|加算 +
減 −|Subtract −|減算 −
附加項目（左滑刪除）|Add-ons (swipe to delete)|追加項目（左にスワイプで削除）
關鍵字|Keyword|キーワード
帳戶（選填）|Account (optional)|口座（任意）
不指定|Any|指定しない
新增規則|Add rule|ルールを追加
備註或 AI 記帳的文字包含關鍵字時，自動帶入分類與帳戶。|When a note or AI text contains the keyword, its category and account are filled in.|メモや AI 記帳の文にキーワードがあると、カテゴリと口座を自動入力します。
規則（左滑刪除）|Rules (swipe to delete)|ルール（左にスワイプで削除）
自動分類規則|Auto rules|自動分類ルール
編輯共享額度池|Edit shared pool|共有枠を編集
本期總額|Period total|期間の合計
每日額度|Daily allowance|1日の枠
共用的分類 · {0}|Shared categories · {0}|共有するカテゴリ · {0}
刪除額度池|Delete pool|共有枠を削除
預算結餘|Budget leftover|予算の残額
存入帳戶|To account|入金先口座
登出 Google|Sign out of Google|Google からサインアウト
登入 Google|Sign in with Google|Google でサインイン
備份存放在 Google Drive 的 App 專屬資料夾；StrawMB 看不到你的其他檔案。|Backups go to the app's own folder in Google Drive. StrawMB cannot see your other files.|バックアップは Google Drive のアプリ専用フォルダーに保存されます。他のファイルは StrawMB から見えません。
{0} · {1}|{0} · {1}|{0} · {1}
請選擇|Choose|選択してください
+ 快速新增|+ Quick add|+ クイック入力
首頁|Home|ホーム
今天過得怎樣|How is your day?|今日はどんな一日？
交易紀錄|Entries|取引履歴
{0} 共 {1} 筆|{0}: {1} entries|{0} 全{1}件
目前還沒有符合範圍的交易，先快速新增第一筆紀錄。|No entries in this range yet. Add your first one.|この期間の取引はまだありません。最初の記録を追加しましょう。
立即記帳|Add entry|記帳する
收 {0}|In {0}|収 {0}
支 {0}|Out {0}|支 {0}
搜尋交易|Search|取引を検索
查看範圍|Range|表示範囲
日|Day|日
今年|This year|今年
本月|This month|今月
今天|Today|今日
調整期間|Change period|期間を変更
還沒有存錢筒|No savings jars yet|貯金箱はまだありません
存錢筒|Savings jars|貯金箱
新增存錢筒|New jar|貯金箱を追加
存入|Deposit|入金
提領|Withdraw|引き出し
目標 {0} · {1}%|Goal {0} · {1}%|目標 {0} · {1}%
不限目標|No goal|目標なし
自動存錢已暫停|Auto-save paused|自動積立は停止中
下次自動存 {0}|Next auto-save {0}|次回の自動積立 {0}
確認|Confirm|確認
撤回並刪除已存帳密|Withdraw and delete the saved login|同意を撤回して保存した認証情報を削除
期初欠款（之後的交易另外累加）|Opening debt (later entries are added on top)|期首の負債（以後の取引は別途加算）
這筆交易已有退款，金額不可小於退款金額，也不能改類型|This entry has a refund: it cannot go below the refunded amount or change type|返金があるため、返金額未満や種類の変更はできません
帳戶已封存或刪除，請重新對應帳戶|The account is archived or deleted; map the bank account again|口座がアーカイブ済みか削除済みです。対応付けし直してください
可能已記過|May already be recorded|記帳済みの可能性あり
可能重複|Possible duplicate|重複の可能性あり
待匯入清單無法儲存，下次同步會再試|The waiting list could not be saved. The next sync will try again.|取り込み待ちリストを保存できません。次回の同期で再試行します。
確定嗎？|Are you sure?|よろしいですか？
確認待匯入（{0}）|Review pending ({0})|取込待ちを確認（{0}）
目標金額（選填）|Goal amount (optional)|目標金額（任意）
自動存錢|Auto-save|自動積立
每次金額|Amount each time|1回の金額
編輯存錢筒|Edit jar|貯金箱を編集
目標金額格式錯誤|Invalid goal amount|目標金額の形式が正しくありません
請輸入每次金額|Enter the amount each time|1回の金額を入力してください
新增帳本|New ledger|帳簿を追加
編輯帳本|Edit ledger|帳簿を編集
刪除帳本|Delete ledger|帳簿を削除
刪除「{0}」和裡面的全部資料？無法復原。|Delete {0} and everything in it? This cannot be undone.|「{0}」と中のデータをすべて削除しますか？元に戻せません。
概覽|Overview|概要
應收|Receivable|受取予定
應付|Payable|支払予定
狀態|Status|状態
進行中|Open|進行中
已結束|Finished|完了
目前沒有已結束借貸|No finished loans|完了した貸借はありません
目前沒有進行中借貸|No open loans|進行中の貸借はありません
借貸清單|Loans|貸借一覧
新增借貸|New loan|貸借を追加
該人欠你|They owe you|相手があなたに借りています
你欠該人|You owe them|あなたが相手に借りています
批量收回|Collect in bulk|まとめて回収
批量歸還|Repay in bulk|まとめて返済
 · 到期 {0}| · due {0}| · 期限 {0}
已結清|Settled|完済
剩餘 {0}|{0} left|残り {0}
借出（應收）|Lent (receivable)|貸付（受取）
借入（應付）|Borrowed (payable)|借入（支払）
本金|Principal|元金
預設利息|Preset interest|予定利息
開始日期|Start date|開始日
到期日|Due date|期限
已還本金 / 利息|Repaid principal / interest|返済済み元金 / 利息
收回紀錄（左滑刪除）|Collections (swipe to delete)|回収記録（左にスワイプで削除）
歸還紀錄（左滑刪除）|Repayments (swipe to delete)|返済記録（左にスワイプで削除）
無|None|なし
 · 利息 {0}| · interest {0}| · 利息 {0}
收回|Collect|回収
歸還|Repay|返済
完成借貸|Mark complete|完了にする
恢復借貸|Reopen|再開する
變更本金／入帳帳戶／到期日|Change principal / account / due date|元金・口座・期限を変更
刪除借貸|Delete loan|貸借を削除
借貸明細|Loan details|貸借の詳細
刪除這筆借貸？相關的金流紀錄會一併刪除。|Delete this loan? Its cash records are removed too.|この貸借を削除しますか？関連する入出金記録も削除されます。
找不到借貸資料|Loan not found|貸借が見つかりません
儲存失敗|Save failed|保存に失敗しました
借貸方向|Loan type|貸借の種類
對象名稱|Person|相手の名前
本金（元）|Principal|元金
預設利息（元，可選）|Preset interest (optional)|予定利息（任意）
到期日（可選）|Due date (optional)|期限（任意）
請輸入大於 0 的本金|Enter a principal above 0|0 より大きい元金を入力してください
利息格式錯誤|Invalid interest|利息の形式が正しくありません
金額（剩餘 {0}）|Amount ({0} left)|金額（残り {0}）
超過剩餘本金的 {0} 將計為利息|{0} above the principal counts as interest|元金を超える {0} は利息になります
金額（最多 {0}）|Amount (max {0})|金額（最大 {0}）
由較早的借貸先抵扣|Older loans are settled first|古い貸借から順に充当します
變更借貸|Change loan|貸借を変更
不可使用|Not available|利用不可
多帳本|Ledgers|帳簿数
最多 1 個|Up to 1|1つまで
AI 記帳每日次數|AI entries per day|AI 記帳の1日回数
每天 5 次|5 a day|1日5回
帳戶數|Accounts|口座数
最多 3 個|Up to 3|3つまで
存錢筒數|Savings jars|貯金箱の数
借貸筆數|Loans|貸借の件数
最多 5 筆|Up to 5|5件まで
報銷筆數|Reimbursable entries|立替の件数
訂閱項目|Subscriptions|サブスク項目
帳本同步與共同帳本|Sync and shared ledgers|同期と共有帳簿
目前方案|Current plan|現在のプラン
方案對比（免費版 / 會員）|Compare (free / member)|プラン比較（無料 / メンバー）
帳本同步|Sync|帳簿の同期
可使用|Available|利用可
無限制|Unlimited|無制限
1 個月會員|1-month membership|1か月メンバー
／月|/month|／月
首次 3 天免費，之後自動續訂|3 days free, then renews automatically|初回3日間無料、その後自動更新
自動續訂，可隨時取消|Renews automatically, cancel any time|自動更新、いつでも解約可能
3 天免費|3 days free|3日間無料
永久會員|Lifetime membership|永久メンバー
付一次，永久使用|Pay once, use forever|一度の支払いでずっと利用
一次買斷|One-time|買い切り
讀取商店價格|Load prices|価格を読み込む
月訂閱到期前 24 小時自動續訂，可隨時在 Apple ID 的訂閱項目取消。|The monthly plan renews 24 hours before it ends. Cancel any time in your Apple ID subscriptions.|月額プランは期限の24時間前に自動更新されます。Apple ID のサブスクリプションからいつでも解約できます。
恢復購買|Restore purchases|購入を復元
優惠代碼兌換|Redeem code|コードを使う
管理訂閱|Manage subscription|サブスクの管理
使用條款|Terms of use|利用規約
隱私權政策|Privacy policy|プライバシーポリシー
會員|Member|メンバー
免費版|Free|無料版
伺服器|Server|サーバー
主機名稱|Host name|ホスト名
連接埠|Port|ポート
資料夾（可空白）|Folder (optional)|フォルダー（任意）
帳號|User name|ユーザー名
密碼|Password|パスワード
功能|Features|機能
設定|Settings|設定
一般功能|General|基本機能
借貸|Loans|貸借
訂閱追蹤|Subscriptions|サブスク管理
進階功能|Advanced|拡張機能
尚未移植|Not ported yet|未対応
電子發票、銀行同步（需要外部服務）|E-invoices and bank sync (need external services)|電子インボイス・銀行連携（外部サービスが必要）
週期|Schedule|周期
每 {0} {1}|Every {0} {1}|{0}{1}ごと
天|days|日
個月|months|か月
單位|Unit|単位
扣款日|Charge day|引き落とし日
同開始日|Same as start|開始日と同じ
暫停|Paused|一時停止
搜尋備註、分類、帳戶或金額|Search note, category, account or amount|メモ・カテゴリ・口座・金額で検索
限定日期範圍|Limit date range|期間を指定
結束日期|End date|終了日
共 {0} 筆|{0} results|全{0}件
找不到符合的交易|No matching entries|該当する取引はありません
選取|Select|選択
全選|Select all|すべて選択
改分類|Change category|カテゴリ変更
批次編輯|Batch edit|一括編集
刪除 {0}|Delete {0}|{0}件削除
刪除 {0} 筆交易？|Delete {0} entries?|{0}件の取引を削除しますか？
有 {0} 筆類型不符或由其他功能管理，未變更|{0} entries were left unchanged (wrong type or managed elsewhere)|{0}件は種類が違うか他の機能で管理中のため変更していません
批次編輯 {0} 筆|Edit {0} entries|{0}件を一括編集
可報銷|Reimbursable|精算対象
計入預算|Count in budget|予算に含める
不變|No change|変更しない
取代|Replace|置き換え
附加在後|Append|末尾に追加
清除|Clear|消去
備註內容|Note text|メモの内容
投資摘要|Portfolio|投資サマリー
未實現顯示|Show unrealized as|評価の表示
市值估價|Market value|時価評価
只認成本|Cost only|取得原価
總投入|Invested|投資総額
市值|Market value|時価
市值與投入差額|Gain over cost|時価と投資額の差
計入總資產|Counted in assets|総資産に計上
尚未新增有價證券|No securities yet|有価証券はまだありません
{0} 股 · 投入 {1}|{0} shares · invested {1}|{0}株 · 投資 {1}
新增標的|New security|銘柄を追加
持有股數|Shares held|保有株数
{0} 股|{0} shares|{0}株
手動市價|Manual price|手入力の株価
{0}（{1}）|{0} ({1})|{0}（{1}）
未設定，以均價估|Not set, using average cost|未設定（平均単価で評価）
交割帳戶|Settlement account|決済口座
編輯標的／更新市價|Edit / update price|銘柄を編集・株価を更新
買入|Buy|買付
賣出／回收|Sell / recover|売却・回収
買賣／交割紀錄|Trades|売買・受渡記録
尚無買賣紀錄|No trades yet|売買記録はまだありません
刪除標的|Delete security|銘柄を削除
確定刪除此標的與其流水？已入帳交割會一併回滾。|Delete this security and its trades? Booked settlements are reversed.|この銘柄と取引を削除しますか？記帳済みの受渡も取り消されます。
找不到證券標的|Security not found|銘柄が見つかりません
排程中|Scheduled|予定
已入帳|Booked|記帳済み
已取消|Cancelled|取消済み
{0} {1}|{0} {1}|{0} {1}
（只記資金）| (funds only)|（資金のみ）
{0} 股 @ {1}|{0} shares @ {1}|{0}株 @ {1}
{0} · 交割 {1} · {2}|{0} · settles {1} · {2}|{0} · 受渡 {1} · {2}
提前確認|Confirm early|前倒しで確定
改期|Reschedule|日付を変更
取消交割|Cancel settlement|受渡を取り消す
編輯標的|Edit security|銘柄を編集
代碼|Symbol|コード
股票|Stock|株式
手動市價（選填）|Manual price (optional)|株価（任意）
價格格式錯誤|Invalid price|価格の形式が正しくありません
紀錄模式|Record mode|記録方式
完整持倉|Full position|保有株数あり
只記資金|Funds only|資金のみ
回收金額|Amount received|回収額
對應本金|Matching principal|対応する元金
對應本金（空白＝該筆剩餘全部）|Principal (blank = all left in that lot)|対応元金（空欄＝残り全部）
股數|Shares|株数
單價|Price per share|単価
手續費|Fee|手数料
手續費方式|Fee handling|手数料の扱い
併入成本|Add to cost|取得価額に含める
從回收扣|Deduct from proceeds|受取額から差引
對應買入（可選）|Matching buy (optional)|対応する買付（任意）
不對應（依平均成本）|None (average cost)|指定なし（平均原価）
剩 {0} 股 · |{0} shares left · |残り{0}株 ·
{0} · {1}成本 {2}|{0} · {1}cost {2}|{0} · {1}原価 {2}
成交日|Trade date|約定日
交割日|Settlement date|受渡日
交割日到了才扣款或入帳（預設成交後兩個交易日）。|Money moves on the settlement date (default two trading days after).|受渡日に入出金します（初期値は約定の2営業日後）。
請選擇交割帳戶|Choose a settlement account|決済口座を選んでください
股數或單價格式錯誤|Invalid shares or price|株数か単価の形式が正しくありません
帳本與記帳|Ledger and entries|帳簿と記帳
帳本管理|Ledgers|帳簿管理
分類管理|Categories|カテゴリ管理
資料與備份|Data and backup|データとバックアップ
資料管理與備份|Data and backup|データ管理とバックアップ
介面與安全|Interface and security|表示とセキュリティ
主題|Theme|テーマ
開啟 App 需驗證|Require unlock|起動時に認証
每日記帳提醒|Daily reminder|毎日の記帳リマインダー
提醒時間|Reminder time|通知時刻
信用卡繳款提醒|Card payment reminder|カード支払リマインダー
依發薪日劃分期間|Periods by pay day|給料日で期間を区切る
發薪日：每月 {0} 日|Pay day: {0}|給料日：毎月{0}日
預算期間|Budget period|予算期間
關閉時以曆月計算。開啟後，期間從發薪日（含）起算，到下次發薪日前一天為止；29 到 31 日在短月會落在月底。|Off: calendar months. On: from pay day up to the day before the next one; days 29 to 31 fall on the last day of short months.|オフは暦月です。オンにすると給料日から次の給料日の前日までになります。29〜31日は短い月では月末になります。
版本資訊|Version|バージョン
會員與關於|Membership and about|メンバーと情報
圖示：Font Awesome Free by Fonticons, Inc.（CC BY 4.0）。|Icons: Font Awesome Free by Fonticons, Inc. (CC BY 4.0).|アイコン：Font Awesome Free by Fonticons, Inc.（CC BY 4.0）。
還沒有訂閱項目|No subscriptions yet|サブスクはまだありません
已暫停|Paused|停止中
下次扣款 {0}|Next charge {0}|次回の引き落とし {0}
新增訂閱|New subscription|サブスクを追加
備註（選填）|Note (optional)|メモ（任意）
開始日期若在過去，儲存後會補記到今天為止的每一期。|A start date in the past records every period up to today.|開始日が過去の場合、今日までの各回分をまとめて記帳します。
刪除訂閱|Delete subscription|サブスクを削除
編輯訂閱|Edit subscription|サブスクを編集
請選擇帳戶與分類|Choose an account and a category|口座とカテゴリを選んでください
辨識|Recognize|読み取る
沒有辨識到金額|No amount recognized|金額を読み取れませんでした
輸入內容|Input|入力内容
例：昨天午餐120 現金。一行一筆。在本機依規則辨識，內容不會傳出手機。|Write in Chinese, for example: 昨天午餐120 現金. One entry per line. Parsed on device; nothing leaves your phone.|中国語で入力します（例：昨天午餐120 現金）。1行1件。端末内で解析し、内容は外部に送りません。
辨識結果（左滑移除）|Results (swipe to remove)|読み取り結果（左にスワイプで除外）
建立 {0} 筆|Create {0}|{0}件を作成
轉帳 → {0}|Transfer → {0}|振替 → {0}
收入 · {0}|Income · {0}|収入 · {0}
支出 · {0}|Expense · {0}|支出 · {0}
個人|Personal|個人
錢包|Wallet|財布
步驟 {0} / 2|Step {0} / 2|ステップ {0} / 2
兩個步驟完成初始化：建立帳本、建立帳戶。|Two steps to get started: a ledger and an account.|2ステップで準備完了：帳簿と口座を作成します。
帳本名稱|Ledger name|帳簿名
請輸入帳本名稱|Enter a ledger name|帳簿名を入力
下一步|Next|次へ
恢復備份|Restore a backup|バックアップを復元
選擇 StrawMB 或 SMB 的備份檔（可從 iCloud Drive 或 Google Drive 選取）。|Pick a StrawMB or SMB backup (from iCloud Drive or Google Drive).|StrawMB または SMB のバックアップを選びます（iCloud Drive や Google Drive から選択可）。
第一個帳戶|First account|最初の口座
群組名稱（例如：現金 / 銀行）|Group name (e.g. Cash / Bank)|グループ名（例：現金 / 銀行）
帳戶名稱（例如：錢包）|Account name (e.g. Wallet)|口座名（例：財布）
帳戶幣別|Currency|通貨
開始使用|Get started|はじめる
上一步|Back|戻る
歡迎使用 StrawMB|Welcome to StrawMB|StrawMB へようこそ
特色功能介紹|What you can do|主な機能
底部「功能」頁可以打開信用卡、訂閱、存錢筒、借貸、請款與證券。|The Features tab opens credit cards, subscriptions, jars, loans, claims and securities.|下部の「機能」タブでカード、サブスク、貯金箱、貸借、経費精算、証券を開けます。
備份你的帳本|Back up your ledger|帳簿をバックアップ
設定 →「備份與匯入」可匯出到 iCloud Drive、Google Drive，或備份到 WebDAV／SFTP。也能匯入 SMB 的備份。|Settings → Backup and import exports to iCloud Drive or Google Drive, or backs up to WebDAV / SFTP. SMB backups can be imported.|「設定 → バックアップと取り込み」で iCloud Drive、Google Drive、WebDAV／SFTP に保存できます。SMB のバックアップも取り込めます。
免費版有帳本、帳戶等數量限制。設定 →「會員權益」可訂閱（首次 3 天免費）或購買永久會員。|The free plan limits ledgers, accounts and more. Settings → Membership offers a subscription (3 days free) or a lifetime purchase.|無料版は帳簿や口座の数に制限があります。「設定 → メンバーシップ」で月額（初回3日間無料）か買い切りを選べます。
第 {0} / {1} 步|{0} of {1}|{0} / {1}
完成並進入首頁|Finish|完了してホームへ
先開始使用|Skip for now|あとで見る
語言|Language|言語
一|Mon|月
二|Tue|火
三|Wed|水
四|Thu|木
五|Fri|金
六|Sat|土
只有草稿或已退回的請款單可以修改|Only draft or rejected claims can be changed|下書きか差し戻しの請求書だけ変更できます
請選擇尚未請款的支出或新增明細|Choose unclaimed expenses or add a line|未請求の支出を選ぶか明細を追加してください
支出分類|Expense category|支出カテゴリ
預算金額必須大於 0|The budget must be above 0|予算は 0 より大きくしてください
請選擇日均的日期|Choose the days for the daily budget|日割りの適用日を選んでください
這個分類已在共享額度池|This category is already in a shared pool|このカテゴリは共有枠に含まれています
這個分類本期已經有預算|This category already has a budget this period|このカテゴリは今期の予算があります
請選擇新台幣帳戶|Choose TWD accounts|台湾ドルの口座を選んでください
轉出與轉入帳戶不可相同|The two accounts must differ|出金と入金の口座は別にしてください
存錢罐不可作為轉出帳戶|A savings jar cannot be the source|貯金箱は出金口座にできません
請選擇支出分類|Choose expense categories|支出カテゴリを選んでください
有分類本期已經有預算|A category already has a budget this period|今期すでに予算があるカテゴリがあります
金額必須大於 0|The amount must be above 0|金額は 0 より大きくしてください
匯率或幣別格式錯誤|Invalid rate or currency|レートか通貨の形式が正しくありません
全部交易|All entries|すべての取引
{0} 年|{0}|{0}年
名稱不可為空|The name is required|名前を入力してください
找不到{0}|{0} not found|{0}が見つかりません
{0} 不屬於此帳本|{0} belongs to another ledger|{0}はこの帳簿のものではありません
分類為{0}，不可用於{1}交易|A {0} category cannot be used for a {1} entry|{0}のカテゴリは{1}の取引に使えません
日期格式錯誤：{0}|Invalid date: {0}|日付の形式が正しくありません：{0}
金額超過上限|The amount is too large|金額が上限を超えています
發薪日需介於 1 到 31，目前為 {0}|Pay day must be 1 to 31, got {0}|給料日は1〜31です（現在 {0}）
幣別格式錯誤|Invalid currency|通貨の形式が正しくありません
已有交易的帳戶不能改幣別|An account with entries cannot change currency|取引のある口座は通貨を変更できません
交易|Entry|取引
此類交易由借貸、請款或證券產生|This kind of entry comes from loans, claims or securities|この種類の取引は貸借・精算・証券から作成されます
存錢罐僅支援存入與提取，請使用轉帳|Jars only take transfers in and out|貯金箱は振替のみ利用できます
請先到設定填寫 {0} 匯率|Set the {0} rate in Settings first|先に設定で {0} のレートを入力してください
這筆交易由借貸、請款單、證券或匯入調整管理，不能在這裡修改|Managed by loans, claims, securities or imports; it cannot be changed here|貸借・請求書・証券・取込調整で管理されているため、ここでは変更できません
存錢罐不可直接作為借貸帳戶|A savings jar cannot be a loan account|貯金箱は貸借口座にできません
此借貸已結清|This loan is settled|この貸借は完済しています
找不到可批量處理的借貸|No loans to process in bulk|まとめて処理できる貸借がありません
批量金額不可大於對象剩餘總額|The amount exceeds what is left|金額が残高合計を超えています
本金不可小於已還本金|Principal cannot be below what was repaid|元金は返済済み額より小さくできません
已沖銷過的代收款不能刪除，請先刪除使用它的請款單|A used advance cannot be deleted; delete the claim that used it first|使用済みの預り金は削除できません。先に使用した請求書を削除してください
借貸、請款與證券目前僅支援新台幣帳戶|Loans, claims and securities support TWD accounts only|貸借・精算・証券は台湾ドル口座のみ対応です
已有入帳紀錄，無法變更狀態|Payments exist; the status cannot change|入金記録があるため状態を変更できません
狀態不可由 {0} 轉為 {1}|Cannot change status from {0} to {1}|状態を {0} から {1} に変更できません
未收款的請款單|Unpaid claim|未入金の請求書
已退回的請款單不能入帳|A rejected claim cannot receive money|差し戻した請求書には入金できません
入帳金額必須大於 0|The amount must be above 0|入金額は 0 より大きくしてください
入帳金額不可超過剩餘未收|The amount exceeds what is left|入金額が未収残高を超えています
免費版最多可建立 1 個帳本|The free plan allows 1 ledger|無料版の帳簿は1つまでです
免費版帳戶最多 3 個|The free plan allows 3 accounts|無料版の口座は3つまでです
免費版存錢罐最多 1 個|The free plan allows 1 savings jar|無料版の貯金箱は1つまでです
免費版借貸最多 5 筆|The free plan allows 5 loans|無料版の貸借は5件までです
免費版報銷最多 5 筆|The free plan allows 5 claims|無料版の精算は5件までです
免費版訂閱項目最多 1 個|The free plan allows 1 subscription|無料版のサブスクは1件までです
免費版 AI 記帳每日最多 5 次|The free plan allows 5 AI entries a day|無料版の AI 記帳は1日5回までです
自動存錢來源帳戶不可為存錢罐|The auto-save source cannot be a jar|自動積立の出金元に貯金箱は使えません
自動存錢來源帳戶需與存錢罐幣別相同|The source must use the jar's currency|出金元は貯金箱と同じ通貨にしてください
週期必須介於 1 到 999|The interval must be 1 to 999|周期は1〜999です
原始交易|Original entry|元の取引
只有收入或支出可以建立退款|Only income or expenses can be refunded|返金できるのは収入か支出だけです
此交易不可建立退款|This entry cannot be refunded|この取引は返金できません
此交易已建立退款|This entry already has a refund|この取引は返金済みです
退款扣除金額必須大於 0|The refund must be above 0|返金額は 0 より大きくしてください
退款扣除金額不可超過原始交易金額|The refund exceeds the original amount|返金額が元の金額を超えています
退款帳戶幣別必須與原交易帳戶一致|The refund account must use the same currency|返金先は元の口座と同じ通貨にしてください
證券標的|Security|銘柄
股數與單價必須大於 0|Shares and price must be above 0|株数と単価は 0 より大きくしてください
賣出股數不可超過目前持倉|You cannot sell more than you hold|保有数を超えて売却できません
找不到可平倉的買入交易|No matching buy to close|対応する買付が見つかりません
對應成本不可超過該筆買入剩餘|The cost exceeds what is left in that buy|原価がその買付の残りを超えています
賣出股數不可超過該筆買入剩餘|The shares exceed what is left in that buy|株数がその買付の残りを超えています
請填寫本金，且不可超過目前投入|Enter a principal no larger than what is invested|投資額以内の元金を入力してください
證券流水|Trade|証券取引
只有排程中的交割可以入帳|Only scheduled settlements can be booked|予定の受渡だけ記帳できます
已有對應賣出，請先處理賣出|Handle the matching sale first|先に対応する売却を処理してください
僅排程中的交割可改期|Only scheduled settlements can be moved|予定の受渡だけ日付を変更できます
請選擇新台幣交割帳戶|Choose a TWD settlement account|台湾ドルの決済口座を選んでください
帳本 {0}、帳戶 {1}、交易 {2}|ledgers {0}, accounts {1}, entries {2}|帳簿 {0}、口座 {1}、取引 {2}
借貸 {0}|loans {0}|貸借 {0}
證券 {0}|securities {0}|証券 {0}
存錢筒 {0}|jars {0}|貯金箱 {0}
訂閱 {0}|subscriptions {0}|サブスク {0}
請款單 {0}|claims {0}|請求書 {0}
略過 {0}|skipped {0}|スキップ {0}
請款單中 {0} 筆金額為 0 的明細未匯入|{0} claim items with no amount were not imported|金額が0の明細{0}件は取り込まれませんでした
CSV 至少需要標題與一筆資料|The CSV needs a header and at least one row|CSV には見出しと1行以上のデータが必要です
CSV 缺少欄位：{0}|The CSV is missing columns: {0}|CSV に列がありません：{0}
不是有效的 JSON 檔|Not a valid JSON file|有効な JSON ファイルではありません
這不是 StrawMoneyBook 的 JSON 備份|This is not a StrawMoneyBook JSON backup|StrawMoneyBook の JSON バックアップではありません
還款金額不可大於借貸剩餘金額|The repayment exceeds what is left|返済額が残高を超えています
轉出金額（含附加項目）需大於 0|The amount with add-ons must be above 0|追加項目を含む金額は 0 より大きくしてください
帳本檔無法讀取：{0}|The ledger file cannot be read: {0}|帳簿ファイルを読み込めません：{0}
帳本檔由較新版本的 App 建立（格式 {0}），請先更新 App|This ledger was made by a newer version (format {0}). Update the app.|新しいバージョンで作られた帳簿です（形式 {0}）。アプリを更新してください
帳本檔內沒有任何帳本|The ledger file holds no ledger|帳簿ファイルに帳簿がありません
早餐|Breakfast|朝食
午餐|Lunch|昼食
晚餐|Dinner|夕食
飲食|Food|食費
文具|Stationery|文房具
書本|Books|書籍
學費|Tuition|学費
購物|Shopping|買い物
娛樂|Entertainment|娯楽
生活用品|Daily necessities|日用品
電子工具|Electronics|電子機器
交通|Transport|交通
醫療|Medical|医療
請客|Treating others|おごり
薪資|Salary|給料
零用錢|Allowance|お小遣い
利息|Interest|利息
利息支出|Interest expense|支払利息
利息收入|Interest income|受取利息
其他|Other|その他
投資收益|Investment income|投資収益
投資虧損|Investment loss|投資損失
教育|Education|教育
餐飲|Dining|飲食
優惠|Discount|割引
運費|Shipping|送料
稅金|Tax|税金
四捨五入調整|Rounding|端数調整
折價券|Coupon|クーポン
跟隨系統|System|システムに合わせる
匯出失敗：{0}|Export failed: {0}|書き出しに失敗しました：{0}
賣出|Sell|売却
帳本 {0}|ledgers {0}|帳簿 {0}
帳戶 {0}|accounts {0}|口座 {0}
交易 {0}|entries {0}|取引 {0}
iCloud、Google Drive、WebDAV、SFTP 上的備份和已同步到 iCloud 的帳本不會刪除。需要保留資料請先匯出備份。|Backups on iCloud, Google Drive, WebDAV and SFTP, and ledgers synced to iCloud, are kept. Export a backup first to keep a copy.|iCloud・Google Drive・WebDAV・SFTP のバックアップと iCloud に同期した帳簿は削除されません。残したい場合は先に書き出してください。
{0} 筆，待報銷 {1}|{0} items, {1} to claim|{0}件、未精算 {1}
上次同步：{0}。來源 open.er-api.com。|Last synced {0}. Source: open.er-api.com.|前回の同期：{0}。提供元 open.er-api.com。
主色|Accent|アクセント色
主題方案|Schemes|配色テーマ
今日可用|Today|本日分
代收 · {0}|Advance · {0}|預り金 · {0}
代收沖銷 {0}|Offset by advance {0}|預り金で相殺 {0}
借出 · {0}|Lent · {0}|貸付 · {0}
借出明細金額不可超過剩餘未收|A lent line cannot exceed what is still owed|貸付の明細は未回収額を超えられません
借出款項|Money lent|貸付金
刪除所有本機資料|Delete all data on this phone|端末内の全データを削除
加入請款單（{0}）|Add to claim ({0})|請求書に追加（{0}）
匯率來源沒有回應資料|The rate source returned no data|為替の提供元からデータを取得できません
匯率已更新|Rates updated|レートを更新しました
卡片|Cards|カード
卡片圓角|Corner radius|角の丸み
原支出 {0}|Original {0}|元の支出 {0}
取消全選|Deselect all|選択を解除
取消報銷|Undo reimbursement|精算を取り消す
合計 {0}|Total {0}|合計 {0}
同步中…|Syncing…|同期中…
同步間隔|Sync interval|同期間隔
報銷金額必須為大於或等於 0 的數字|The claim amount must be 0 or more|精算額は0以上にしてください
報銷金額（空白＝原支出）|Claim amount (blank = original)|精算額（空欄＝元の金額）
大|Large|大
子項目|Categories|対象カテゴリ
字體大小|Text size|文字サイズ
字體與版面|Text and layout|文字とレイアウト
小|Small|小
已報銷|Reimbursed|精算済み
已完成|Completed|完了
已收款金額|Received|入金済み
已用|Spent|使用済み
已退回或已收款的請款單不能修改|Rejected or paid claims cannot be changed|差し戻し・入金済みの請求書は変更できません
待報銷|Pending|未精算
手動輸入的值在下次自動同步時會被覆蓋。已記的交易沿用記帳當時的匯率，資產總額用目前匯率換算。|Manual values are replaced by the next automatic sync. Past entries keep their rate; totals use the current one.|手入力の値は次の自動同期で上書きされます。過去の取引は記帳時のレート、資産合計は現在のレートで換算します。
批次報銷（{0}）|Reimburse selected ({0})|まとめて精算（{0}）
撤銷收款並改回草稿|Undo receipts and return to draft|入金を取り消して下書きに戻す
收款紀錄|Receipts|入金記録
文字|Text|文字
新增請款單|New claim|請求書を追加
明細|Items|明細
有外幣帳戶時，開啟 App 會自動同步。來源 open.er-api.com。|Syncs when the app opens if you have a foreign-currency account. Source: open.er-api.com.|外貨口座があれば起動時に同期します。提供元 open.er-api.com。
本期交易|Entries this period|今期の取引
標準|Default|標準
標記已報銷|Mark reimbursed|精算済みにする
此交易不是可報銷項目|This entry is not reimbursable|この取引は精算対象ではありません
沒有已報銷的支出|No reimbursed expenses|精算済みの支出はありません
沒有待請款支出|No expenses to claim|未請求の支出はありません
特大|Extra large|特大
用代收款沖銷|Offset with advances|預り金で相殺
確定刪除？無法復原。|Delete for good? This cannot be undone.|削除しますか？元に戻せません。
立即同步匯率|Sync rates now|今すぐレートを同期
繼續刪除|Continue|削除に進む
背景|Background|背景
自動同步匯率|Sync rates automatically|レートを自動同期
自訂顏色|Custom colours|色のカスタマイズ
至少要保留一個帳本|Keep at least one ledger|帳簿は1つ以上必要です
設定報銷金額|Set claim amount|精算額を設定
請款淨額不可低於已入帳金額|The claim cannot be less than what was received|請求額は入金済み額より小さくできません
請款金額|Claim total|請求額
這一期還沒有交易|No entries this period|今期の取引はありません
這張請款單產生的代收款已被使用，請先取消使用它的報銷|An advance from this claim was used. Undo that reimbursement first.|この請求書の預り金は使用済みです。先にその精算を取り消してください。
這支手機上的帳本、設定和儲存的密碼會全部刪除。|Ledgers, settings and saved passwords on this phone will all be deleted.|この端末の帳簿・設定・保存したパスワードがすべて削除されます。
這筆支出在收款中的請款單上，請從請款單收款|This expense is on a claim being paid; receive it from the claim|この支出は入金中の請求書にあります。請求書から入金してください
這筆支出已報銷|This expense is already reimbursed|この支出は精算済みです
這筆是代收款|This is an advance|これは預り金です
這筆是由請款單收款，請到請款單取消。|This was received through a claim; undo it there.|請求書から入金されています。請求書で取り消してください。
還原預設主題|Restore default theme|テーマを初期化
金額（空白＝全部）|Amount (blank = all)|金額（空欄＝全額）
預覽|Preview|プレビュー
額度池詳情|Pool details|共有枠の詳細
群組順序與名稱（點一下改名，按「編輯」拖曳排序）|Group order and names (tap to rename, Edit to drag)|グループの順番と名前（タップで変更、「編集」で並べ替え）
刪除帳戶|Delete account|口座を削除
刪除帳戶，保留資料|Delete account, keep data|口座を削除（データは残す）
刪除帳戶和資料|Delete account and data|口座とデータを削除
刪除「{0}」？目前餘額 {1}。可刪除的紀錄 {2} 筆；和其他帳戶的轉帳會保留。保留的資料之後可在「資料管理與備份 → 進階管理」刪除。刪除後無法復原。|Delete {0}? Balance {1}. Records that can be removed: {2}; transfers with other accounts stay. Kept data can be removed later in Data and backup → Advanced management. This cannot be undone.|「{0}」を削除しますか？残高 {1}。削除できる記録は {2} 件、他の口座との振替は残ります。残したデータは後で「データ管理とバックアップ → 詳細管理」で削除できます。元に戻せません。
刪除分類|Delete category|カテゴリを削除
刪除分類，保留資料|Delete category, keep data|カテゴリを削除（データは残す）
刪除分類和資料|Delete category and data|カテゴリとデータを削除
刪除「{0}」？可刪除的紀錄 {1} 筆，刪除資料會改變帳戶餘額。保留的資料之後可在「資料管理與備份 → 進階管理」刪除。刪除後無法復原。|Delete {0}? Records that can be removed: {1}; removing them changes account balances. Kept data can be removed later in Data and backup → Advanced management. This cannot be undone.|「{0}」を削除しますか？削除できる記録は {1} 件で、削除すると口座残高が変わります。残したデータは後で「データ管理とバックアップ → 詳細管理」で削除できます。元に戻せません。
有訂閱使用這個分類，請先修改或刪除訂閱|A subscription uses this category. Change or delete it first.|このカテゴリを使うサブスクがあります。先に変更または削除してください
請先刪除帳戶|Delete the account first|先に口座を削除してください
請先刪除分類|Delete the category first|先にカテゴリを削除してください
進階管理|Advanced management|詳細管理
補刪已刪除帳戶或分類留下的資料。|Remove data left by deleted accounts or categories.|削除した口座やカテゴリに残ったデータを削除します。
沒有已刪除帳戶或分類留下的資料|No data left by deleted accounts or categories|削除した口座やカテゴリのデータはありません
已刪除的帳戶|Deleted accounts|削除した口座
已刪除的分類|Deleted categories|削除したカテゴリ
刪除「{0}」的 {1} 筆紀錄？無法復原。|Delete {1} records of {0}? This cannot be undone.|「{0}」の記録 {1} 件を削除しますか？元に戻せません。
刪除資料|Delete data|データを削除
另有 {0} 筆會保留|{0} more records stay|ほかに {0} 件は残ります
刪除 {0} 筆紀錄|Delete {0} records|{0} 件の記録を削除
和其他帳戶之間的轉帳、跨帳戶退款，以及借貸、請款、證券產生的紀錄會保留。|Transfers and refunds shared with other accounts, and records made by loans, claims or securities, stay.|他の口座との振替や返金、貸借・請求・証券の記録は残ります。
已結帳的信用卡交易，以及借貸、請款、證券產生的紀錄會保留。|Billed card entries, and records made by loans, claims or securities, stay.|締め済みのカード取引と、貸借・請求・証券の記録は残ります。
刪除「{0}」？|Delete {0}?|「{0}」を削除しますか？
存錢罐請到存錢筒頁面刪除|Delete savings jars from the Savings jars page|貯金箱は貯金箱の画面で削除してください
有訂閱使用這個帳戶，請先修改或刪除訂閱|A subscription uses this account. Change or delete it first.|この口座を使うサブスクがあります。先に変更か削除してください
有自動存錢從這個帳戶扣款，請先修改|An auto-save takes money from this account. Change it first.|この口座から自動積立しています。先に変更してください
有結餘自動轉帳使用這個帳戶，請先修改|A leftover auto-transfer uses this account. Change it first.|この口座を使う残額の自動振替があります。先に変更してください
這個帳戶還有排程中的交割，請先處理|This account has scheduled settlements. Handle them first.|この口座には予定の受渡があります。先に処理してください
{0} 項|{0} items|{0} 件
代收項目|Advance item|立替項目
代收項目會在完成請款後建立代收紀錄|An advance record is created when the claim is completed|請求完了後に立替記録が作成されます
來源|Source|区分
例如：三月請款入帳|e.g. March claim received|例：3月分の入金
例如：三月請款單|e.g. March claim|例：3月の請求書
例如：公司|e.g. Company|例：会社
入帳|Receive|入金
入帳時間|Received on|入金日
入帳紀錄|Receipts|入金履歴
入帳金額|Amount received|入金額
分享檔案|Share file|ファイルを共有
剩餘未收|Outstanding|未収残高
匯借|Loans|貸付
匯入報銷|Expenses|精算取込
匯入報銷備註與手動代收項目均已納入此 PDF。|Imported expense notes and manual advance items are included in this PDF.|取込んだ精算メモと手動の立替項目はこのPDFに含まれています。
可選填|Optional|任意
報銷備註|Expense note|精算メモ
報銷備註（續）|Expense note (cont.)|精算メモ（続き）
導入借出|Imported loan|貸付取込
導入報銷|Imported expense|精算取込
尚未入帳|Nothing received yet|入金はまだありません
尚未加入項目|No items yet|項目はまだありません
尚無入帳紀錄|No receipts yet|入金履歴はありません
已作廢|Void|無効
已回寫 {0}|Applied {0}|充当済 {0}
已請款|Received|入金済
已選 {0} 項|{0} selected|{0} 件選択中
待入帳|Awaiting payment|入金待ち
待完成請款|Open claims|未完了の請求
手動|Manual|手動
手動項目|Manual item|手動項目
手動項目請選擇分類|Choose a category for manual items|手動項目のカテゴリを選んでください
支出項目|Expense item|支出項目
收入項目|Income item|収入項目
收款中|Partly received|一部入金
新增項目|Add item|項目を追加
更新時間|Updated|更新日
未命名請款單|Untitled claim|無題の請求書
未命名項目|Untitled item|無題の項目
未指定帳戶|No account|口座未指定
本次入帳金額|Amount received now|今回の入金額
本次將全額以代收抵扣，不再建立新的入帳交易。|Fully covered by advances; no new income entry is created.|全額を立替金で相殺するため、入金取引は作成されません。
本次請款金額|Claim amount|今回の請求額
標題|Title|タイトル
淨額|Net|合計
目前沒有可導入的報銷項目|No expenses to import|取込める精算項目はありません
目前沒有可導入的未完成借出|No open loans to import|取込める未完了の貸付はありません
目前沒有已完成請款單|No completed claims|完了した請求書はありません
目前沒有請款單|No claim sheets|請求書はありません
確定要刪除請款單「{0}」？|Delete the claim "{0}"?|請求書「{0}」を削除しますか？
確定要將請款單「{0}」還原成未完成？|Reopen the claim "{0}"?|請求書「{0}」を未完了に戻しますか？
確認入帳|Confirm receipt|入金を確定
確認完成|Confirm and complete|完了にする
編輯項目|Edit item|項目を編集
缺少帳戶或分類，請點開補上|Account or category missing — tap to set it|口座かカテゴリがありません。タップして設定してください
說明|Description|内容
請填寫請款標題|Enter a claim title|タイトルを入力してください
請款單明細|Claim details|請求明細
請款對象|Claim to|請求先
請款淨額|Claim total|請求合計
請確認各項目金額|Check the item amounts|各項目の金額を確認してください
請至少加入一項（手動或匯入）|Add at least one item (manual or imported)|項目を1件以上追加してください
這張請款單沒有可供代收抵扣的匯入報銷項目。|This claim has no imported expenses to offset with advances.|この請求書には相殺できる精算項目がありません。
還原請款|Reopen claim|請求を差し戻す
項目描述|Description|項目の説明
項目數|Items|項目数
項目數：{0}|Items: {0}|項目数：{0}
退回金額（選填，不可沖銷）|Amount to return (optional, not usable as offset)|返金額（任意・相殺不可）
點一筆紀錄可修改或刪除|Tap a receipt to edit or delete it|入金記録をタップして編集・削除
入帳備註|Receipt note|入金メモ
刪除這筆入帳|Delete this receipt|この入金を削除
修改入帳|Edit receipt|入金を編集
刪除這筆入帳？現金、代收沖銷與借款還款會一併回沖。|Delete this receipt? The cash, advance offsets and loan repayments are reversed too.|この入金を削除しますか？現金・立替相殺・貸付返済も取り消されます。
對應買入|Buy to close|対応する買付
請選擇要平倉的買入交易|Choose the buy to close|決済する買付を選んでください
列入總資產|Include in total assets|総資産に含める
作廢借貸|Void loan|貸借を無効にする
復原作廢|Restore loan|無効を取り消す
修改紀錄|Edit record|記録を編集
收回紀錄（點選修改、左滑刪除）|Collections (tap to edit, swipe to delete)|回収記録（タップで編集、スワイプで削除）
歸還紀錄（點選修改、左滑刪除）|Repayments (tap to edit, swipe to delete)|返済記録（タップで編集、スワイプで削除）
{0} 今天繳款，尚未繳清 {1}|{0} is due today, {1} unpaid|{0} は今日が支払日です。未払い {1}
編輯流水|Edit trade|取引を編集
已作廢借貸不可修改還款|A voided loan cannot be edited|無効な貸借は編集できません
還款紀錄|Repayment|返済記録
套用期數：{0}|Apply to {0} periods|{0} 期間に適用
同步記一筆支出到其他帳本|Also record this expense in another ledger|他の帳簿にも支出を記録
目標帳本沒有可用帳戶|The target ledger has no account|対象の帳簿に口座がありません
已結帳的信用卡交易不可修改或刪除|Card entries on a closed statement cannot be changed or deleted|締め済みのカード取引は変更・削除できません
選擇圖示|Choose icon|アイコンを選択
保留 {0}|{0} held back|確保 {0}
轉入存錢筒|Into savings jar|貯金箱へ
事後修改時自動補轉差額|Move the difference after later edits|後の修正で差額を自動振替
轉入帳戶必須是存錢筒|The target must be a savings jar|振替先は貯金箱にしてください
剩餘額度留在池內|Keep what is left in the pool|残額をプールに残す
子項目預算（選填）|Category budgets (optional)|項目別予算（任意）
不限|No limit|制限なし
繳這期帳單|Pay this statement|この請求を支払う
指定日期範圍|Choose a date range|期間を指定
匯出 Excel|Export Excel|Excel を出力
退款帳戶不可為存錢罐|A savings jar cannot receive refunds|貯金箱には返金できません
電子發票|E-invoices|電子インボイス
銀行同步（需要外部服務）|Bank sync (needs an external service)|銀行同期（外部サービスが必要）
請在下方登入財政部電子發票平台，查詢「手機條碼發票」，查到的發票會列在按鈕上。|Sign in to the government e-invoice platform below and query your mobile barcode invoices; the button shows what was found.|下の政府電子インボイス基盤にログインし、携帯バーコードの請求を照会してください。見つかった件数がボタンに表示されます。
匯入查到的發票（{0}）|Import found invoices ({0})|見つかった請求を取り込む（{0}）
載具同步僅限會員使用|Carrier sync is for members|キャリア同期はメンバー限定です
匯入發票|Import invoices|請求の取り込み
請選擇發票|Choose invoices|請求を選んでください
{0} · 已匯入|{0} · imported|{0} · 取り込み済み
分析報表|Analysis report|分析レポート
報表期間|Period|対象期間
匯出時間|Exported|出力日
收入分析|Income analysis|収入の分析
支出分析|Expense analysis|支出の分析
收入合計|Total income|収入合計
支出合計|Total expense|支出合計
預算達成|Budget progress|予算の達成状況
帳戶占比|Account share|口座の割合
帳戶合計|Accounts total|口座合計
交易明細|Transactions|取引明細
調整|Adjustment|調整
已花 {0}|Spent {0}|支出済み {0}
新增群組…|New group…|新しいグループ…
新群組名稱|New group name|新しいグループ名
備註或 AI 記帳的文字符合關鍵字時，自動帶入規則設定的欄位。點一下編輯，左滑刪除。|When a note or AI entry matches the keyword, the rule's fields are filled in. Tap to edit, swipe to delete.|メモや AI 記帳の文がキーワードに一致すると、ルールの項目が自動入力されます。タップで編集、左スワイプで削除。
編輯規則|Edit rule|ルールを編集
多個關鍵字可用「或」（任一個）或「和」（全部）連接。|Join keywords with 或 / or (any) or 和 / and (all).|複数のキーワードは「or」（いずれか）か「and」（すべて）でつなげます。
金額（選填）|Amount (optional)|金額（任意）
先到「附加項目」建立項目|Create items under Add-ons first|先に「追加項目」で項目を作成してください
加入附加項目|Add an add-on|追加項目を入れる
請輸入關鍵字|Enter a keyword|キーワードを入力してください
修復匯入 SMB 的 JSON 備份|Repair from an SMB JSON backup|SMB の JSON バックアップから修復
修復匯入 CSV|Repair from CSV|CSV から修復
修復匯入|Repair import|修復インポート
只補回缺少的資料和空白欄位，不覆蓋、不重複。刪除過但備份裡還有的資料（包含訂閱和自動轉帳）也會補回。寫入前會先列出內容讓你確認。|Only adds what is missing and fills blank fields; nothing is overwritten or duplicated. Things you deleted that are still in the backup (subscriptions and auto transfers included) come back too. You see the list before anything is written.|不足しているデータと空欄だけを補い、上書きや重複はしません。削除してもバックアップに残っているデータ（定期支払いや自動振替を含む）も復元されます。書き込む前に内容を確認できます。
要補上這些資料嗎？|Add this missing data?|不足データを追加しますか？
補上|Add|追加
修復匯入完成|Repair finished|修復が完了しました
沒有缺少的資料|Nothing is missing|不足しているデータはありません
預支款|Advances|前受金
共享額度池|Shared pools|共有予算枠
訂閱|Subscriptions|定期支払い
補齊欄位的紀錄：{0}|Records with fields filled in: {0}|項目を補った記録：{0}
找不到同名的帳本，請用一般匯入新增|No ledger with the same name; use a normal import instead|同名の帳簿がありません。通常のインポートを使ってください
備份還原成功|Backup restored|バックアップを復元しました
已復原到修復匯入前|Returned to before the repair|修復前の状態に戻しました
復原上次修復匯入|Undo the last repair import|前回の修復インポートを取り消す
回到修復匯入前？之後新增或修改的資料會一併消失。|Go back to before the repair? Anything added or changed since will be lost.|修復前に戻しますか？その後の追加や変更は失われます。
復原|Undo|元に戻す
帳戶餘額變化|Account balance changes|口座残高の変化
新帳戶|New account|新しい口座
排序|Reorder|並べ替え
群組|Groups|グループ
改名|Rename|名前を変更
排序與群組|Order and groups|並び順とグループ
拖曳右側把手調整群組順序。|Drag the handles to reorder groups.|右のハンドルをドラッグしてグループを並べ替えます。
拖曳右側把手調整順序；拖到另一個群組標題下方即換群組。|Drag the handles to reorder; drop under another group title to move it there.|右のハンドルをドラッグして並べ替えます。別のグループ見出しの下に置くと移動します。
目前沒有紀錄|No log yet|記録はまだありません
執行紀錄|App log|アプリのログ
分享|Share|共有
從備份還原（點一下還原，左滑刪除）|Restore from a backup (tap to restore, swipe to delete)|バックアップから復元（タップで復元、左スワイプで削除）
刪除這個備份？無法復原。|Delete this backup? This cannot be undone.|このバックアップを削除しますか？元に戻せません。
銀行明細僅限會員使用|Bank entries are for members|銀行明細は会員限定です
華南銀行明細|Hua Nan Bank entries|華南銀行の明細
使用前請閱讀|Please read first|ご利用前にお読みください
我已滿 18 歲，或已取得法定代理人同意|I am 18 or older, or my legal guardian agrees|18歳以上、または法定代理人の同意があります
我已閱讀並同意上述條款|I have read and agree to the terms above|上記の条項を読み、同意します
以 Face ID／密碼簽署|Sign with Face ID or passcode|Face ID／パスコードで署名
找不到明細。已記錄頁面結構，請到 設定 → 執行紀錄 分享給開發者。|No entries found. The page layout was logged; share it from Settings → Log.|明細が見つかりません。ページ構造を記録しました。設定 → 実行ログから共有してください。
簽署同步條款|Sign the sync terms|同期の条項に署名
請先在系統設定登入 iCloud 帳號|Sign in to iCloud in Settings first|先に設定で iCloud にサインインしてください
請在下方登入華南網路銀行，進入帳務查詢的「明細」並查詢一個帳戶，看到結果後按「擷取」。|Sign in to Hua Nan online banking below, open the transaction inquiry for one account, then tap Read.|下で華南ネットバンキングにログインし、1つの口座の明細を照会してから「読み取る」を押してください。
擷取本頁明細|Read entries on this page|このページの明細を読み取る
這一頁沒有找到交易明細|No transactions found on this page|このページに取引明細がありません
匯出簽署紀錄|Export the signed record|署名記録を書き出す
撤回同意|Withdraw consent|同意を撤回
匯入明細|Import entries|明細を取り込む
{0} · 已有紀錄|{0} · already recorded|{0} · 記録済み
將新增 {0} 筆|{0} to be added|{0} 件を追加します
銀行明細只能匯入台幣帳戶|Bank entries go into TWD accounts only|銀行明細は台湾ドル口座のみ取り込めます
只存在這支手機的鑰匙圈，使用時需 Face ID 或密碼。驗證碼每次仍由您輸入。|Kept only in this phone's keychain; using it needs Face ID or the passcode. You still type the captcha each time.|この端末のキーチェーンにのみ保存し、使用には Face ID かパスコードが必要です。認証コードは毎回入力します。
刪除已儲存的帳密|Delete the saved login|保存したログイン情報を削除
自動登入|Automatic sign-in|自動ログイン
自動登入設定|Sign-in settings|ログイン設定
儲存失敗：請先在系統設定開啟螢幕鎖密碼|Could not save: set a screen passcode first|保存できません。先に画面ロックのパスコードを設定してください
選擇銀行|Choose a bank|銀行を選択
電子票證|Stored-value cards|電子マネー
悠遊卡|EasyCard|悠遊カード
一卡通|iPASS|iPASS
卡片外觀卡號|Number printed on the card|カード記載の番号
生日月日 4 碼（記名卡）|Birthday MMDD (registered cards)|誕生日4桁 MMDD（記名カード）
卡片背面卡號|Number on the back of the card|カード裏面の番号
身分證末 4 碼（記名卡）|Last 4 of ID number (registered cards)|身分証番号の下4桁（記名カード）
卡片背面卡號 16 碼|16-digit number on the back|裏面の16桁の番号
電子票證同步僅限會員使用|Card sync is for members only|電子マネー同期は会員限定です
驗證碼會自動辨識並查詢；沒成功時請在下方網頁自行輸入。官網約三天前的交易才查得到。|The code is read and sent automatically; if that fails, type it on the page below. The site shows purchases about three days late.|認証コードは自動で読み取って照会します。失敗した場合は下のページで入力してください。利用は約3日後に表示されます。
匯入查到的紀錄（{0}）|Import records found ({0})|見つかった履歴を取り込む（{0}）
卡片資料設定|Card details|カード情報の設定
加值扣款帳戶|Top-ups paid from|チャージ元の口座
不匯入加值|Leave top-ups out|チャージは取り込まない
同步完成通知|Notify when sync finishes|同期完了の通知
沒有新明細|Nothing new|新しい明細はありません
新增 {0} 筆，{1} 筆待確認|{0} added, {1} waiting for review|{0}件追加、{1}件が確認待ち
同步未完成|Sync not finished|同期が完了していません
華南銀行：請先手動同步一次並設定帳戶|Hua Nan: sync once by hand and set up accounts first|華南銀行：先に手動で同期して口座を設定してください
華南銀行：需要您開啟「銀行同步」完成|Hua Nan: open Bank sync to finish|華南銀行：「銀行同期」を開いて完了してください
電子發票：請先手動同步一次|E-invoice: sync once by hand first|電子発票：先に手動で一度同期してください
電子發票：需要您開啟「電子發票」完成|E-invoice: open E-invoice to finish|電子発票：「電子発票」を開いて完了してください
同步與匯入|Sync and import|同期と取り込み
銀行|Banks|銀行
發票|Invoices|レシート
請按下方的查詢|Press the search button below|下の照会ボタンを押してください
先儲存卡片資料，之後自動查詢。|Save the card details once; queries then run by themselves.|カード情報を保存すると自動で照会します。
重新查詢|Query again|もう一度照会
查詢|Search|照会
沒有查到可匯入的紀錄|Nothing to import was found|取り込める履歴はありません
官網約三天前的交易才查得到。|The site shows purchases about three days late.|利用は約3日後に表示されます。
{0}：需要您開啟查詢|{0}: open it to query|{0}：開いて照会してください
新增銀行|Add a bank|銀行を追加
銀行名稱|Bank name|銀行名
網路銀行登入網址|Online banking sign-in address|ネットバンキングのログインURL
請輸入銀行名稱|Enter the bank name|銀行名を入力してください
請輸入以 https:// 開頭的網路銀行網址|Enter an online banking address starting with https://|https:// で始まるURLを入力してください
請確認是銀行的官方網址。帳密只會填入這個網域的頁面。|Check that this is the bank's official address. Your login is only filled into pages of this domain.|銀行の公式URLか確認してください。ログイン情報はこのドメインのページにのみ入力します。
回報給開發者|Report to the developer|開発者に報告
忘記查詢步驟|Forget the saved steps|保存した手順を削除
回報內容|Report|報告内容
請登入。走到交易明細頁一次，下次就會自動前往。|Sign in. Go to the transaction page once and the app will go there next time.|ログインしてください。一度明細ページまで進むと、次回から自動で移動します。
找到明細，可以匯入。|Transactions found; ready to import.|明細が見つかりました。取り込めます。
帳密已填好，請檢查後完成驗證並登入。|Login filled in. Check it, complete any verification and sign in.|ログイン情報を入力しました。確認してログインしてください。
自動前往明細頁…|Going to the transaction page…|明細ページへ移動中…
找不到上次的按鈕，請手動前往明細頁。|The saved button is not there; go to the transaction page by hand.|保存したボタンがありません。手動で移動してください。
只存在這支手機的鑰匙圈，不進備份與同步。|Kept only in this phone's keychain, never in backups or sync.|この端末のキーチェーンのみに保存し、バックアップや同期には含めません。
儲存的帳密會自動填入；圖形驗證碼由手機辨識，真人驗證由您操作。|Saved logins are filled in; image codes are read on the phone; you do human checks.|保存したログイン情報を自動入力します。画像コードは端末で読み取り、人間確認はお客様が操作します。
部分月份沒有查到回應，下次會再查|Some months got no answer and will be asked again|一部の月は応答がなく、次回再照会します
官網可能已改版，請在右上角顯示網頁自行查詢。|The site may have changed; show the page from the top-right menu and query there.|サイトが変更された可能性があります。右上からページを表示して照会してください。
華南銀行：上次登入沒有成功，請開啟「銀行同步」確認帳密|Hua Nan: the last sign-in failed; open bank sync and check your login|華南銀行：前回のログインに失敗しました。銀行同期を開いて確認してください
電子發票：上次登入沒有成功，請開啟「電子發票」確認帳密|E-invoice: the last sign-in failed; open it and check your login|電子発票：前回のログインに失敗しました。開いて確認してください
{0}：請開啟查詢重新選擇帳戶|{0}: open it and choose the account again|{0}：開いて口座を選び直してください
上次登入沒有成功。請確認帳密後再送出。|The last sign-in did not succeed. Check your login before sending it again.|前回のログインに失敗しました。情報を確認してから送信してください。
用已儲存的帳密登入|Sign in with the saved login|保存した情報でログイン
{0}：還有下一頁，請開啟查詢|{0}: there are more pages; open it|{0}：次のページがあります。開いて照会してください
另有較早的 {0} 筆入帳|{0} earlier payments not listed|以前の入金 {0} 件は省略
amountMinor 必須為有效數字|The amount is not a valid number|金額が正しい数値ではありません
amountMinor 超出範圍|The amount is out of range|金額が範囲外です
amountMinor 必須為大於或等於 0 的數字|The amount must be 0 or more|金額は0以上にしてください
amountMinor 必須為大於 0 的數字|The amount must be greater than 0|金額は0より大きくしてください
adjustment amountMinor 不能為 0|An adjustment cannot be 0|調整額は0にできません
華南銀行|Hua Nan Bank|華南銀行
第一銀行|First Bank|第一銀行
尚未支援|Not yet supported|未対応
銀行同步|Bank sync|銀行同期
重設帳戶對應|Reset account mapping|口座の対応をリセット
身分證字號|National ID|身分証番号
使用者代號|User code|ユーザーコード
網路密碼|Online banking password|ネットバンキングのパスワード
帳戶對應|Account mapping|口座の対応
匯入到|Import into|取り込み先
不選擇的帳戶不會同步。|Accounts left unset are not synced.|未選択の口座は同期しません。
請登入華南網路銀行；登入後會自動查詢並匯入。|Sign in to Hua Nan online banking; entries are then fetched and imported.|華南ネットバンキングにログインすると自動で照会して取り込みます。
正在開啟帳務查詢…|Opening the inquiry…|照会画面を開いています…
查詢中…|Querying…|照会中…
請登入；可在右上角設定自動登入。|Please sign in. Automatic sign-in can be set at the top right.|ログインしてください。右上で自動ログインを設定できます。
帳密已填好，請輸入驗證碼並按登入。|Login filled in. Type the captcha and press sign in.|入力しました。認証コードを入力してログインしてください。
這個帳戶沒有新明細|No new entries for this account|この口座に新しい明細はありません
已自動匯入 {0} 筆|{0} entries imported automatically|{0} 件を自動で取り込みました
手機號碼|Mobile number|携帯番号
驗證碼（載具密碼）|Carrier password|キャリアパスワード
請登入財政部電子發票平台；登入後會自動查詢發票。|Sign in to the e-invoice platform; invoices are then fetched.|電子発票プラットフォームにログインすると自動で照会します。
已送出查詢|Query sent|照会を送信しました
已自動匯入 {0} 張發票|{0} invoices imported automatically|{0} 枚の発票を自動で取り込みました
自動同步|Automatic sync|自動同期
自動寫入|Automatic booking|自動記帳
自動登入：填入已儲存的帳密，驗證碼仍由您輸入。自動同步：開啟 App 時同步銀行與電子發票（一小時內不重複），登入後自動查詢。自動寫入：不經預覽直接記帳。機器學習分類：規則都不符合時，依內建模型與您過去的分類推測；只在本機運算，改正分類後下次就會學到。|Sign-in: fills the saved login; you type the captcha. Sync: queries after sign-in. Booking: records without a preview. Learned categories: when no rule fits, guessed on this device from your earlier entries; corrections are learned. With auto sync on, bank and e-invoice sync run when the app is opened, at most once an hour.|ログイン：保存した情報を入力（認証コードは手動）。同期：ログイン後に照会。記帳：プレビューなしで記録。学習分類：ルールに一致しない場合、過去の分類から端末内で推測し、修正すると次回から反映します。 自動同期がオンの場合、アプリを開くと銀行と電子発票を同期します（1時間に1回まで）。
上移|Move up|上へ
分析規則|Analysis rules|分析ルール
由上往下比對，第一條符合的生效；向左滑可上移或刪除。沒有符合時沿用智慧記帳的關鍵字規則。|Checked from the top; the first match wins. Swipe left to move up or delete. Otherwise the smart entry keyword rules apply.|上から順に判定し、最初の一致を使います。左にスワイプで上へ移動・削除。一致がなければスマート記帳のキーワードルールを使います。
自動化與分析規則|Automation and rules|自動化とルール
分類已刪除|Category deleted|削除されたカテゴリ
所有明細|All entries|すべての明細
週一|Mon|月
週二|Tue|火
週三|Wed|水
週四|Thu|木
週五|Fri|金
週六|Sat|土
週日|Sun|日
記到分類|Category|カテゴリ
商家或摘要包含（可用「或」「和」）|Merchant or summary contains (「或」= or, 「和」= and)|店名・摘要に含む（「或」=または、「和」=かつ）
最低金額|Minimum amount|最小金額
最高金額|Maximum amount|最大金額
開始時間（例 11:00）|From (e.g. 11:00)|開始（例 11:00）
結束時間（例 14:00）|To (e.g. 14:00)|終了（例 14:00）
條件（留空表示不限）|Conditions (empty = any)|条件（空欄は指定なし）
銀行與發票沒有提供位置，地點請用商家名稱比對。沒有時間的明細不符合時間條件。|Banks and invoices give no location; match places by merchant name. Entries without a time never match a time condition.|銀行と発票に位置情報はないため、場所は店名で判定します。時刻のない明細は時間条件に一致しません。
星期（不選表示每天）|Weekdays (none = every day)|曜日（未選択は毎日）
金額格式不正確|Invalid amount|金額の形式が正しくありません
時間格式不正確|Invalid time|時刻の形式が正しくありません
最低金額不能大於最高金額|The minimum is above the maximum|最小金額が最大金額を超えています
自動同步已關閉：查詢後按「擷取本頁明細」。|Automatic sync is off: query, then tap Read entries.|自動同期はオフです。照会してから「読み取る」を押してください。
按同步批次|By sync run|同期ごと
按交易日期|By date|日付ごと
還沒有同步匯入的紀錄|Nothing imported by sync yet|同期で取り込んだ記録はまだありません
整批撤回|Undo all|まとめて取り消す
匯入紀錄|Import history|取り込み履歴
撤回所選（{0}）|Undo selected ({0})|選択を取り消す（{0}）
已撤回|undone|取り消し済み
重新匯入|Import again|再取り込み
請輸入驗證碼|Type the captcha|認証コードを入力
驗證碼|Captcha|認証コード
登入並同步|Sign in and sync|ログインして同期
顯示網頁|Show the page|ページを表示
略過|Skip|スキップ
只存在這支手機的鑰匙圈，會自動填入、不再要求 Face ID。驗證碼每次仍由您輸入。|Kept only in this phone's keychain and filled in without Face ID. You still type the captcha each time.|この端末のキーチェーンにのみ保存し、Face ID なしで自動入力します。認証コードは毎回入力します。
請儲存帳密並開啟自動登入，之後只需要輸入驗證碼。|Save your login and turn on automatic sign-in; after that only the code is needed.|ログイン情報を保存して自動ログインをオンにすると、以後は認証コードの入力だけで済みます。
登入失敗時會換一張驗證碼。|A new captcha appears if sign-in fails.|ログインに失敗すると新しい認証コードが表示されます。
重新連線|Reconnect|再接続
隱藏網頁|Hide the page|ページを隠す
顯示網頁（疑難排解）|Show the page (troubleshooting)|ページを表示（トラブル対応）
正在連線…|Connecting…|接続中…
自動登入與同步設定|Sign-in and sync settings|ログインと同期の設定
帳號密碼|Saved logins|ログイン情報
帳號設定|Account settings|アカウント設定
更新帳密|Update login|ログイン情報を更新
儲存帳密|Save login|ログイン情報を保存
自動化|Automation|自動化
請填寫所有欄位|Fill in every field|すべての項目を入力してください
更新時請重新填寫所有欄位。|To update, fill in every field again.|更新するときは、すべての項目を入力し直してください。
開啟 App 時自動同步，需要同時開啟自動登入。|Syncing on opening the app also needs automatic sign-in.|アプリを開いたときの自動同期には、自動ログインも必要です。
這個來源要由您開啟頁面查詢，不會自動同步。|This source is queried by you on its page; it does not sync by itself.|この項目はページを開いて照会します。自動同期はしません。
選定匯入帳戶後才會自動同步。|Syncs by itself once an account is chosen.|取り込み先の口座を選ぶと自動同期します。
點選帳號可個別設定帳密、自動登入、自動同步、自動寫入與同步頻率。|Tap an account to set its login, sign-in, sync, auto entry and how often.|アカウントごとにログイン情報、自動ログイン、自動同期、自動記入、頻度を設定できます。
只存在這支手機的 App 內，不進備份與同步。驗證仍由您完成。|Kept inside the app on this phone, not in backups or sync. You still complete the verification.|この端末のアプリ内にのみ保存し、バックアップや同期には含みません。認証はご自身で行います。
帳密已填好，請完成驗證後按登入。|Login filled in. Complete the check, then press sign in.|入力しました。認証を完了してログインしてください。
請勾選下方的驗證|Tick the box below|下のチェックボックスを押してください
正在載入驗證…|Loading the check…|認証を読み込んでいます…
驗證完成，正在登入並同步…|Verification complete. Signing in and syncing…|認証が完了しました。ログインして同期しています…
找不到登入頁或明細頁。可按「重新連線」，或在右上角顯示網頁查看。|Neither the sign-in nor the inquiry page was found. Reconnect, or show the page from the top right.|ログイン画面も照会画面も見つかりません。再接続するか、右上からページを表示してください。
無法連線：{0}|Cannot connect: {0}|接続できません：{0}
認不出查詢頁。請在下方網頁按「查詢」，查到的發票會自動收下。|The query page was not recognised. Press 查詢 on the page below; invoices found are collected.|照会ページを認識できません。下のページで「查詢」を押すと、見つかった発票を取り込みます。
今日支出|Spent today|今日の支出
本期支出|This period|今期の支出
今日可花|Left today|今日の残り
記一筆|Add entry|記帳する
從哪一天開始查詢？|Query from which day?|どの日から照会しますか？
開始同步|Start sync|同期を開始
同步完會換成當天，下次從那天接著查。自己改日期的話，只取那天之後的明細。|After a sync this moves to that day, and the next sync continues from it. If you change the date, only entries from that day on are taken.|同期後はその日に変わり、次回はそこから続けます。日付を変更すると、その日以降の明細のみ取得します。
起始日期|From|開始日
機器學習分類|Learned categories|学習分類
銀行同步（華南銀行）|Bank sync (Hua Nan)|銀行同期（華南銀行）
電子發票載具同步|E-invoice carrier sync|電子発票の同期
開 App 自動同步|Sync when the app opens|起動時の自動同期
帳戶數含封存帳戶；各項上限（帳本除外）以每本帳本計；借貸與報銷含已結清的。小工具、備份、匯出、預算與分析免費使用。|Archived accounts count. Limits other than ledgers are per ledger; settled loans and reimbursements count. The widget, backups, export, budgets and analysis are free.|口座数にはアーカイブも含みます。帳簿以外の上限は帳簿ごとで、精算済みも数えます。ウィジェット、バックアップ、書き出し、予算、分析は無料です。
改買永久會員不會停止月訂閱，請另外到「管理訂閱」取消。|Buying lifetime does not stop the monthly subscription; cancel it under Manage subscriptions.|永久会員を購入しても月額は停止しません。「サブスクリプションの管理」で解約してください。
已開通永久會員。月訂閱仍會續訂，請到「管理訂閱」取消。|Lifetime unlocked. The monthly subscription still renews; cancel it under Manage subscriptions.|永久会員になりました。月額は更新されるので「サブスクリプションの管理」で解約してください。
目前讀不到商店價格，請稍後再試|The store returned no prices; try again later|価格を取得できません。後でもう一度お試しください
刪除存錢筒|Delete jar|貯金箱を削除
請先把存錢筒裡的錢提領完|Withdraw the money from the jar first|先に貯金箱のお金を引き出してください
找不到存錢筒|Jar not found|貯金箱が見つかりません
自動判斷分類|Categorise automatically|カテゴリを自動判定
開啟|Turn on|オンにする
不使用|No thanks|使わない
先用內建的預訓練模型猜分類，之後依您自己的記帳習慣訓練。只在本機運算，資料不上傳。可隨時在「自動登入與同步設定」更改。|A built-in model guesses categories at first, then it learns your own habits. Everything runs on this device; nothing is uploaded. Change it any time in Sign-in and sync settings.|最初は内蔵モデルがカテゴリを推測し、その後はあなたの記帳習慣を学習します。端末内で処理し、アップロードしません。「ログインと同期の設定」でいつでも変更できます。
最多 5 張|Up to 5|最大 5 件
免費版請款單最多 5 張|The free plan allows up to 5 claim sheets|無料版の請求書は 5 件までです
停止同步與分享|Stop sync and sharing|同期と共有の停止
關閉同步|Turn off sync|同期をオフ
停止分享|Stop sharing|共有を停止
已停止分享|Sharing stopped|共有を停止しました
這個帳本沒有分享|This ledger is not shared|この帳簿は共有されていません
停止分享失敗：{0}|Could not stop sharing: {0}|共有の停止に失敗しました：{0}
確認匯入明細|Confirm transactions|明細の取り込み確認
確認匯入發票|Confirm invoices|インボイスの取り込み確認
判斷不出時的分類|Category when unsure|判定できない場合のカテゴリ
新增分類預算|Add category budget|カテゴリ予算を追加
已啟用 {0} 項|{0} on|{0} 件有効
共用的分類|Shared categories|共有するカテゴリ
已選 {0} 個|{0} selected|{0} 件選択
全部結餘|Everything left over|残り全部
其他池|Other pools|その他の枠
待匯入清單|Waiting to import|取り込み待ち
沒有待匯入的明細|Nothing waiting|取り込み待ちはありません
寫入 {0} 筆|Save {0}|{0} 件を記帳
捨棄|Discard|破棄
已放入暫存清單，共 {0} 筆待確認|Added to the waiting list; {0} to check|一時リストに追加、確認待ち {0} 件
銀行（{0}）|Bank ({0})|銀行（{0}）
電子發票（{0}）|E-invoices ({0})|電子発票（{0}）
從備份恢復|Restore from backup|バックアップから復元
從檔案選取（StrawMB 或 SMB）|Choose a file (StrawMB or SMB)|ファイルから選択（StrawMB または SMB）
開啟自動備份|Turn on automatic backup|自動バックアップを有効にする
換手機或刪掉 App 時，可以用備份恢復帳本。|A backup brings your books back after changing phones or deleting the app.|機種変更やアプリ削除の後も、バックアップから帳簿を復元できます。
WebDAV／SFTP 伺服器|WebDAV / SFTP server|WebDAV／SFTP サーバー
暫不開啟|Not now|今はしない
這裡已經有備份|Backups already exist here|ここにはすでにバックアップがあります
改為從備份恢復|Restore from backup instead|バックアップから復元する
保留舊備份並開啟|Keep old backups and turn on|古いバックアップを残して有効にする
開啟後最多保留 {0} 份，超過時刪除最舊的。|Up to {0} are kept; the oldest is deleted after that.|最大 {0} 件を保存し、超えると古いものから削除します。
{0} 已開啟|{0} is on|{0} は有効です
用 {0} 備份|Back up with {0}|{0} にバックアップ
讀取簽帳卡刷卡紀錄…|Reading debit card purchases…|デビットカードの利用明細を読み込み中…
簽帳卡刷卡紀錄沒有讀完，下次同步會再試|Card purchases were not fully read; the next sync tries again|カード明細を読み切れませんでした。次回の同期で再試行します
讀到 {0} 筆刷卡紀錄，都在起始日 {1} 之前，沒有列入。要列入請把起始日改早。|Read {0} card records, all before the start date {1}, so none were listed. Set an earlier start date to include them.|カード明細を{0}件読み取りましたが、すべて開始日{1}より前のため追加していません。含めるには開始日を早めてください。
刷卡紀錄沒有新明細|No new card purchases|新しいカード利用はありません
AI 查帳|AI audit|AI 帳簿チェック
月帳|Month|月
還沒有可以查的帳目|Nothing to check yet|チェックできる記録はまだありません
產生查帳檔並分享|Create and share the audit file|チェック用ファイルを作成して共有
1. 分享給 AI|1. Share with an AI|1. AI に共有
檔案包含該期間帳目、帳戶與分類名稱、銀行明細與餘額。長串號碼會遮掉，但備註與金額會原樣交給你選的 AI 服務。|The file holds that month's entries, account and category names and bank records. Long numbers are masked, but notes and amounts go to the AI service you choose as they are.|ファイルにはその月の記録、口座名とカテゴリ名、銀行の明細が含まれます。長い番号は伏せますが、メモと金額は選んだ AI サービスにそのまま渡ります。
貼上 AI 回覆的連結|Paste the AI's link|AI の返信リンクを貼り付け
剪貼簿沒有文字|The clipboard has no text|クリップボードにテキストがありません
2. 匯入修正|2. Import the fixes|2. 修正を取り込む
復原上次 AI 查帳|Undo the last AI audit|前回の AI チェックを元に戻す
刪除和疑似重複的項目預設不勾，確認後再自己勾選。|Deletions and possible duplicates are not ticked. Tick them yourself after checking.|削除と重複の疑いがある項目はチェックされていません。確認してから選んでください。
確認查帳修正|Review fixes|修正の確認
套用（{0}）|Apply ({0})|反映（{0}）
找不到查帳結果，請複製 AI 給的整個連結或整段回覆。|No audit result found. Copy the whole link or the whole reply from the AI.|結果が見つかりません。AI のリンクか返信全体をコピーしてください。
找不到這次查帳的紀錄。請在產生查帳檔的這支手機上匯入，或重新產生查帳檔。|This audit is not known here. Import on the phone that created the file, or create the file again.|このチェックの記録がありません。ファイルを作成した端末で取り込むか、作り直してください。
修改|Edit|変更
帳本裡有同日同金額的帳目|There is already an entry with the same day and amount|同じ日・同じ金額の記録があります
無法套用：{0}|Cannot apply: {0}|反映できません：{0}
已套用 AI 查帳修正|AI audit fixes applied|AI の修正を反映しました
已復原到套用查帳前|Restored to before the audit|チェック反映前に戻しました
查帳編號不符|The audit number does not match|チェック番号が一致しません
回覆裡沒有要修改的項目|The reply asks for no changes|返信に変更項目がありません
修改項目太多|Too many changes|変更項目が多すぎます
看不懂的修改方式|Unknown kind of change|不明な変更方法です
查帳檔裡沒有這個代碼|The audit file has no such code|ファイルにないコードです
同一筆帳目重複指定|The same entry is named twice|同じ記録が二重に指定されています
匯出後這筆帳目已經變動|This entry has changed since the export|書き出し後にこの記録は変更されています
退款紀錄不能修改|A refund cannot be edited|返金の記録は変更できません
內容沒有不同|Nothing is different|変更点がありません
帳本裡已經有這筆|The book already has this entry|この記録はすでにあります
看不懂的收支類型|Unknown entry type|不明な収支の種類です
金額需為正數|The amount must be positive|金額は正の数にしてください
整本帳回到套用查帳前？之後所有帳本新增或修改的資料會消失，iCloud 帳本同步會關閉。|Put every book back to before the audit? Anything added or changed since is lost, and iCloud ledger sync is turned off.|すべての帳簿をチェック反映前に戻しますか？その後の追加や変更は失われ、iCloud の帳簿同期はオフになります。
複製 AI 給的連結或整段回覆，回到這裡貼上；連結可以點的話直接點也行。套用前會先讓你確認。|Copy the AI's link or whole reply and paste it here; tapping the link also works if your app allows it. You confirm before anything is applied.|AI のリンクか返信全体をコピーして、ここに貼り付けます。タップできる場合はそのままでも開けます。反映前に確認できます。
與其他項目相關，會一起勾選|Linked to other items; they are ticked together|他の項目と関連するため、まとめて選択されます
請先關閉目前的畫面，再點一次連結，或到「功能 → AI 查帳」貼上。|Close the current screen and tap the link again, or paste it in Features → AI audit.|現在の画面を閉じてからリンクをもう一度タップするか、「機能 → AI 帳簿チェック」に貼り付けてください。
文字編碼損壞|The text is garbled|文字化けしています
需搭配的另一項無法套用|A linked change cannot be applied|関連する変更を反映できません
銀行明細的日期、金額、帳戶不能改|A bank line's day, amount and account cannot be changed|銀行明細の日付・金額・口座は変更できません
收支方向與銀行明細相反|The direction is opposite to the bank line|収支の向きが銀行明細と逆です
儲值卡加值只能記成轉帳|A card top-up can only be a transfer|カードのチャージは振替としてのみ記録できます
分類與收支方向不符|The category does not fit the direction|カテゴリが収支の向きと合いません
這筆銀行明細無法補記|This bank line cannot be added|この銀行明細は追加できません
跨幣別轉帳的金額請在帳本裡修改|Change a cross-currency amount in the book itself|通貨をまたぐ振替の金額は帳簿で変更してください
相關的修改要一起套用|Linked changes must be applied together|関連する変更はまとめて反映してください
封存已選（{0}）|Archive selected ({0})|選択分をアーカイブ（{0}）
批量修改{0}（{1} 筆）|Edit {0} together ({1})|{0}を一括変更（{1} 件）
多種分類|Mixed|複数のカテゴリ
刷卡查詢期別|Card statement periods|カード明細の期間
未入帳|Unposted|未計上
前二期|Two periods ago|前々期
查詢簽帳金融卡帳單，不含信用卡。至少選一個。|Queries the debit card statement, not credit cards. Pick at least one.|デビットカードの明細を照会します（クレジットカードは対象外）。1 つ以上選んでください。
每月 2 號起是新的一期：換期後第一次同步會自動加查「未入帳」與「本期」。|A new period starts on the 2nd. The first sync after that also reads Unposted and Current.|毎月2日から新しい期間です。切り替わり後の最初の同期では「未計上」と「今期」も照会します。
華南銀行同步中|Syncing Hua Nan Bank|華南銀行を同期中
電子發票同步中|Syncing e-invoices|電子レシートを同期中
{0}同步中|Syncing {0}|{0}を同期中
同步完成，新增 {0} 筆|Synced, {0} added|同期完了、{0}件追加
已併入銀行紀錄|Merged into a bank entry|銀行の記録に統合済み
已封存 {0} 筆|{0} archived|{0}件をアーカイブしました
隱藏已排除的明細（{0}）|Hide excluded lines ({0})|除外した明細を隠す（{0}）
顯示已排除的明細（{0}）|Show excluded lines ({0})|除外した明細を表示（{0}）
帳本裡已有相同的紀錄，這些明細不會寫入。判斷錯的可以改回來。7 天後自動封存。|The ledger already has these, so they will not be written. You can bring back any that were judged wrong. Archived after 7 days.|帳簿に同じ記録があるため書き込みません。誤りは元に戻せます。7日後に自動でアーカイブされます。
同步未完成，請查看通知或同步頁面|Sync didn't finish. Check the notification or the sync page|同期が完了していません。通知か同期画面を確認してください
同步完成，沒有新明細|Synced, nothing new|同期完了、新しい明細はありません
銀行與發票已於 {0} 同步|Bank and invoices synced at {0}|銀行とレシートは{0}に同期済み
上次自動同步未完成，稍後再試|The last sync didn't finish; it will try again later|前回の自動同期は未完了です。後で再試行します
銀行起始日起|Since bank start date|銀行開始日から
自動同步未啟用：需要會員|Auto sync is off: membership needed|自動同期は無効です：会員登録が必要
自動同步未啟用：請重新簽署同步條款|Auto sync is off: please sign the sync terms again|自動同期は無効です：同期の規約に再同意してください
已於 {0} 同步過|Already synced at {0}|{0}に同期済み
重新開啟餘額不符提醒|Turn balance reminders back on|残高の不一致通知を再開
帳戶餘額不符|Balance doesn't match|残高が一致しません
銀行餘額|Bank balance|銀行の残高
帳本餘額|Book balance|帳簿の残高
相差|Difference|差額
還有 {0} 筆待匯入，寫入後可能就會相符。|{0} lines are waiting; writing them may settle it.|未取込が{0}件あります。取り込むと一致する可能性があります。
用 AI 查帳|Check with AI|AIで帳簿チェック
不再提示|Don't remind me|今後表示しない
可用餘額|Available balance|利用可能残高
請款單入帳|Claim sheet payment|請求書の入金
不是請款|Not a claim|請求ではない
取消排除|Keep it|除外を取り消す
排除這筆|Remove this one|この記録を除外
銀行明細沒有完整涵蓋這段期間。請先把起始日期選到期間開頭並同步一次。|Bank lines do not cover this whole period. Set the start date to the beginning of the period and sync once.|銀行明細がこの期間をすべて網羅していません。開始日を期間の最初にして一度同期してください。
一鍵同步|Sync now|一括同期
一鍵同步需要會員、同步條款與已儲存的帳密（功能 → 同步與匯入）|Sync now needs membership, the sync terms and a saved login (Features → Sync & import)|一括同期には会員登録、同期の利用規約、保存済みのログイン情報が必要です（機能 → 同期と取込）
同步中斷|Sync paused|同期を中断しました
回到 App 後繼續|Open the app to continue|アプリに戻ると再開します
同步中請勿離開 App|Stay in the app while it syncs|同期中はアプリを離れないでください
勾選後會自動登入並繼續同步|Once ticked, it signs in and carries on syncing|チェックすると自動でログインして同期を続けます
{0}：上次沒有完成|{0}: did not finish last time|{0}：前回は完了しませんでした
每月 1 號華南暫停簽帳卡查詢，刷卡紀錄明天再同步|Hua Nan closes debit card inquiry on the 1st; card records sync tomorrow|毎月1日は華南のデビットカード照会が停止します。利用明細は翌日同期します
同步頻率|Sync frequency|同期の頻度
每 8 小時一次|Every 8 hours|8時間ごと
每次開啟 App|Every time the app is opened|アプリを開くたび
看過了，封存|Seen, archive them|確認済みとしてアーカイブ
已記為：{0} {1}|Recorded as {0} {1}|記録済み：{0} {1}
查看或修改原紀錄|View or edit the entry|元の記録を表示・編集
併成一筆（記在銀行帳戶）|Merge into one (bank account)|1件にまとめる（銀行口座）
仍要匯入|Import anyway|それでも取り込む
無法併成一筆（原紀錄可能改過），請直接修改原紀錄。|Couldn't merge (the entry may have been edited). Edit the entry instead.|まとめられません（元の記録が編集された可能性があります）。元の記録を編集してください。
這些明細已自動記帳，但判斷不出分類。可以修改或排除。|These were recorded automatically, but no category could be worked out.|自動で記帳しましたが、分類を判断できませんでした。
確認自動記帳|Check automatic entries|自動記帳の確認
稍後|Later|あとで
記帳自動化|Bookkeeping,|記帳の自動化
一次到位|automated|まるごと
銀行與發票自動帶入，帳本和家人同步。帳戶與帳本不再受限。|Bank lines and invoices come in by themselves, and ledgers sync with your family. No limits on accounts or ledgers.|銀行明細とレシートを自動で取り込み、帳簿は家族と同期。口座と帳簿の制限もありません。
免費試用 {0}，之後以 {1}／月自動續訂，直至取消|{0} free, then {1}/month, renewing until cancelled|{0}無料、その後は月{1}で解約するまで自動更新
{0} 週|{0} weeks|{0}週間
{0} 個月|{0} months|{0}か月
到期前 24 小時內自動續訂，可隨時在 Apple ID 的訂閱設定取消。|Renews within 24 hours before it ends. Cancel any time in your Apple ID subscriptions.|期限の24時間以内に自動更新されます。Apple IDのサブスクリプション設定でいつでも解約できます。
自動寫入帳戶|Account for auto-import|自動記帳の口座
選定帳戶後，新發票才會自動寫入。|New invoices are written automatically once an account is chosen.|口座を選ぶと新しいレシートが自動で記帳されます。
{0} 筆已記過，已排除|{0} already recorded, left out|{0}件は記録済みのため除外
先用免費版|Continue with the free plan|無料版で始める
以 {0}／月自動續訂，直至取消|{0}/month, renewing until cancelled|月{0}で解約するまで自動更新
購買永久會員|Buy lifetime|永久プランを購入
開始免費試用|Start free trial|無料で試す
記帳、資產、統計與預算|Records, assets, charts and budgets|記帳・資産・分析・予算
快速記帳|Quick entry|すばやく記帳
計算機、文字與 AI 記帳|Keypad, text and AI entry|電卓・テキスト・AI入力
資產管理|Assets|資産管理
帳戶、信用卡與證券|Accounts, cards and securities|口座・カード・証券
統計分析|Analysis|分析
收支圖表與 PDF 匯出|Charts and PDF export|収支グラフとPDF出力
預算規劃|Budgets|予算
日均額度與發薪週期|Daily allowance and pay cycles|1日の予算と給料日サイクル
自動帶入|Brought in for you|自動取り込み
銀行、發票與電子票證（會員功能）|Bank, invoices and transit cards (members)|銀行・レシート・交通系カード（会員機能）
開啟 App 時抓取新明細|New lines when you open the app|起動時に新しい明細を取得
載具發票與銀行扣款併成一筆|Invoice and bank charge become one entry|レシートと引き落としを1件に
悠遊卡、一卡通與 icash|EasyCard, iPASS and icash|悠遊カード・iPASS・icash
自動分類|Auto categories|自動分類
在手機上學習你的記帳習慣|Learns your habits on the phone|端末内で記帳の傾向を学習
不只記帳|More than records|記帳だけじゃない
共享、備份、個人化|Share, back up, personalise|共有・バックアップ・カスタマイズ
共同帳本|Shared ledgers|共有帳簿
和家人或夥伴一起記帳|Keep books with family or partners|家族や仲間と一緒に記帳
桌面小工具|Home screen widget|ホーム画面ウィジェット
快速查看與記一筆|Glance and add an entry|確認してすぐ記帳
iCloud、Google Drive 或伺服器|iCloud, Google Drive or your server|iCloud・Google Drive・サーバー
個人化設定|Personalise|カスタマイズ
主題與字型隨喜好調整|Themes and fonts your way|テーマとフォントを自由に
準備就緒|All set|準備完了
從第一筆記錄開始|Start with your first entry|最初の記録から始めましょう
銀行讀到的明細|Lines read from the bank|銀行から読み取った明細
已記帳|In the book|記帳済み
待匯入|Waiting to import|取込待ち
帳本已有相同的紀錄，沒有匯入|Left out: the book already has the same entry|同じ記録があるため取り込んでいません
已封存，不再匯入|Archived, no longer imported|アーカイブ済みのため取り込みません
撤回或刪除過，不再匯入|Taken back or deleted earlier, no longer imported|取消・削除済みのため取り込みません
刷卡的另一列，由刷卡紀錄記帳|Another line of a card purchase; the card record books it|カード利用の別の行（カード明細で記帳）
沒有列入（早於起始日，或還沒處理）|Not listed (before the start day, or not handled yet)|未掲載（開始日より前、または未処理）
放回待匯入|Put back in the waiting list|取込待ちに戻す
放回帳本|Put back in the book|帳簿に戻す
還沒有從銀行讀到明細|Nothing has been read from the bank yet|銀行からまだ明細を読み取っていません
只看沒有記帳的|Only those not in the book|未記帳のみ表示
銀行最近 60 天讀到的每一筆，以及它現在在哪裡。|Every line the bank showed in the last 60 days, and where it is now.|直近60日に銀行から読み取った明細と、現在の状態です。
已封存的明細|Archived lines|アーカイブした明細
沒有封存的明細|Nothing is archived|アーカイブした明細はありません
封存的明細不會再匯入。放回後會出現在待匯入清單，由您決定要不要寫入。|Archived lines are not imported again. Put one back and it waits in the list until you decide.|アーカイブした明細は取り込まれません。戻すと取込待ちに表示され、書き込むかどうかを選べます。
封存|Archive|アーカイブ
已由另一筆帳目代表（加值、退款或報銷）|Another entry stands for it (top-up, refund or claim)|別の記録が代わりに記帳済み（チャージ・返金・精算）
等刷卡紀錄讀到後記帳|Waiting for the card record, which books it|カード明細の取得後に記帳します
帳本已有這筆，或已由另一筆代表，所以沒有放回。|Not put back: the book already has it, or another entry stands for it.|記帳済み、または別の記録が代わりになっているため、戻していません。
"""#
