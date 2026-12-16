# Pocket & Time · Flutter 雙平台改編規劃（v2：Dart 原生＋PHP/MySQL）

> 目標：iOS + Android 單一 Flutter 程式碼庫，加入橫幅廣告（可付費移除）、後端與排行榜、暱稱/頭像、問題回報、外接手把/鍵盤與每遊戲按鍵映射。

## 1. 現況盤點

| 項目 | 現況 |
|---|---|
| 結構 | `index.html`（宿主：選單、說明書、成就、6 語系 I18N、震動）＋ 8 個獨立遊戲 `*-gw.html`（各約 250–320 行，Canvas + Web Audio） |
| 遊戲 ID | `cat` `chef` `fire` `diver` `astro` `fortress` `maze` `boxing`（README 只寫 5 款，實際 8 款） |
| 宿主↔遊戲通訊 | 遊戲以 `postMessage` 送 `HAPTIC`、`SCORE`（**每次得分就送，沒有遊戲結束事件**）；宿主送 `START_TRAINING` |
| 輸入 | 各遊戲在 `keydown` 內寫死按鍵（方向/WASD/Space/Z/X/Enter）＋ HTML 實體按鈕 `pointerdown` |
| 儲存 | `localStorage`：最高分（`gw_*_hi`）、成就、語言、震動 |
| 已有伏筆 | `HapticEngine` 已預留 Capacitor 介面 |

## 2. 關鍵決策（含建議）

### D1. 遊戲層：**已決定 → 原生 Dart 重寫（以驗證結果為條件）**
條件是「能確定忠實還原」。做法是把還原度變成可量測的指標，而不是憑感覺：
1. **邏輯**：以原始 HTML 的 JS 當「標準答案」，固定亂數種子與時鐘，用機器人腳本跑 4 萬幀，逐幀比對 Dart 版的遊戲狀態、音效請求、震動/計分事件。
2. **繪圖**：Dart 版不重寫繪圖邏輯，而是實作一層與 HTML5 Canvas 2D 同語意的 `Ctx2D`，繪圖呼叫與 JS 逐行對應，並比對「每一個 canvas 呼叫」。再把同一份呼叫串分別丟給 Chrome 與 Flutter 渲染、做像素差異比對。
3. **音效 / 字型 / 手感**：音效比對「音符序列」，並以聽感驗收；字型需內嵌 Orbitron / Noto Sans TC；手感以實機驗收。

試點（貓抓老鼠）結果見 §12。八款全部通過同樣的驗證才算完成；若某款過不了，該款才退回 Capacitor/WebView 方案（另行討論）。

### D2. 後端：**已決定 → 共享主機 PHP + MySQL**（見 §6）

### D3. 內購：建議 **RevenueCat** 包 `purchases_flutter`（與你的 PHP 後端無關，收據驗證由它處理）
單一非消耗型商品 `remove_ads`，處理收據驗證、還原購買、雙平台差異。價格：台灣 NT$30、美國 US$0.99（App Store 無 $1.00 級距；Google Play 可設 $1.00）。若不想多一個服務，可改用 `in_app_purchase` 官方套件＋自行驗證收據。

### D4. 頭像：**已決定 → 內建頭像，註冊時隨機指派**
頭像由 App 內程式繪製（形狀 × 配色 × 圖示，約數百種組合），伺服器只存 `avatar_id` 字串（如 `s3-c5-i2`），不存圖片，因此沒有上傳審核問題。使用者可「換一個」重新抽。暱稱仍屬使用者生成內容，需髒字過濾與檢舉機制。

### D5. 週/月邊界時區
建議全球統一用 **UTC**（週一 00:00 起算），避免跨時區爭議；UI 顯示「本週剩餘 X 天」。

## 3. App 架構

