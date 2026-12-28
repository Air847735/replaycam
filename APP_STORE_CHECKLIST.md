# App Store 下一版送審清單

> 給接手的人和 AI 模型看的：下一版送審之前要做完什麼、商店要填什麼。操作步驟在 `APP_STORE_SUBMISSION.md`。
>
> 第一次上架時的清單（2026-06）已經用完，這份是「更新一個已經在架上的 App」。
> 架上的資料與 Apple 的規定都是 2026-12-28 查的；隔了一段時間才送審的話，要重新查一次。

## 架上現在的樣子

| 項目 | 內容 |
|---|---|
| 連結 | [App Store 頁面](https://apps.apple.com/tw/app/id6776966446)，App ID `6776966446` |
| 版本 | 2.0（2026-06-13 上架）；第一版 2026-06-08 |
| 開發者、版權 | TISS、© 2026 國家運動科學中心 |
| 分類、分級 | 運動、4+ |
| 價格、地區 | 免費，**只在台灣的商店**（查過美、日、港、星、德、英、澳、中都沒有） |
| 裝置 | iPhone、iPad；**Apple 晶片的 Mac 和 Apple Vision 上也下載得到**，見「Mac 與 Apple Vision」 |
| 語言 | 顯示「英文」。新版的專案語言是 `zh-Hant`，之後會顯示繁體中文 |
| 大小 | 7.9 MB。新版多了 MediaPipe 和模型檔，會大很多：安裝後約 45 MB、壓縮後約 26 MB（2026-12-28 用未簽署的封存量的） |
| 副標題 | 商店頁上沒有 |
| 截圖 | iPhone 2 張、iPad 1 張，都是舊的畫面 |
| 隱私權標示 | 「不收集資料」 |
| 隱私權政策連結 | `https://stcm.tiss.org.tw/privacy-policy.htm`，**打不開（404）** |
| 支援網址 | `https://www.tiss.org.tw`，有地址、電話、信箱，符合審查指南 1.5 |

## 送審前要做完的事

「誰」這一欄：模型＝可以直接改程式或文件（先問過使用者）；人＝要登入 App Store Connect、要動網站、或要做決定。

| | 要做的事 | 誰 | 說明 |
|---|---|---|---|
| ☐ | 改版本號 | 模型 | 專案裡還是 2.0（1），和架上一樣，上傳會被拒絕。`project.pbxproj` 的 `MARKETING_VERSION` 有兩處（Debug、Release）要一起改。改動很大，建議 3.0，由使用者決定。版本號換了之後，建置號可以從 1 開始；同一個版本每上傳一次要加 1 |
| ☐ | 補隱私權清單 `PrivacyInfo.xcprivacy` | 模型 | 沒有的話可能傳不上去。內容見下面 |
| ☐ | 隱私權政策放上網站 | 人 | `docs/privacy-policy.html` 已經改好，網站上還是 6 月那一份，和新版不符。中心核可後換上去，「最後更新」改成放上去那一天。檔名和位置不能變：App 裡的連結寫死在 `Settings/WebPage` |
| ☐ | 改正隱私權政策連結 | 人 | App Store Connect 上改成 `https://stcm.tiss.org.tw/privacy-policy.html`（少了最後一個字母）。[要等下一版上架才會生效](https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy)，想早點修好的話，請網站管理者讓舊網址也打得開 |
| ☐ | 重填隱私權標示 | 人 | 問題回饋會收資料，「不收集資料」不能再用。先填好儲存，**新版上架那一天才按「發佈」**。見下面 |
| ☐ | 決定 Mac 與 Apple Vision 要不要繼續提供 | 人 | 見下面 |
| ☐ | 換掉商店文字 | 人 | 建立新版本時，舊的說明會自動帶過去，裡面寫著「17 個關節」「最愛自動置頂」，都不對了。草稿見下面 |
| ☐ | 換掉截圖 | 人 | 舊截圖也會自動帶過去。見下面 |
| ☐ | 真機檢查 | 人 | `CLAUDE.md`「測試」一節最後幾段列了模擬器測不到的項目 |
| ☐ | 早一點試封存 | 人 | 新版從來沒有簽署後封存、上傳過（這台 Mac 最後一次封存是 2026-06-12）。不簽署的封存 2026-12-28 試過，成功。先用 Xcode 的 Validate App 檢查，它不會送出去；再傳到 TestFlight 用真機試。MediaPipe 的框架沒有附符號檔（dSYM），上傳時可能出現警告，那不是錯誤 |
| ☐ | 確認回饋表單還能用 | 人 | 從 App 打開一次，登入後裝置資料有自動填好 |

選做：`Info.plist` 加上 `ITSAppUsesNonExemptEncryption` = `NO`，之後每次上傳就不用再回答加密的問題。App 只用系統的 HTTPS，屬於豁免。

## 商店要填的內容

**以下是草稿，還沒有人核可過。** 描述、關鍵字、截圖要跟著新版本一起送審；只有「行銷宣傳文字」隨時可以改。

| 欄位 | 上限 | 內容 |
|---|---|---|
| 名稱 | 30 字 | ReplayCam（不變） |
| 副標題 | 30 字 | 運動動作延遲回放與分析（選填，現在沒有） |
| 分類 | | 運動（不變） |
| 版權 | | 上架那一年 + 國家運動科學中心 |
| 支援 URL | | `https://www.tiss.org.tw`（不變） |
| 隱私權政策 URL | | `https://stcm.tiss.org.tw/privacy-policy.html` |
| 分級問卷 | | 維持 4+。App 多了兩個網頁（回饋表單、隱私權政策），但沒有網址列、不能自由瀏覽，「未加限制的網頁存取能力」應該選「否」；選「是」會變成 16+ |

**關鍵字**（上限是 100 **位元組**，一個中文字算 3；下面這串是 97）

Apple 的說明寫每個關鍵字要超過兩個字元，所以不用「教練」「回放」這種兩個字的。不能放 App 或公司的名稱。

```
延遲錄影,延遲回放,動作分析,慢動作,骨架分析,關節角度,運動訓練,高爾夫
```

**行銷宣傳文字**（最多 170 字）

```
做完動作，馬上看到剛才的自己。新版可以隨時回放、選一段儲存，也可以匯入影片，分析身體各部位的角度與速度。影片與分析都在您的裝置上處理。
```

**描述**（最多 4000 字）

```
看見幾秒前的自己。

ReplayCam 將鏡頭拍到的畫面延遲數秒後播放。做完動作，抬頭就能看到剛才的自己，不需要請人幫忙拍攝，也不需要停下來找影片。

延遲畫面
— 延遲 1 到 30 秒，直接拖動時間軸上的標記調整（120 fps 時最長 20 秒）
— 小視窗同步顯示現在的畫面，方便確認位置與角度
— 支援 30、60、120 fps（依裝置與鏡頭而定）、前後鏡頭與左右翻轉

隨時回放，只存想要的一段
— 剛才的畫面隨時可以回放，相機同時繼續錄影
— 拉動時間軸兩端，選出一段儲存
— 也可以直接儲存剛才看到的片段，最長 35 秒
— ¼×、½× 慢動作，或一張一張看

骨架分析
— 標出身體 13 個位置，計算肘、膝、髖、肩左右共 8 個角度
— 計算肩、肘、腕、髖、膝、踝左右共 12 個部位的移動速度
— 在人形上點選想看的部位，只顯示需要的數據
— 可以匯入相簿或檔案裡的影片來分析（最長 60 秒）
— 骨架影片可以匯出整支或其中一段，存到相簿

整理片段
— 依日期排列，可以建立資料夾、標示最愛
— 從片段中另存一段，原本的片段不會改變

隱私
— 影片存放在您的裝置裡，骨架分析也在裝置上完成，不需要網路
— 不錄製聲音，不需要註冊帳號

速度是由畫面估算的數值，適合比較左右差異、找出動作最快的瞬間，不能取代測速儀器。本 App 的數據供運動訓練參考，不作為醫療用途。
```

**此版本的新增功能**（最多 4000 字，更新時必填）

```
這一版重新設計了整個 App。原有的片段、資料夾、最愛與設定都會保留。

新功能
— 立即回放：拍攝時碰一下時間軸，馬上看剛才的畫面，相機繼續錄影
— 選一段再儲存：拉動時間軸兩端，只存想要的部分
— 一張一張看，找出動作的關鍵瞬間
— 匯入相簿或檔案裡的影片做骨架分析（最長 60 秒）
— 各部位的移動速度，並可選擇要顯示哪些角度與速度
— 骨架影片可以只匯出其中一段
— 設定頁新增「問題回饋」

改進
— 骨架分析改用新的辨識模型，不用等分析完就能播放
— 外觀可以選擇淺色、深色或跟隨系統，橫向與 iPad 都有專屬的排列方式
— 影片存到相簿後會顯示提示
— 片段庫集中在同一頁，可以只看最愛或未分類

修正
— 相機掉幀時，儲存的影片變短、動作變快
— 來電或切換 App 之後，畫面停在舊影像
— 拍攝時螢幕自動鎖定

請留意：最愛的片段不再自動排到最前面，請改用片段庫的「最愛」。
```

**App 審查資訊的「備註」**（最多 4000 位元組，任何語言都可以）

```
ReplayCam shows the camera picture with a delay of 1 to 30 seconds, so that athletes can watch a movement right after doing it. No account is needed.

How to test
1. Tap 開始拍攝 (Start). After a short countdown the main picture shows the camera a few seconds ago; the small window shows the live picture.
2. Tap the time line or 回放 (Replay) to play the last seconds. Drag the two handles and tap 儲存這一段 (Save this part) to save a clip inside the app.
3. On the home page open 骨架分析 (Pose analysis) and choose a clip, or import a video of up to 60 seconds. Joint angles and speeds are calculated on the device with a bundled model (MediaPipe Pose Landmarker). Videos and results are not sent anywhere.

設定 (Settings) > 問題回饋 (Feedback) opens our Google Form in an in-app browser. Google asks for a sign-in because the form accepts file uploads. This is optional and not needed to use the app. The page says which device information will be filled in, and it can be switched off before the form opens.

Speeds are estimates for sports training, not medical measurements.
```

## 截圖

| 裝置 | 要的尺寸（直向；橫向把兩個數字對調） | 必要 | 可以用的模擬器 |
|---|---|---|---|
| 有動態島的 iPhone（中） | 1206 × 2622 或 1179 × 2556 | 是，至少 1 張 | iPhone 17 Pro、iPhone 17 |
| 13 吋 iPad | 2064 × 2752 或 2048 × 2732 | 是，至少 1 張 | iPad Pro 13-inch (M5) |
| 有動態島的 iPhone（大） | 1320 × 2868、1290 × 2796 或 1260 × 2736 | 否 | iPhone 17 Pro Max |

- 每種尺寸最多 10 張，`.png` 或 `.jpg`。**不能有透明色版**：模擬器截出來的 PNG 有，要先轉成 JPEG（`sips -s format jpeg 原檔.png --out 新檔.jpg`，2026-12-28 試過，轉完就沒有了）
- 拍攝頁要用真機截（模擬器沒有相機），尺寸要剛好是上面其中一種
- 畫面裡有真人時，要先得到本人同意
- 建議順序：拍攝頁（延遲畫面＋小視窗）、回放中選一段、分析頁（骨架＋表格）、在人形上選部位、片段庫、首頁
- 審查指南 2.3.3：截圖要是 App 使用中的樣子，不能只放標題、登入或啟動畫面
- iPhone Duo 的截圖 2027 年 4 月起才需要，而且只限用 iOS 27.1 SDK 以上建置的 App

## App Store 的隱私權標示

怎麼填由負責上架的人決定。這裡是要用到的事實和建議。

**App 會收到什麼**：只有使用者自己打開問題回饋的表單時。使用者寫的內容、截圖或影片（選填）、Email（選填）、裝置資料（可以關掉）；上傳檔案的人，還有他 Google 帳戶的名稱、Email 和相片。資料存在中心的 Google 帳號裡。影片、片段和分析結果不會送出去；MediaPipe 的使用統計在手機裡就被擋下了。

**能不能不申報**：Apple 對「選填的意見回饋」有例外，但[要全部條件都符合](https://developer.apple.com/app-store/app-privacy-details/)，其中一條是使用者每次都主動選擇提供。App 的裝置資料在表單打開時就先傳到 Google，不算完全符合，所以建議申報。App 裡的網頁收集的也算。

| 建議申報的類型 | 對應的內容 |
|---|---|
| 客戶支援（Customer Support） | 使用者寫的問題或想法 |
| 照片或影片（Photos or Videos） | 上傳的截圖、影片，上傳者的 Google 帳戶相片 |
| 電子郵件地址（Email Address） | 選填的 Email、上傳者的 Google 帳戶 |
| 姓名（Name） | 上傳者的 Google 帳戶名稱 |
| 其他診斷資料（Other Diagnostic Data） | 版本、機型、拍攝設定、片段的數量和占用空間、最近 3 支片段的錄製狀況 |

- 用途都選「App 功能」（Apple 把客戶支援算在這一項）；不用於追蹤
- 有留 Email 或上傳檔案的人，資料和本人連得起來，所以「連結到使用者身分」選「是」
- 按「發佈」就立刻換掉商店頁上的標示，不跟著版本走。[Apple 要求](https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy)答案只反映架上那一版收集的資料，而 2.0 版沒有問題回饋，所以先填好儲存，等新版要上架時才發佈
- Xcode 產生的隱私權報告會列出 MediaPipe 自己宣告的「效能資料」「其他診斷資料」。那些在手機裡就被擋下了，沒有送出去（`CLAUDE.md`「第三方套件」）
- 這裡、`docs/privacy-policy.html`、`Settings/FeedbackPage` 上的說明，三邊要一致

## App 自己的隱私權清單

App 沒有 `PrivacyInfo.xcprivacy`。[Apple 規定](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api)用到下面這幾種功能就要寫明理由，2024-05-01 起沒寫的不收。2.0 版沒有這個檔案還是上架了，但不能指望下一次也會過。檔案放在 `ReplayCam/PrivacyInfo.xcprivacy` 就會被打包進去，不用改專案檔（2026-12-28 用專案的複本試過）。

| App 用到的 | 在哪裡 | 類別 | 理由代碼 |
|---|---|---|---|
| `UserDefaults`、`@AppStorage` | `ClipStore`、`AppSettings`、各頁的設定 | `NSPrivacyAccessedAPICategoryUserDefaults` | `CA92.1`（只讀寫 App 自己的資料） |
| 檔案的建立、修改日期 | `ClipStore`、`ClipImporter`、`ClipTrimmer` | `NSPrivacyAccessedAPICategoryFileTimestamp` | `C617.1`（App 自己資料夾裡的檔案） |
| 開機後經過的時間 | `PoseAnalysis` 的 `systemUptime` | `NSPrivacyAccessedAPICategorySystemBootTime` | `35F9.1`（計算 App 裡經過多久） |

另外要寫 `NSPrivacyTracking` = `false`，`NSPrivacyCollectedDataTypes` 和上面的隱私權標示一致。剩餘空間、鍵盤清單這兩種沒有用到（2026-12-28 查過全部的程式）。MediaPipe 有它自己的清單，不用替它寫。

## Mac 與 Apple Vision

iPhone 的 App 預設也會放上 Apple 晶片的 Mac 和 Apple Vision 的商店，除非自己關掉。2.0 版沒有關，所以現在下載得到（Mac 頁面寫著「尚未針對 macOS 驗證」）。它們跑的是和 iPhone、iPad 同一個檔案，不是另外編譯的。

新版從來沒有在這兩種裝置上開過。建議在試過之前先關掉：App Store Connect →「定價與供應狀況」，「採用 Apple 晶片 Mac 上的 iPhone 與 iPad App」和「Apple Vision Pro 上的 iPhone 與 iPad App」兩個區段各取消勾選「供應此 App」。關掉後，那兩種裝置就找不到這個 App 了，所以要由使用者決定。

## 送審前的檢查

1. `Tests/SimHarness/run.sh` 全部通過，再用 Xcode 建置一次（`CLAUDE.md`「測試」）
2. **從 2.0 更新**，確認使用者的資料都在。動到 `ClipStore`、`AppSettings` 或檔案位置之後一定要重做：
   - 用 `git archive 2c5bb5f ReplayCam ReplayCam.xcodeproj` 把 2.0 版解到暫存資料夾，建置成模擬器版（不要在專案資料夾裡切換分支）
   - `xcrun simctl create` 開一台新的模擬器，裝 2.0 版，打開一次；把幾支測試片段放進它的 `Documents/ReplayCamClips/`
   - 在 2.0 版裡標最愛、建資料夾和子資料夾、把片段移進去、改延遲／幀率／鏡頭，記下片段的檢查碼和 `Library/Preferences/com.tiss.ReplayCam.plist`
   - 直接安裝新版（不要先刪掉），打開確認，再比對檔案和 plist
   - 2026-12-28 試了兩次（第二次是加了「外觀」之後），全部相同；選了外觀，plist 只多 `appearance` 一項
   - 真機上可以從 App Store 裝 2.0，再用 TestFlight 更新，這樣連真的錄影片段都試得到
3. 相機、相簿權限按「不允許」時不會當機，畫面會說明到哪裡打開（`CaptureMessages`、`PhotoLibrarySaver`）
4. 隱私權政策、支援網址、回饋表單三個連結都打得開
5. 商店文字裡的數字和 App 一致：13 個點、8 個角度、12 個部位、匯入最長 60 秒

## 上架之後

- 更新 `ROADMAP.md`「各版本」、`CLAUDE.md`「App Store 現況」和這份的「架上現在的樣子」，把上面的 ☐ 清掉
- `v2-refactor` 合併到 `main`，記下上架的是哪一個提交
- 用 iPhone 從 App Store 更新一次，看片段還在不在
