# 去廣告內購設定清單（RevenueCat）

App 端已完成（`app/lib/shell/ads_service.dart`、`remove_ads_sheet.dart`）：讀取 RevenueCat 目前 Offering 的第一個 Package、購買、還原購買、權益監聽（權益 id 固定為 `remove_ads`）。
RevenueCat 公開 SDK key 為空時，商店按鈕顯示「商店尚未就緒」，不影響其他功能。

## 要建立的東西（固定值）

| 項目 | 值 |
| --- | --- |
| 商品類型 | 一次性、非消耗型（Non-consumable / One-time product） |
| 商品 ID（兩個商店都用） | `remove_ads` |
| 價格 | US$0.99（台灣約 NT$30；各地區由商店換算） |
| RevenueCat Entitlement | `remove_ads` |
| RevenueCat Offering | `default`，設為 Current，內含一個 Package（建議 Lifetime），指向 `remove_ads` |
| iOS Bundle ID | `com.retrotron.pocketAndTime` |
| Android Application ID | `com.retrotron.pocket_and_time` |

## 步驟

1. **App Store Connect**：建立 App 記錄（上述 Bundle ID）→ 協議、稅務、銀行（Paid Apps Agreement）要先生效 → App 內購買項目新增「非消耗型」，產品 ID `remove_ads`，價格 US$0.99，補上各語言顯示名稱與說明與審核用截圖。
2. **Google Play Console**：建立 App（上述 Application ID）→ 至少上傳一個內部測試版本的 AAB（內購商品要 App 已上傳才能建立）→ 「應用程式內產品」新增 `remove_ads`，價格 US$0.99 並啟用。
3. **RevenueCat**：建立 Project → 新增 iOS 與 Android 兩個 App（填 Bundle ID／Application ID，iOS 需 App Store Connect 的 In-App Purchase key，Android 需 Google Play 服務帳號 JSON）→ Products 匯入 `remove_ads` → Entitlement `remove_ads` 綁定該商品 → Offering `default` 加一個 Package 並設為 Current。
4. 取得兩個**公開 SDK key**（iOS 以 `appl_` 開頭、Android 以 `goog_` 開頭），建置時以 dart-define 傳入，不要寫進程式碼：

```bash
flutter build ipa --release --dart-define=RC_KEY_IOS=appl_xxx --dart-define=API_BASE=https://你的網域/api
flutter build appbundle --release --dart-define=RC_KEY_ANDROID=goog_xxx --dart-define=API_BASE=https://你的網域/api
```

## 測試

- iOS：沙盒測試帳號（App Store Connect → 使用者與存取權限 → 沙盒），在實機登入後購買不會真的扣款。
- Android：Play Console 把測試人員加入授權測試名單，使用內部測試軌道安裝。
- 驗證項目：購買成功後橫幅消失且重開 App 仍保持；刪除重裝後按「還原購買」可恢復；取消購買不顯示錯誤。

## 進度紀錄（2026-12-14）

### Apple（團隊：Huang Jui-Ming，Team ID X327H78V8P，個人方案有效至 2027/11/22）
- 已註冊 Bundle ID `com.retrotron.pocketAndTime`（顯示名稱 Pocket and Time）。
- 已建立 App Store Connect App「Pocket & Time」（Apple App ID 6846900961，主要語言繁體中文，SKU `pocket-and-time-ios`）。
- 已建立非消耗型內購 `remove_ads`（Apple ID 6846901084）：供應 175 個國家/地區、基準價 US$0.99（台灣自動換算為 NT$30）、顯示名稱與說明已填繁中與英文（`移除廣告` / `Remove Ads`）。狀態「準備提交」，已儲存。
- 付費 App 協議有效；銀行帳戶尚有「使用者資訊待完成」，需本人在 商務 → 協議 補齊，否則付款可能延遲。

### Google Play（開發人員帳戶 ID 8356446909954375295，個人帳戶）
- 已建立 App「Pocket & Time」（App ID 4972603860989428849，套件 `com.retrotron.pocket_and_time`，遊戲、免費）。
- 已上傳簽署 AAB（版本 1 / 1.0.0，API 24+）到內部測試軌道，**僅存草稿，尚未送出發布**；草稿內的 1.0.0+1 連的是 127.0.0.1，需改傳 1.0.0+2（已用正式 Game Center 網址建置）。
- 已建立一次性產品 `remove_ads`（購買選項 `remove-ads`，已啟用，174 個國家/地區）：基準價 US$0.99、台灣手動設為 NT$30（自動換算會是 NT$35）。
- 上傳金鑰在 `~/.pocket_and_time_signing/`（務必備份）。

### 尚未完成
- 內購審查截圖（顯示購買畫面，約 640×920 以上）：上傳後才能「新增以供審查」。第一個內購須與 App 新版本一起提交審查。
- Play 商店資訊、內容分級、資料安全表單、隱私權政策網址、內部測試人員名單；Play 營利頁顯示「立即開始」，可能需先完成付款資料（商家帳戶）。
- RevenueCat：Project、兩平台 App、Product 匯入、Entitlement、Offering、取得公開 SDK key。