```
pocket_and_time/            # flutter create，org 例如 com.xxx.pocketandtime
├─ assets/fonts/            # Orbitron、Noto Sans TC（OFL，內嵌）
├─ lib/
│  ├─ main.dart, app.dart   # 路由、主題、DI（Riverpod）
│  ├─ core/                 # 設定、日誌、本機儲存（shared_preferences / drift）
│  ├─ games/                # 8 款純 Dart 遊戲 + GameDef(id, actions[], 預設按鍵) + GameView（Ticker + CustomPaint）
│  ├─ input/                # 輸入抽象層、綁定儲存、手把/鍵盤 adapter、綁定 UI
│  ├─ ads/                  # BannerHost、同意流程(UMP/ATT)、AdsController
│  ├─ iap/                  # EntitlementRepo（removeAds）
│  ├─ backend/              # ApiClient(dio)、ScoreRepo、ProfileRepo、ReportRepo、離線佇列
│  ├─ features/
│  │   ├─ home/ (遊戲選單)  ├─ play/  ├─ leaderboard/  ├─ profile/
│  │   ├─ report/           ├─ manual/ (說明書、成就)  └─ settings/
│  └─ l10n/                 # ARB：zh-Hant、en、ja、ko、fr、it（由現有 I18N 轉出）
└─ server/                  # PHP API、schema.sql、管理頁（部署到共享主機）
```
主要套件：`flutter_riverpod`、`go_router`、`dio`、`flutter_secure_storage`、`flutter_soloud`（低延遲音訊）、`google_mobile_ads`、`purchases_flutter`、`gamepads`、`image_picker`、`image`（壓縮）、`device_info_plus`、`package_info_plus`、`shared_preferences`、`flutter_localizations`。

版面：全程**橫向**（manifest 已是 landscape）。頂部固定一條 **自適應橫幅（anchored adaptive banner）**，其下才是遊戲區；已購買者該區塊直接收起（高度 0）。橫向下橫幅約 32–50dp，遊戲區等比縮放即可。

## 4. 遊戲層：Dart 原生移植架構

```
lib/core/ctx2d.dart          Canvas 2D 抽象介面（純 Dart）＋ RecordingCtx（測試用錄製）
lib/core/flutter_ctx2d.dart  以 dart:ui Canvas 實作，含 Canvas 語意（路徑固定於裝置座標、miter limit 10 等）
lib/core/lcd.dart            共用 drawSegment / 七段顯示器
lib/core/piezo.dart          PiezoEngine（各遊戲旋律）→ ToneOutput（實際發聲 / 測試記錄）、HostEvents
lib/games/<game>/…           每款一個純 Dart 遊戲類別（不依賴 Flutter），update(nowMs) / render(ctx,W,H) / input(action)
```
- 遊戲類別 **不依賴 Flutter**，因此可用純 `dart run` 與原始 JS 做逐幀比對。
- 輸入統一為動作字串（`UP DOWN LEFT RIGHT ACTION ACTION2 START GAME_A GAME_B TIME ACL SOUND TRAINING`），鍵盤/手把/觸控都只是把裝置輸入映射成動作（§9）。
- 新增 `HostEvents.onGameOver(score, durationMs, mode)`：一局結束時觸發一次（訓練模式不觸發），排行榜只靠它。
- 畫面尺寸：沿用原 canvas 像素座標系（寬高 = 版面尺寸 × min(dpr,2)，最小 320×200），再縮放到實際版面，確保 `2.5px` 這類絕對像素值與原版一致。
- 殼層（掌機外殼：金色面板、紅色橡膠按鈕、螺絲）由 Flutter Widget 重建，再與原 CSS 截圖比對。
- 逐款驗證工具：`app/tool/js_trace.js`（JS 標準答案）、`app/tool/trace_dart.dart`、`app/tool/compare_traces.js`、`app/tool/pixel/*`（Chrome vs Flutter 像素比對）。

## 5. 廣告與內購
- `google_mobile_ads`：測試 ID 開發 → 正式 ID；`UMP` 同意（歐盟）＋ iOS `ATT` 提示；兒少設定依上架分級決定（建議定位 12+/非兒童，避免 COPPA 限制）。
- `EntitlementRepo.removeAds`：啟動時向 RevenueCat 取權益並快取本機；購買/還原按鈕放在設定頁與橫幅右側「✕ 移除廣告」。購買成功即時收起橫幅。
- 離線時沿用最後一次權益快取；權益也存在後端 `profiles`（匿名帳號重灌後可由 RevenueCat 帳號還原）。

## 6. 後端與排行榜（共享主機 PHP + MySQL）

**需向主機商/你確認**：PHP ≥ 8.0、MySQL ≥ 5.7（8.0 更佳）、是否有 HTTPS、單檔上傳上限（`upload_max_filesize`）、可否用 cron（清理過期資料）、可否寄信（`mail()`/SMTP）。

### 架構
純 PHP 8 + PDO（預處理語句），單一入口 `api/index.php` 路由，回傳 JSON，無框架依賴，丟到 `public_html/api/` 即可。設定檔與上傳資料放在網站根目錄之外。

### 認證（無密碼、零摩擦）
- 首次啟動 `POST /v1/register`：伺服器產生 `user_id`、隨機 `token`（32 bytes）與隨機暱稱/頭像；只存 `sha256(token)`；App 把 token 存進 Keychain / Keystore（`flutter_secure_storage`）。
- 之後所有請求帶 `Authorization: Bearer <token>`。
- 換機還原：設定頁產生一次性「轉移碼」（10 分鐘有效）；v2 再加綁定 Apple/Google。
- 註冊/送分/回報皆做 IP + user 雙重限流（MySQL 計數表，共享主機沒有 Redis）。

### 資料表（MySQL / InnoDB / utf8mb4）
```sql
CREATE TABLE users (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  token_hash CHAR(64) NOT NULL UNIQUE,
  nickname VARCHAR(16) NOT NULL, nickname_lc VARCHAR(16) NOT NULL UNIQUE,
  avatar_id VARCHAR(16) NOT NULL,            -- 例 's3-c5-i2'，由 App 繪製
  nick_changed_at DATETIME NULL, banned TINYINT(1) NOT NULL DEFAULT 0,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE score_runs (                       -- 每局原始紀錄（稽核/重算）
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  user_id BIGINT UNSIGNED NOT NULL, game_id VARCHAR(12) NOT NULL, mode VARCHAR(8) NOT NULL,
  score SMALLINT UNSIGNED NOT NULL, duration_ms INT UNSIGNED NOT NULL,
  client_ver VARCHAR(16), created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  KEY (user_id, created_at)
);
CREATE TABLE lb_entries (                       -- 每人×遊戲×期間一列
  user_id BIGINT UNSIGNED NOT NULL, game_id VARCHAR(12) NOT NULL,
  period ENUM('week','month','all') NOT NULL, period_key VARCHAR(8) NOT NULL, -- '2026W50' | '202612' | 'all'
  best SMALLINT UNSIGNED NOT NULL DEFAULT 0, total INT UNSIGNED NOT NULL DEFAULT 0,
  plays INT UNSIGNED NOT NULL DEFAULT 0, updated_at DATETIME NOT NULL,
  PRIMARY KEY (user_id, game_id, period, period_key),
  KEY idx_best  (game_id, period, period_key, best  DESC),
  KEY idx_total (game_id, period, period_key, total DESC)
);
CREATE TABLE bug_reports (id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY, user_id BIGINT UNSIGNED, category VARCHAR(12),
  message TEXT NOT NULL, game_id VARCHAR(12), app_ver VARCHAR(16), device VARCHAR(120), os VARCHAR(40), locale VARCHAR(12),
  has_pad TINYINT(1), images JSON, status ENUM('new','seen','done') DEFAULT 'new', created_at DATETIME DEFAULT CURRENT_TIMESTAMP);
CREATE TABLE user_reports (id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY, reporter BIGINT UNSIGNED, target BIGINT UNSIGNED,
  reason VARCHAR(40), created_at DATETIME DEFAULT CURRENT_TIMESTAMP);
CREATE TABLE rate_limits (k VARCHAR(80) PRIMARY KEY, n INT, reset_at DATETIME);
```

### API
| 端點 | 說明 |
|---|---|
| `POST /v1/register` | 建立使用者，回 `user_id, token, nickname, avatar_id` |
| `POST /v1/profile` | 改暱稱 / 換頭像（暱稱 2–16 字、唯一、髒字過濾、7 天冷卻） |
| `POST /v1/scores` | `{game, mode, score, duration_ms}` → 寫 `score_runs`，並對 week/month/all 三列 `INSERT … ON DUPLICATE KEY UPDATE best=GREATEST(best,VALUES(best)), total=total+VALUES(total), plays=plays+1`（同一交易） |
| `GET /v1/leaderboard?game=&period=&metric=best\|total&limit=&offset=` | 名次、暱稱、頭像、數值；同分同名次 |
| `GET /v1/leaderboard/me?…` | 我的名次（`SELECT COUNT(*)+1 … WHERE 數值 > 我的數值`） |
| `POST /v1/reports/bug` | multipart：文字 + 最多 3 張圖 |
| `POST /v1/reports/user` | 檢舉暱稱 |

- **期間**：以 UTC 計算 `period_key`（週一起算 ISO 週）；歷史週/月資料保留，不需要排程重置。
- **離線佇列**：App 先把結算寫入本機佇列，連線後重送；每筆帶客戶端產生的 `run_id`（UUID）讓重送冪等。
- **防作弊（誠實說明）**：分數由客戶端產生，無法杜絕；緩解 = 分數上限 9999、各遊戲「分數/時間」理論上限檢查、頻率限制、後台可隱藏/封鎖。有獎勵時才需更重的方案。
- **安全**：僅 HTTPS、全部 PDO 預處理、輸出一律 JSON、`.htaccess` 禁止直接存取設定檔、錯誤訊息不外洩內部資訊。

## 7. 暱稱與頭像
註冊時由伺服器給隨機暱稱（如 `Player-4F2A`）、App 給隨機頭像 `avatar_id`；個人頁可改暱稱、按「換一個」重抽頭像。頭像由 App 以程式繪製（8 款遊戲主題圖示 × 底色 × 外框），完全不傳圖片。暱稱：髒字過濾、排行榜項目長按「檢舉」（`user_reports`）、後台可改名/封鎖（Apple 1.2 UGC 要求）。

## 8. 問題回報
- 表單：類別（Bug/建議/其他）、描述（必填，≤1000 字）、遊戲（預設目前遊戲）、最多 3 張截圖（`image_picker`，壓縮至長邊 1280、JPEG 80%）。
- 自動附帶：App 版本、OS/機型、語系、遊戲 ID、是否外接手把、使用者 ID。
- 伺服器：驗證 MIME（`finfo`，只收 JPEG/PNG）、用 GD 重新編碼（移除 EXIF/惡意內容）、隨機檔名存到網站根目錄**之外**的資料夾，由管理頁（Basic Auth + HTTPS）讀取顯示；新回報以 `mail()`/SMTP 通知你。
- 防濫用：每日上限、需連網（離線時暫存草稿）。

## 9. 外接手把/鍵盤與按鍵映射

**輸入抽象層**
```
實體事件 ─► InputAdapter ─► DeviceInput(key:'kb:W' | 'pad:A' | 'pad:DPAD_LEFT' …)
                                   │
              BindingStore[gameId]: Map<DeviceInput, GameAction>
                                   ▼
                 Game.input(action)
```
- **鍵盤**：Flutter `HardwareKeyboard` / `Focus`。iOS/Android 外接藍牙鍵盤皆可。
- **手把**：`gamepads` 套件（iOS GameController、Android InputDevice 事件）；十字鍵/ABXY/肩鍵/Start 映射為 `pad:*`，類比搖桿以門檻轉為四方向。Android 手把也會產生按鍵事件，需去重。
- **綁定儲存**：每遊戲一份 `Map<action, List<DeviceInput>>`，支援一個動作多個按鍵；預設值依現有按鍵（方向/WASD、Space/Z、X/Enter、1/2 切換 A/B、T/M）。以 `shared_preferences` 儲存，登入後可選擇同步雲端。
- **設定 UI**：每遊戲一頁，列出該遊戲的動作；點選後進入「請按下要綁定的按鍵…」擷取模式（Esc/手把 Start 取消）；衝突時提示並可交換；「還原預設」按鈕；即時測試區顯示目前按下的輸入。
- **連線狀態**：偵測到手把/鍵盤時在頂部顯示小圖示；有手把時可隱藏觸控按鍵（遊戲內 HTML 實體按鍵保留，不影響）。

## 10. 里程碑

| 階段 | 內容 | 驗收 |
|---|---|---|
| M0 試點 ✅ | Flutter 專案、`Ctx2D`、貓抓老鼠移植、逐幀/逐繪圖呼叫/像素驗證 | 見 §12 |
| M1 其餘 7 款 | 逐款移植＋同樣三層驗證（狀態 / 繪圖呼叫 / 像素）；內嵌字型；音效合成 | 8 款全部通過 |
| M2 殼層 | 掌機外殼 Widget、選單、說明書、成就、6 語系、震動、橫向版面 | 與原版截圖比對 |
| M3 輸入 | 輸入抽象層、鍵盤、手把、綁定 UI | 兩平台實機以鍵盤/手把遊玩並可自訂 |
| M4 廣告＋內購 | 橫幅、同意流程、移除廣告、還原購買 | 測試廣告顯示；沙盒購買後消失 |
| M5 後端＋排行榜 | PHP API、資料表、註冊/暱稱/頭像、結算上傳、6 組榜 UI | 多帳號交叉驗證名次與期間切換 |
| M6 問題回報 | 表單、截圖上傳、通知 | 收到含截圖與裝置資訊的通知 |
| M7 上架 | 圖示/截圖/隱私政策/資料安全表單、ATT、年齡分級、TestFlight/內測 | 通過審核 |

## 11. 風險與待確認
1. **音效**：原版為 Web Audio 即時合成的方波/鋸齒波。Dart 版需自行合成 PCM 播放；延遲與音色要實機聽感驗收（低延遲音訊套件如 `flutter_soloud`）。
2. **字型**：原版依賴 Google Fonts 的 Orbitron 與 Noto Sans TC（線上載入）。原生版需把字型檔內嵌進 App（授權皆為 OFL，可再散布）。
3. **版面**：橫幅佔用頂部高度，橫向小螢幕遊戲區會變小；需在 iPhone SE 級裝置驗證。
4. **著作權/商標**：畫面顯示的是 `RETROTRON`，但 CSS class 名稱叫 `nintendo-pill`；畫面上無問題，改編時順手改名。另外「Game & Watch」風格（`-gw` 檔名）與外觀為致敬 1980s 掌機，上架前建議確認描述文字不使用第三方商標。
5. **隱私**：廣告、匿名 ID、問題回報截圖都需要隱私政策與商店資料揭露。
6. **README 與實際不符**：寫五款、實有八款，順手更新。

## 12. 遊戲層移植結果（8 款全數完成）

**驗證方法**：以原始各遊戲 HTML 內的 JS 為標準答案（固定亂數種子、固定時鐘、錄製 Canvas 呼叫與音效請求）。先由機器人在 JS 版玩出一份輸入腳本（每款 42,000 幀≈11.7 分鐘，涵蓋 TIME / GAME_A / GAME_B / TRAINING / GAME_OVER / ACL），再把同一份腳本餵給 Dart 版逐項比對。

| 遊戲 | key | 狀態快照（42,000 幀） | 音效/事件筆數 | Canvas 取樣畫面 | 最高分 | 結果 |
|---|---|---|---|---|---|---|
| 貓抓老鼠 | cat | 完全相同 | 5,144 | 817 | 5,690 | ✔ |
| 章魚大廚 | chef | 完全相同 | 8,581 | 799 | 9,999 | ✔ |
| 消防隊 | fire | 完全相同 | 11,586 | 816 | 9,999 | ✔ |
| 採珠人（雙螢幕） | diver | 完全相同 | 9,007 | 793 | 9,999 | ✔ |
| 太空清道夫 | astro | 完全相同 | 10,661 | 839 | 9,999 | ✔ |
| 星際要塞 | fortress | 完全相同 | 17,676 | 875 | 9,999 | ✔ |
| 幽靈迷宮（雙螢幕） | maze | 完全相同 | 17,339 | 1,465 | 1,400（含大量 GAME_OVER 畫面） | ✔ |
| 機甲拳擊 | boxing | 完全相同 | 9,917 | 815 | 9,999 | ✔ |

- 全部 8 款在最終回歸中同時通過：狀態、音效/震動/計分事件、所有取樣畫面的每一個 Canvas 呼叫（合計約 700 萬次呼叫）。比對器經故意改值測試，確認能抓出差異。
- **像素比對（Chrome vs Flutter，同一串繪圖呼叫，已內嵌 Orbitron / Noto Sans TC 並含文字）**：幾何與文字位置一致；差異僅在文字邊緣的反鋸齒（800px 畫面差異 >48/255 的像素 ≤0.1% 墨跡，1200px 畫面文字邊緣最多約 3%），肉眼無差。
- 過程中抓到並修正的真實語意差異：原版 `GAME OVER` 面板沒有 `beginPath()`，會以面板線寬重描上一個路徑（Canvas 路徑固定在裝置座標）；`FlutterCtx2D` 已按 Blink 的語意實作。
- `performance.now()` 在拳擊的「UPPER READY」閃爍中被用到：Dart 版以遊戲時鐘取代，已比對一致。
- Dart 版另外新增 `onGameOver(score, durationMs, mode)` 事件（原版沒有），供之後上傳成績使用，不納入 JS 比對。

**尚未驗證（不是已通過）**：真實音訊輸出的音色與延遲、實機操作手感與效能、掌機外殼 Widget、成就系統（`index.html` 的 ACHIEVEMENTS_DEF，需在殼層移植）。

**重現指令**（在 `app/` 目錄）：
```bash
tool/run_game.sh <cat|chef|fire|diver|astro|fortress|maze|boxing>   # 產生腳本 → JS 追蹤 → Dart 追蹤 → 比對
```
像素比對：`node tool/pixel/make_cases_text.js <js追蹤> <目錄>`，以 Chrome 截圖後執行 `PIXEL_DIR=<目錄> flutter test test/pixel_dump_test.dart` 與 `python3 tool/pixel/compare.py <目錄>`。

## 13. 殼層（M1）進度

已完成：選單頁（預留橫幅廣告位）、單螢幕掌機外殼（配色/按鈕依各遊戲）、翻蓋雙螢幕外殼（採珠人、幽靈迷宮）、LCD 繪製（`FlutterCtx2D`）、觸控按鈕（pointer-down）、實體鍵盤基本對應、最高分本機儲存（shared_preferences）、震動、音效合成（原版的振盪器＋增益包絡，渲染成 PCM 後經 flutter_soloud 播放）。已在 iOS 模擬器（iPhone 6.9）確認選單、貓抓老鼠（含 GAME A 操作）、採珠人雙螢幕畫面正常。

尚未完成／未驗證：音訊實際聽感與延遲（模擬器無法驗證）、Android 實機、其餘 6 款的外殼細節與原版逐一比對（按鈕順序為依 HTML 推定）、說明書、成就、多語系、手把與自訂按鍵、廣告/IAP、排行榜。

## 14. 後端與排行榜（M3）進度
- 已完成：`backend/`（PHP 8 + PDO 單一入口、`schema.sql`、整合測試 `tests/api_test.py` 全數通過）、App 端 `ApiClient`（匿名註冊、token 存 Keychain、離線佇列＋`run_id` 冪等）、排行榜頁（8 款 × 週/月/總 × 最高/累積）、個人檔案（暱稱、隨機內建頭像）、長按檢舉暱稱。
- 後續已完成：問題回報（文字＋截圖＋管理頁）、手把/鍵盤按鍵對應、iOS ATT（6 語系）、依系統語言自動選語言、轉移碼換機（舊機產生 10 碼一次性代碼，10 分鐘有效；新機輸入後伺服器換發 token、舊機失效；成就改由伺服器同步（`POST achievements`，聯集、取最早解鎖時間；解鎖時、啟動時、轉移後同步），設定與按鍵對應不轉移）。
- 未完成：管理頁（封鎖/改名）、暱稱髒字表擴充、正式主機部署與 HTTPS。
- 待你確認：主機 PHP/MySQL 版本、HTTPS、cron、mail。

## 15. AdMob 設定（2026-12-14 建立）
- iOS App ID `ca-app-pub-2798162236413648~5985553216`；橫幅單元 `…/9729357109`（TopBanner）
- Android App ID `ca-app-pub-2798162236413648~3637098185`；橫幅單元 `…/9863274389`（TopBanner）
- Release 版自動使用正式單元，debug/profile 一律用 Google 測試單元（`lib/config/app_config.dart`）。
- 待辦：AdMob 付款資料未完成（帳戶頁有紅色警示）；App 上架商店並關聯後才會開始審核／出廣告；iOS 需補 ATT 提示；`app-ads.txt` 放到開發者網站。


## 後端更新（2026-12-16）：改用通用 Game Center

- 原 PHP 後端（`backend/`）改寫並擴充為獨立專案 `../gamecenter`（Node 22 + TypeScript + Fastify + PostgreSQL 16），服務所有遊戲；設計見 `gamecenter/docs/DESIGN.md`。
- 已部署於共用 VPS：`https://gamecenter.bancheng.tech/v1`（systemd + Docker Postgres + nginx + Let's Encrypt，每日備份）。
- App 端：`AppConfig.apiBase` 在 release 預設指向上述網址；API 改為 `/v1/apps/pocket-time/...`，每款遊戲一個排行榜 `main`；成就同步與問題回報帶 app 識別。
- 帳號為全平台共用（暱稱、頭像、換機轉移碼），新遊戲沿用。
