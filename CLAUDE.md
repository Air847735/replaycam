# ReplayCam

iOS 相機 App，以延遲畫面為主畫面，讓使用者可以「看到幾秒前的自己」，隨時回放剛才那幾十秒、選出想要的一段存下來；存下來的片段可以慢動作看、可以做骨架分析（各部位的角度和速度），也可以匯入別處拍的影片來分析。

## 專案結構

```
ReplayCam/
├── ReplayCam.xcodeproj/        # Xcode 專案設定（檔案系統同步群組：檔案放進資料夾就會被編譯，不用改專案檔）
└── ReplayCam/
    ├── App/        入口、首頁
    ├── Capture/    拍攝與延遲錄影（相機、每幀處理、緩衝、立即回放、匯出、拍攝畫面）
    ├── Pose/       骨架分析（偵測、角度計算、骨架影片、分析畫面）
    ├── Library/    片段庫、播放器、另存一段、匯入影片
    ├── Settings/   設定頁、設定值
    ├── Shared/     共用（設計常數、影片頁面的外框、時間軸與播放控制、影片寫入工具、存相簿、分享、格式化）
    ├── Info.plist
    └── Assets.xcassets/        # 圖示與顏色資源（含 tiss_pattern、tiss_logo）

Tests/SimHarness/               # 模擬器測試（不屬於 Xcode target，不影響 App 建置）
THIRD_PARTY_NOTICES.md          # 用到的第三方套件與模型（MediaPipe）：來源、版本、授權
APP_STORE_CHECKLIST.md          # 上架要填的內容（2026-06 寫的，還停在第一版）
APP_STORE_SUBMISSION.md         # 上架流程（2026-06 寫的，還停在第一版）
ROADMAP.md                      # 功能規劃（2026-06 寫的，之後做完的沒有勾）
docs/privacy-policy.html        # 隱私權政策（2026-12-28 改過，還沒放上網站，見「App Store 現況」）
docs/feedback-form/             # 問題回饋的 Google 表單：全部的文字與設定（create-form.js）、標題圖
docs/ReplayCam_重構Prompt.md     # 重構與新功能的規格（資料、步驟、已知問題）；畫面與美術那幾節已被 2026-12-24 的重新設計取代。目前只在本機，未納入 git
```

**引用規則**：`Capture/` 和 `Pose/` 互不引用。兩者都可以引用 `Library/`（片段存在哪、怎麼列出）和 `Shared/`；`Library/` 和 `Shared/` 不能反過來引用 `Capture/` 或 `Pose/`。

片段庫和播放器裡有「骨架分析」的入口，但它們不能引用 `Pose/`，所以分析頁是由 `App/HomeView` 用環境值 `clipAnalysisPage` 交進去的。`HomeView` 裡這一行必須放在最後面（在幾個 `fullScreenCover` 之後），不然從首頁直接開啟的播放器拿不到它。

### 各資料夾的檔案

| 資料夾 | 檔案 | 內容 |
|---|---|---|
| App | `ReplayCamApp` / `RootView` | 入口、根視圖 |
| | `HomeView` / `HomeHero` / `HomeCards` | 首頁（直向、橫向兩種排法）／上方藍色主視覺（跑者的連續動作、「看見 N 秒前的自己」、開始拍攝）／最近的片段、骨架分析卡片 |
| Capture | `CaptureView` | 拍攝頁：直向與橫向的排法、返回、左右翻轉、切換鏡頭、進出回放 |
| | `CapturePictures` / `LivePreviewWindow` | 大畫面（延遲畫面、回放畫面，以及啟動中／倒數／暫停時顯示什麼）／可拖曳縮放的「現在」小視窗 |
| | `CaptureDock` | 畫面下方：時間軸（錄影中或回放中）、「回放」、「儲存剛才 N 秒」與長度選單、「儲存這一段」 |
| | `LiveStrip` / `LiveFilmstrip` | 錄影中的時間軸（影格往左流動、白色的延遲標記）／時間軸上的小圖 |
| | `ReplayPlayer` / `ReplayMath` | 立即回放：播放還在記憶體裡的畫面／回放的規則（純函式） |
| | `CaptureScreenMath` | 拍攝頁的規則（倒數、延遲範圍、「儲存剛才」取哪一段、儲存鍵狀態、小視窗位置）— 純函式 |
| | `CameraManager` | 拍攝頁的資料來源：對外的狀態與操作，把下面三個幫手接起來 + `CameraPicture`（一個會一直更新的畫面） |
| | `CaptureSessionController` | 相機 session：建立、格式與幀率、方向、重新啟動、停止 |
| | `FrameProcessor` / `FrameTiming` | 每一幀的處理（時間戳、緩衝、兩個畫面、時間軸小圖）／其中的時間規則（純函式） |
| | `CaptureEventMonitor` / `CaptureMessages` | 系統通知轉成事件／相機相關的提示文字 |
| | `CaptureFormatPicker` | 相機格式／幀率選擇（≤1080p，不支援時自動降幀率）、這台裝置真的做得到哪些幀率、每種幀率的緩衝與延遲上限 |
| | `FrameBuffer` / `TimestampedFrame` | Thread-safe 滾動緩衝區／幀資料 + `CaptureClock`（統一時間基準） |
| | `ClipSaver` / `VideoExporter` / `ExportTimeline` | 把緩衝的畫面變成片段庫裡的一支片段／寫出 MP4／依真實時間戳排幀 |
| Pose | `PoseAnalysisView` / `PoseAnalysisResultView` | 選片頁（重用片段庫，最上層多一張「匯入影片」卡片）／分析頁 |
| | `PoseAnalysis` / `SkeletonExport` | 一支片段的分析，進行中與完成後的資料／「匯出骨架影片」從寫檔到存進相簿的流程 |
| | `Reading` | 可以看的 20 項（8 個角度、12 個速度）、使用者選了哪幾項（`ReadingChoice`，也是存進設定的格式）、表格因此有哪幾列（純邏輯） |
| | `ReadingPanel` / `ReadingTableLayout` | 影片下方的表格（只列選到的，左右並排、各帶一條小曲線）與單一部位的大圖表／表格與每一列多高、什麼時候用捲的（純函式） |
| | `ReadingCurve` / `ReadingSeries` | 曲線與大圖表的畫法／曲線的資料與刻度（純邏輯） |
| | `ReadingChooser` / `BodyFigure` | 在人形上點部位，選要看什麼：分析頁的 `ReadingChooserSheet`、設定裡的 `UsualReadingsPage`／人形的畫法、各部位在哪裡、手指點到的是哪一個（`BodyLayout`，有測試） |
| | `PoseDetector` / `VideoAnalyzer` | MediaPipe 偵測（含 `PoseLandmarkMap`：模型的 33 個點對應到 App 的 13 個關節）／每秒取樣 10 張做分析（畫面長邊最多 1920） |
| | `pose_landmarker_full.task` | MediaPipe 的骨架模型檔（約 9.4 MB）；放在資料夾裡就會被打包進 App |
| | `PoseModel` / `JointAngles` / `JointSpeeds` | 關節點、骨架連線、每個點屬於哪一側、左右配對 `JointPair`／8 個角度的定義與計算／12 個部位的速度（純函式） |
| | `SkeletonRenderer` / `SkeletonVideoExporter` | 把骨架畫到畫面上（線寬依解析度縮放）／讀原片（整支或其中一段）、寫出骨架影片 + `SkeletonFrameLayout`（畫面轉正、尺寸上限） |
| | `PoseOverlayView` / `TopDownPoseView` | 疊在影片上的骨架，打開某個部位時標出角度或速度／俯視圖（目前沒有地方用到，先保留） |
| Library | `ClipStore` | 片段檔案（`.mp4`、`.mov`、`.m4v`）、最愛、資料夾、占用空間 |
| | `ClipGrouping` | 依日期分組、哪一頁列哪些片段（`ClipScope`）、計算總時長 + `DayTotals`（每天的總時長，片段有變動才重算）— 純邏輯 |
| | `LibraryView` | 片段庫、資料夾內頁、骨架分析選片頁共用的一頁：一排資料夾、全部／未分類／最愛、依日期排的方格、多選 |
| | `ClipCell` / `ClipPicture` | 方格裡的一格（匯入的影片左下角有「匯入」標記）、每天的標題、多選時底部的按鈕／片段的縮圖（做過一次就記在記憶體裡） |
| | `FolderCards` / `MoveToFolderSheet` / `ClipDialogs` | 資料夾卡片與新增、改名、刪除的對話框／移至資料夾／分享、移動、刪除片段共用的對話框 |
| | `ClipImporter` / `ClipImportCard` | 匯入影片的規則（檢查、命名、複製、設定日期；不含畫面）／「匯入影片」卡片、來源選單、系統的照片與檔案挑選器、「匯入中…」 |
| | `PlayerView` / `ClipPlayer` / `ClipVideo` | 播放器畫面／播放一支檔案（位置、速度、選了哪一段、時間軸小圖）／影片畫面本身 |
| | `ReadyFootage` | 邊分析邊播放的規則：分析到哪裡了、什麼時候可以開始播（純函式） |
| | `ClipTrimmer` / `ClipMetadata` | 把選的一段另存成新片段／寫在影片 description 欄位裡的擷取紀錄 |
| Settings | `SettingsView` / `AppSettings` | 設定頁／五個設定值的 key 與預設值（只在這裡定義一次；分析後顯示什麼的預設值在 `ReadingChoice.standard`） |
| | `FeedbackPage` / `Feedback` | 「問題回饋」頁，在 App 裡打開 Google 表單／表單的連結、自動附上的裝置資料 `FeedbackFacts`（不含畫面） |
| | `WebPage` | 在 App 裡打開一個網頁（問題回饋的表單、隱私權政策）；隱私權政策的位址寫在這裡 |
| Shared | `Theme` / `PageStyle` / `RunnerFigure` | 顏色、字、圓角等設計常數／一般頁面的導覽列、卡片外框、中心標誌／程式畫的跑者（首頁與骨架分析卡片用）；手腳的畫法 `Path.addLimb` 和 `BodyFigure` 共用 |
| | `VideoScreen` / `StageCorners` | 所有影片頁面的外框（全黑、安全區、隱藏控制列）+ 直向時影片與按鈕的位置 `TallStage`、`VideoLayer`／按鈕放在影片旁邊還是角落的規則（純函式） |
| | `VideoControls` | 圓形按鈕、寬按鈕、播放鍵與一張一張看、速度切換、拖曳（`onDrag`） |
| | `RangePlayback` / `RangeStrip` / `RangeStripMath` | 「可以播放、可以選一段」的共同介面／像「照片」App 剪影片那樣的時間軸／它的計算（純函式） |
| | `SaveButtonState` / `Saving` | 儲存鍵的狀態與文字／所有存檔都走這裡：失敗時問要不要再試一次，因為離開 App 而失敗的，回來後自己重做；離開 App 時向系統多要一點時間把檔案寫完 |
| | `AppPresence` | App 是不是在畫面上（要讀影片的工作等使用者回來再繼續）、工作期間不讓螢幕自動鎖定（`keepsScreenOn(while:)`） |
| | `ShareSheet` / `PhotoLibrarySaver` | 分享面板（中文「儲存影片」）／存到相簿、詢問相簿權限 |
| | `AssetWriterSupport` | `ResumeOnce`、`AssetWriterWatchdog`、`AssetWriterError`（拍攝匯出與骨架匯出共用） |
| | `UIImage+Video` / `TimeFormat` / `Comparable+Clamped` | 影像縮放與轉 pixel buffer／時間文字／clamp |
| | `OfflineGuard` | 不讓 App 裡的程式庫把資料送到 Google：連到 `googleapis.com` 的請求在 App 內直接失敗 + `RefusedRequest`（另一道在 `Info.plist`） |

## 核心功能

- **延遲畫面**：主畫面顯示 N 秒前的鏡頭畫面（1–30 秒，直接拖時間軸上的白色標記；打開時幾秒在設定頁調整）
- **即時小視窗**：拍攝畫面上的小視窗顯示當下即時畫面，可拖曳、可雙指縮放
- **循環緩衝區**：依幀率保留 35 秒（30fps）／30 秒（60fps）／20 秒（120fps），以 JPEG 壓縮（quality 0.45）儲存在記憶體
- **立即回放**：拍攝畫面下方是最近幾十秒的時間軸。碰一下時間軸（或按「回放」）馬上播放剛才的內容，相機在背後繼續錄；像「照片」App 剪影片那樣拉兩邊的把手選一段，按「儲存這一段」
- **儲存剛才 N 秒**：不進回放，直接存下剛才在延遲畫面上看到的最後 N 秒（長度在按鈕旁的選單選）。兩種儲存都匯出為 H.264 MP4（直向 1080×1920、橫向 1920×1080），存進 App 的片段庫（不是系統相簿）
- **片段庫**：資料夾一排在上面、所有片段依日期排在下面；可只看未分類或最愛、雙指縮放調整欄數、跨日期多選（匯出、移動、最愛、刪除）、長按選單
- **播放器**：和回放一樣的時間軸與按鈕——¼×／½×／1×、一張一張看、只循環播放選的一段、「另存這一段」、匯出分享、直接做骨架分析
- **骨架分析**：8 個關節角度（左右的肘、膝、髖、肩）與 12 個部位的速度（再加左右的腕、踝）。邊分析邊播放：影片以正常速度從頭播，分析跑在前面，時間軸上還沒分析到的部分是暗的。可以點一個部位看大圖表、跳到數字最小或最大的那一刻、只看或只匯出選的一段
- **選擇要看的角度和速度**：分析頁表格右上角的「選擇」，在一個人形上點部位，影片下方就只列選到的。那裡的選擇只管眼前這支影片；按「設為預設」、或到設定頁的「分析後顯示」改，以後每支影片都這樣顯示。沒選過的時候是八個角度
- **匯入影片**：在骨架分析的選片頁，從相簿或檔案選一支影片（`.mov`、`.mp4`、`.m4v`，最長 60 秒），原樣複製進片段庫並直接開始分析；之後和錄製的片段一樣可以播放、標最愛、放資料夾、刪除
- **問題回饋**：設定頁最下面。按「填寫表單」會在 App 裡打開中心的 Google 表單，登入 Google 後寫下發生什麼事或想要什麼功能，也可以上傳截圖或影片。可以附上裝置資料（版本、機型、拍攝設定、片段的數量和占用空間、最近 3 支錄製片段的時間、幀率、張數和畫面大小），會先填在表單裡，送出前看得到、可以刪掉

延遲錄影和骨架分析是分開的兩件事：拍攝時不做即時骨架分析（會拖慢幀率），骨架分析只對存下來的片段或匯入的影片做。

## 導航流程

```
ReplayCamApp → RootView → HomeView
                              ├── CaptureView（拍攝，fullScreenCover）；回放在同一頁裡切換，不是另一頁
                              ├── PlayerView（點最近的片段，fullScreenCover）
                              ├── LibraryView（片段庫）→ LibraryView（資料夾內頁，可再往下）
                              │     └── PlayerView、PoseAnalysisResultView（fullScreenCover）
                              ├── PoseAnalysisView（骨架分析選片；可匯入影片）→ PoseAnalysisResultView（fullScreenCover）
                              └── SettingsView → UsualReadingsPage（分析後顯示的內容）、FeedbackPage（問題回饋）→ Google 表單（fullScreenCover）、隱私權政策（中心網站上的那一頁，fullScreenCover）

PlayerView → PoseAnalysisResultView（fullScreenCover）
PoseAnalysisResultView → ReadingChooserSheet（選擇要看的角度和速度，sheet）
```

## 畫面設計（2026-12-24 重新設計）

整個 App 只有一個想法：**時間是一條橫的軸，右邊是現在，左邊是過去**。首頁的跑者、拍攝頁的時間軸、播放器、角度曲線、設定頁的延遲滑桿都照這個方向。新增畫面時遵守：

- **顏色的意思固定**（都在 `Theme`）：白線＝大畫面現在顯示的那一刻；青綠 `accent`＝最主要的那顆按鈕、以及會被存下來的那一段；紅點＝現在、正在錄。骨架的左側一律藍、右側一律橘
- **兩種頁面**：首頁、片段庫、設定是一般頁面，跟著系統的淺色／深色；有影片的頁面（拍攝、播放器、分析）一律全黑
- **影片頁面都包在 `VideoScreen` 裡**，由它決定橫直向與要留多少邊；不要在各頁自己寫死邊距。點一下畫面＝隱藏或叫回控制列，三頁都一樣。畫面永遠整張顯示、不被控制列蓋住
- **直向的影片頁面用 `TallStage`**：影片從狀態列與動態島的下方開始（人站直填滿畫面時，頭就在動態島的位置，**不要改回從螢幕最上緣開始**）；兩旁的黑邊放得下按鈕時，按鈕放在黑邊上，放不下才放進影片的左右上角。影片上方正中間不放東西。控制列隱藏之後影片才用整個螢幕
- 橫直向看的是頁面自己的寬高，不是螢幕的（iPad 分割畫面、小視窗才會對）
- 可以按的東西不小於 44pt（`Theme.touchSize`）；時間數字用 `Font.timeFigures`（窄體、等寬）
- 刪除一定先問，用 `.alert`
- App 只有繁體中文。專案的 `developmentRegion` 是 `zh-Hant`，日期、分享面板、照片挑選器才會是中文，**不要改回 `en`**

**iOS 26 上踩過的坑，不要改回去：**

- 不用 `confirmationDialog`：它還在出現的動畫中如果又被點到（連點兩下就會），選單會留在畫面上但按鈕不再有作用。選東西用 `Menu`，確認用 `.alert`
- 會一直更新的狀態（播放位置、相機畫面）不要讓整頁去觀察，只給真正顯示它的小元件觀察。`Menu` 打開時，如果外層一直重建，點選會沒有反應。拍攝頁的兩個畫面因此各自是一個 `CameraPicture`；播放器與分析頁把 `ClipPlayer` 放在 `@State`，不是 `@StateObject`
- `VideoScreen` 的邊距是直接問視窗（`WindowInsetsReader`），不是用 SwiftUI 給的：匯入影片之後，分析頁是在系統挑選器還在收起來的時候打開的，這時 SwiftUI 說安全區是 0，關閉鍵會壓在時鐘底下按不到。iPad 上還要避開小視窗左上角的三個視窗按鈕（iPadOS 26），一般的安全區不包含它們
- `Slider` 的上下限改變時，刻度點不會重畫，要用 `.id(上下限)` 讓它重建
- 以後有要打字的頁面時，不用 `List`，用一般的 `ScrollView`：手機橫放時鍵盤上方只剩兩三行，輸入框要跟著縮小，但 `List` 的一列打字時會變回舊的高度，寫的字就跑到鍵盤或標題列後面（現在沒有這種頁面，是問題回饋還在用郵件時遇到的）
- 時間軸上的拖曳都用 `onDrag`，不要直接用 `DragGesture` 的 `onEnded`：來電或離開 App 時系統會把觸控收走，SwiftUI 不會呼叫 `onEnded`，畫面就一直停在「手指還按著」的樣子（回放停住不動）
- 「沒有存成功」的提示由 `Saving` 開一個自己的視窗顯示，不掛在頁面的 `.alert` 上：存檔常常比頁面活得久，頁面關掉時會把提示一起帶走
- 剛進出回放的 0.5 秒內，「返回」與「回放」沒有作用（`CaptureView.isSettled`）：在回放裡連點兩下 ✕，第二下會按到「返回」，離開拍攝頁就丟掉所有累積的畫面

## 拍攝（Capture）

### `CameraManager`（`@MainActor` ObservableObject）

拍攝頁唯一接觸的型別。對外的屬性與方法：

| 屬性 | 說明 |
|------|------|
| `livePicture` / `delayedPicture` | 即時畫面、延遲畫面。各是一個 `CameraPicture`，由顯示它的元件自己觀察 |
| `filmstrip` / `bufferSeconds` | 時間軸上的小圖、時間軸代表幾秒 |
| `replay` / `canReplay` | 進行中的回放（沒有就是 nil）、累積得夠不夠回放 |
| `bufferFrameCount` / `bufferDuration` | 緩衝區目前幀數、涵蓋秒數（每 0.5 秒更新） |
| `isRunning` / `isStalled` | 相機是否啟動、是否暫停中（超過 1 秒沒有畫面；剛啟動時是 3 秒還沒有第一張） |
| `errorMessage` / `interruptionMessage` / `fpsNotice` | 啟動失敗原因、被系統暫停的原因、幀率被降級的提示 |
| `isSaving` / `showSuccess` | 存檔狀態（失敗的提示由 `Saving` 處理） |
| `currentPosition` / `activeFPS` / `maxDelay` | 目前鏡頭（啟動前設定，之後用 `switchCamera()` 換）、實際幀率、可用的最長延遲 |

| 方法 | 說明 |
|------|------|
| `checkPermissions()` | 請求相機授權，成功後啟動相機 |
| `switchCamera()` / `applyFPSSetting(_:)` / `setDelay(_:)` | 切換鏡頭、設定幀率、設定延遲秒數 |
| `startReplay()` / `endReplay()` / `saveReplayRange()` | 打開回放、關閉回放、儲存回放裡選的那一段 |
| `saveJustSeen(seconds:)` | 儲存剛才在延遲畫面上看到的最後 N 秒 |
| `stop()` | 離開拍攝頁時停止相機、移除監聽、清空緩衝 |
| `process(_:)` / `noteDroppedFrame(reason:)` / `handle(_:)` / `startMonitoring()` / `trimBuffer(toLast:)` | 測試用的入口：直接餵幀、餵系統事件，不需要真的相機 |

實際的工作由三個幫手做，`CameraManager` 只負責接線和狀態：

- **`CaptureSessionController`**：擁有 `AVCaptureSession`，所有 session 操作都在它自己的循序佇列上。`start(_:position:requestedFPS:orientation:completion:)` 先停掉舊的再建新的（session 由 `CameraManager` 交進來，這樣啟動之前就已經在聽它的通知）；幀率由 `CaptureFormatPicker` 挑選 ≤1080p 且真的支援該幀率的格式，不支援就降一級。它同時是相機輸出的 delegate，把每一幀交給 `FrameProcessor`。
- **`FrameProcessor`**：每一幀的處理。相機在 `queue` 上送幀進 `process(_:)`；畫面透過 `onLivePicture` / `onDelayedPicture` / `onStripPicture` 在主執行緒送出。`reset()` 會等正在處理的那一幀結束再清空。時間規則寫在 `FrameTiming` / `FrameClock`（純函式，有測試）。
- **`CaptureEventMonitor`**：把六種系統通知（轉向、記憶體警告、相機被暫停／恢復、溫度、執行錯誤）轉成 `CaptureEvent`，由 `CameraManager.handle(_:)` 決定怎麼處理。

**效能與正確性設計（修過的問題，不要改回去）：**
- 畫面更新以「每 N 幀更新一次」計算（延遲畫面 30 次/秒、即時小視窗 15 次/秒）。不要改回時間門檻：門檻若不能整除幀間隔會默默跳幀（舊版設 25fps 實際只有 15fps）
- 延遲畫面直接解碼原尺寸（`decodedForDisplay`），不重畫放大；上一張還在解碼時跳過，不排隊
- 幀時間戳用相機的 PTS（`CaptureClock`，host clock，單調遞增），不是 `Date()`；PTS 和現在差 1 秒以上才退回用收到的時間
- 幀間隔超過 1 秒視為中斷：清空緩衝重新累積；`isStalled` 時畫面顯示「相機暫停中」而不是凍結的舊畫面
- 相機啟動了卻一張畫面都沒送來（例如別的 App 正在用），3 秒後（`FrameTiming.startLimit`）也算暫停；系統已經說了原因的話馬上就算。以前會一直停在倒數
- 相機暫停時，時間軸停在最後一張畫面（`LiveFilmstrip.stoppedAt`），右端寫「暫停時」；已經累積的畫面照樣可以回放、儲存
- `CIContext` 建立一次、重複使用；每 300 幀 flush cache；收到記憶體警告時緩衝只留最近 15 秒
- 時間軸的小圖一條只有 12 張（30fps 時約每 3 秒做一張），錄影時幾乎不增加負擔
- 拍攝頁顯示期間停用自動鎖定（`keepsScreenOn(while:)`）；返回鍵要在安全區內
- 方向感測只登記一次、離開時關掉（`followsOrientation`）：系統會計算登記了幾次，每次重啟相機都登記的話，離開後會一直開著

### 立即回放：`ReplayPlayer`

- 回放播放的是緩衝區裡同一批畫面，沒有先寫成影片檔，所以按下去馬上就播。打開時複製一份「幀的清單」（畫面本身共用、不複製），相機繼續把新的幀寫進緩衝區，關掉回放後延遲畫面直接接上
- 記憶體：回放開著的時候，相機新錄的那些是多出來的；開著超過緩衝長度（約 35 秒）時，最多是平常的兩倍。關掉就放掉
- 回放期間延遲畫面停止產生（`showsDelayedPicture = false`），解碼的力氣全給回放；錄影不受影響
- 時間軸的右端是「打開回放的那一刻」，之後不會再移動。打開時預選剛才在延遲畫面上看到的最後 8 秒；最短可選 1 秒
- 它自己沒有計時器，由畫面每次更新時呼叫 `tick(elapsed:)`。顯示的是時間最接近的那一幀
- 規則分兩處：`ReplayMath`（回放才有的）、`Shared/RangeStripMath`（和播放器共用的：手指抓到哪個把手、最短長度、循環），都有測試

### 「儲存剛才 N 秒」存的是哪一段

`CaptureScreenMath.quickSaveSpan`：使用者在大畫面上**看到的**最後 N 秒，也就是從「現在 − 延遲」往回算。延遲 3 秒、存 10 秒，存的是 13 秒前到 3 秒前。**不要改回「現在往回算 N 秒」**：那樣會少掉畫面上剛看到的開頭、多出還沒看到的結尾。緩衝還不夠長時，整段往現在的方向移。時間軸下緣的青綠線畫的就是這一段。

這裡的「現在」是最新一張畫面的時間（`FrameBuffer.newestTimestamp`），不是時鐘：相機暫停時時鐘照走，用時鐘算會存到空的或太短的一段。

### `FrameBuffer`
- `NSLock` 保護內部陣列，可安全從任意 thread 讀寫
- `configure(maxDuration:fps:)`、`append(_:)`（加幀並清除過期資料）、`findFrame(nearTimestamp:tolerance:)`、`frames(since:until:)`、`oldestTimestamp`、`newestTimestamp`、`trimToLastSeconds(_:)`、`clear()`
- `duration` 是「最新一張 − 最舊一張」，不是到現在為止

### 存檔：`Saving` → `ClipSaver` → `VideoExporter`
- `Saving.run(_:work:)`：三種存檔（剛才的片段、播放器的一段、骨架影片）和分享面板的「儲存影片」都經過它。頁面關掉、離開 App 都會做完；回傳有沒有存成
  - 失敗時問「再試一次／不存了」，不管當時在哪一頁都看得到。再試一次存的是**同一段**。**不要改回「請再按一次儲存」**：拍攝頁的畫面一直在往前走，再按一次存到的是另一段
  - App 不在畫面上時系統會收走影片編碼器，寫到一半的檔案會失敗。這種失敗不打擾使用者，等他回來自己再做一次
- `ClipSaver.writeClip(frames:fps:intrinsics:)`：匯出、搬進片段庫；失敗時不留殘檔
- `VideoExporter.export(frames:fps:intrinsics:)`：匯出 MP4（固定幀率，5Mbps H.264）至暫存目錄
- 每幀的播放時間來自真實擷取時間（`ExportTimeline`）：相機掉幀時補上前一張，影片長度永遠等於實際錄製長度。**不要改回「第 N 幀 × 1/fps」**，那會讓掉幀的影片變短變快
- `requestMediaDataWhenReady` 必須用**循序佇列**；用 `.global()` 並行佇列會偶發當機（兩個回呼同時 append）
- 寫入器中途失敗會丟出錯誤而不是永遠等待（`ResumeOnce` + `AssetWriterWatchdog`）；失敗時刪除殘檔
- `ClipMetadata`：把擷取狀況寫進影片的 description 欄位，例如 `ReplayCam v1 fps=30 source=92 output=121 held=29 capture=1080x1920 size=1080x1920`（`held` = 補幀數）。MP4 只保留少數標準欄位，自訂 key 會被丟棄
- 檔名 `replay_{Unix 秒}.mp4`，完成後搬到 `Documents/ReplayCamClips/`；同一秒存兩次時第二支加 `_2`（`ClipStore.moveIntoLibrary`）

## 片段庫（Library）

### `ClipStore`（`@MainActor` ObservableObject, singleton）
- 管理 `Documents/ReplayCamClips/` 目錄下的 `.mp4`、`.mov`、`.m4v` 檔案（副檔名不分大小寫；App 自己錄的是 `.mp4`，另外兩種來自匯入）；`clips` 依建立日期降序
- 最愛 `favoriteIDs`、資料夾 `folders`、片段所在資料夾 `clipFolderMap`，都持久化到 `UserDefaults`
- `refresh()`、`delete(_:)`、`toggleFavorite(_:)` / `setFavorite(_:for:)`、`createFolder` / `renameFolder` / `deleteFolder`、`assignClips(_:to:)`、`add(_:nextTo:)`（另存的片段放進原片的資料夾）、`bytesUsed(in:)`
- `moveIntoLibrary(_:directory:name:)`：把寫好的檔案一步搬進片段庫，名字被用掉時自己加 `_2`、`_3`。存檔、匯入、另存一段都走這裡

**使用者資料要相容，不能改**：Bundle ID、`Documents/ReplayCamClips/`、UserDefaults 的 key（`favoriteClipIDs`、`clipFolders`、`clipFolderMap`、`defaultDelay`、`recordingFPS`、`defaultCamera`、`quickSaveSeconds`、`shownReadings`）。改了，使用者更新後片段和設定會不見。`shownReadings` 的內容是像 `angle.knee.left,speed.wrist.right` 的文字，來自 `Measure` 與 `JointPair` 的 raw value，所以這兩個型別的 case 不能改名（有測試）。

### `LibraryView`：一頁三用

片段庫、資料夾內頁（給 `folder`）、骨架分析的選片頁（給 `onSelectClip`、`onImportedClip`）是同一個畫面。資料夾最多往下 5 層。刪除資料夾時裡面的影片不會刪，會回到「未分類」。

多選的時候可以換篩選（全部／未分類／最愛）。標題的數量、「全選」和下面的按鈕都只算畫面上看得到的；看不到的仍然記著，換回來還是勾著的。

### 匯入影片：`ClipImporter` → `ClipImportCard`

讓使用者把別處拍的影片（手機相機、其他攝影機、別人傳來的）放進片段庫做骨架分析。入口只在骨架分析選片頁的最上層；片段庫與資料夾內頁都沒有。影片全程在手機上處理。

- `ClipImporter.importVideo(from:into:now:)`：檢查 → 複製 → 把檔案日期設成現在（所以剛匯入的會出現在「今天」）。不含畫面，有測試
  - 只收系統能播放、有影像軌、副檔名是 `.mp4`／`.mov`／`.m4v` 的影片，其他一律回「這個影片格式無法讀取」
  - 長度上限 `maxDurationSeconds`（60 秒）。先四捨五入到整秒再比，和「照片」App 顯示的長度一致，剪到 1:00 的影片不會因為多了幾幀被擋
  - 檔案原樣複製，不轉檔；原檔不修改、不刪除；失敗時片段目錄與暫存目錄都不留檔案
  - 先複製到暫存位置（`stagingDirectory`，App 暫存資料夾裡的 `ImportInProgress/`），複製完、日期設好之後才一步搬進片段庫。**不要改回直接複製到片段庫**：從隨身碟或網路磁碟複製要花時間，App 在這中間被關掉的話，片段庫會多出一支只有一半、打不開的片段。上一次被中斷留下的半個檔案，下次匯入開始時清掉（同一時間只會有一個匯入在跑）
  - 檔名 `import_{Unix 秒}.{副檔名小寫}`，同名時加 `_2`、`_3`（由「搬進片段庫」那一步自己判斷名字有沒有被用掉，不會蓋到別的檔案）。**檔名以 `import_` 開頭是「這支是匯入的」唯一的記號**（`SavedClip.isImported`），沒有另外存任何設定值，不要改這個前綴
- `ClipImportCard`：卡片、來源選單、兩個系統挑選器、失敗提示。匯入期間所在的頁面蓋上 `ImportingOverlay`（「匯入中…」），底下不能操作、返回鍵隱藏
  - 來源選單是下拉選單（`Menu`），不是確認選單（`confirmationDialog`），原因見「畫面設計」
  - 從相簿選：系統的照片挑選器（`PhotosPicker`）。它在 App 之外執行，**不需要、也不要去請求相簿讀取權限**。挑選器交出來的檔案只保證在交接的那個回呼裡存在，所以整個匯入是在回呼裡做完的（`PhotoImportOutcome`）
  - 從檔案選：`fileImporter`。回傳的位置要先 `startAccessingSecurityScopedResource()` 才讀得到，讀完要釋放
- 匯入成功後呼叫 `ClipStore.refresh()`，並把新片段交給 `onImported`（骨架選片頁用它直接開啟分析）

### 每天的總時長：`DayTotals`

清單上每一天的「N 個片段 · 總時長」。總時長要讀每個檔案才知道，所以算過就記住，並且記下是用哪些片段算的；這一天的片段有任何變動（新存、匯入、刪除、移進或移出資料夾、在「全部／未分類／最愛」之間切換）就重算。**不要改回「以日期為 key、算過就不再算」**：那樣片段數會更新、總時長卻停在舊的數字，要重開 App 才會對。

### 播放器：`ClipPlayer` + `RangeStrip`

- `ClipPlayer` 播放一支檔案，一直在選的那一段裡循環（沒選就是整支）；`PlayerView` 是畫面。分析頁用的是同一個 `ClipPlayer`
- 它和拍攝頁的 `ReplayPlayer` 都實作 `RangePlayback`，所以共用同一條時間軸（`RangeStrip`）和同一排按鈕（`PlaybackControls`），操作起來一模一樣。要改手感，改 `RangeStripMath` 一個地方就好
- 找畫面一次只做一個，手指拖得比找畫面快時跳過中間的（`show(_:)`），不排隊
- 一張一張看是從畫面上真正顯示的那一張算起（`shownTime`），不是從 `position`：播放中 `position` 每 1/60 秒才更新一次，120fps 的影片會差一兩張，按了往後反而可能退一張
- 拔掉耳機時系統會自己停住有聲音的影片；`ClipPlayer` 聽這個通知，按鈕才會跟著變成「播放」
- `start()` 開始載入，讀好就播；`stop()` 之後就算再呼叫 `play()`、或分析這時候才做完，也不會播放。頁面消失時一定要 `stop()`
- `ready`（`ReadyFootage`）只有分析頁會給：已經分析到哪裡。還不能播的時候 `isWaiting` 是 true，播放鍵變成轉圈，可以播了就自己接著播；分析完成後是 nil，和一般播放一樣
- 離開 App 再回來，系統會把影片停住，`resumeAfterInterruption()` 讓它接著播
- 匯出用 `ShareSheet`（`UIActivityViewController`），排除「拷貝」，以中文「儲存影片」取代系統 Save Video

### 另存一段：`ClipTrimmer`

- 播放器裡拉了把手之後會出現「另存這一段」。原片不動；新片段放在原片旁邊（同一天、時間晚一秒、同一個資料夾），原片是匯入的，新的也算匯入的
- 影片會用最高品質重新壓縮一次。**不要改成直接剪檔（passthrough）**：直接剪只能從關鍵畫面開始，前面多出來的畫面會藏在檔案裡，之後在別的地方又冒出來
- 和匯入一樣，先寫在暫存位置，寫完才搬進片段庫

## 骨架分析（Pose）

- `VideoAnalyzer`：每秒取樣 10 張，平均分布在整支影片上，交給 `PoseDetector`。畫面長邊最多 1920 像素（`maxPictureSide`）：4K 影片先縮小再分析；關節位置是比例值，不受影響
- `PoseDetector`：MediaPipe Pose Landmarker（模型檔 `pose_landmarker_full.task`）。一次分析一張畫面（image 模式：每張獨立，不做追蹤、不做平滑），只取畫面裡最明顯的一個人，用 CPU 執行。同一個 `PoseDetector` 一次只能在一個執行緒上用
- `PoseLandmarkMap`：把模型的 33 個點對應到 App 用的 13 個關節（鼻、左右的肩、肘、腕、髖、膝、踝；眼睛與耳朵不使用）。信心值取模型的 visibility 與 presence 兩者中較低的；0.1 以下當作沒找到
- 3D 位置（`Keypoint.worldPos`）：單位公尺，x 向畫面右、y 向上、z 朝鏡頭（越大越近），原點在兩髖中間。MediaPipe 原本是 y 向下、z 越小越近，在 `PoseLandmarkMap.worldPosition` 轉過來。**不要改方向**：畫面上的骨架靠 z 判斷遠近（近的畫得粗、實）
- `JointAngles`：8 個角度（左右的肘、膝、髖、肩），三個點的信心值都高於 0.3 才算有效；有 3D 位置就用 3D 算，沒有才用 2D
- `JointSpeeds`：某個部位在畫面上移動得多快，單位公尺／秒
  - 一個像素是幾公尺，由「3D 骨架的大小（公尺）」和「身體在畫面上的大小」相比得到。模型把每個人都當成一般身高，身高差很多的人會照比例偏掉。鏡頭要固定不動；正對著鏡頭前進、後退的那一部分不算
  - 用這一張加前後各兩張，找一條最貼近的平滑曲線，取它在這一刻的斜率。這一張和前後各一張都要辨識得到這個部位才給數字。所以分析進行中，速度會比角度晚兩張出現
  - 取畫面時指定要「剛好那一刻」的那一張（`requestedTimeTolerance… = .zero`），並且用畫面真正的時間計算（`FrameAnalysis.pictureTime`）。**不要改回 ±0.05 秒**：那樣 iOS 會給範圍內的任何一張，間隔忽長忽短，速度忽高忽低，骨架也會比人快一點或慢一點。代價很小：模擬器裡每張 1080p 畫面多 0.2–4 毫秒（30–120fps）
  - 準不準（2026-12-24，用知道真正速度的動畫人形量的）：等速移動的人少算 7%；跑步的人，手腕與手肘的最高速度抓得到約八成，膝蓋八到九成，腳踝六到八成；單看某一瞬間，誤差約 20–30%。所以畫面上寫明適合比較左右、找最快的瞬間，不是測速儀
  - **沒有加速度，不要加**：同一批影片量出來，加速度的誤差是 55–60%。它是由速度的變化再算一次，誤差會放大。就算改成每秒分析 30 張，加速度還是差 37–56%，最高值還常常被誇大（最多約兩倍）
  - 從側面拍時，模型偶爾會把某一張畫面的左右腳（或左右手）認反，看起來像腳在 0.1 秒內跳到前面又跳回來。算速度時，五張裡如果「把其中一張左右對調」會讓動作平順非常多，就用對調過的算（`mixedUpPicture`）。**一次最多只對調一張**：試過允許多張，快跑時會把本來對的腳對調掉。只影響速度；畫面上的骨架顏色與角度還是照模型給的
- 選擇要看什麼：`ReadingChoice`。表格只列選到的部位，只選了一側就不留另一側的欄位，都不選時只剩一行、影片變大
  - 高度在 `ReadingTableLayout`：四列以內就佔四列的高度（每列最多放大到 1.5 倍），更多列最多佔畫面約三分之一，放不下用捲的。用捲的時候，最下面那一列一定只露出一半，才看得出下面還有
  - `ReadingChooser` 的人形，左邊就是左側，和表格一樣（沒有畫臉，可以當成從背後看）。手指點到的是「離得最近的部位」，名稱也算（`BodyLayout.joint(at:among:)`）。**不要改回每個部位各放一個按鈕**：小手機上、或手機橫放時，部位之間比手指還近，按鈕的範圍會互相蓋住，按手腕會選到髖部。人形的手臂要張開，名稱才不會壓到別的圓圈
  - 人形下方的文字永遠一樣高，**選的時候人形不能上下移動**，否則連續點選時會點錯
- 模型在第一次分析時才載入（在 `VideoAnalyzer` 這個 actor 裡，不佔主執行緒）。找不到模型檔或載入失敗時不當機，結果是每一張都「未辨識到」
- 邊分析邊播放：打開分析頁，影片就以正常速度從頭播，分析跑在前面。規則在 `ReadyFootage`：用目前的分析速度算（多留兩成），「能一口氣播到底」才開始播；分析比播放快的手機幾乎馬上開始，慢的手機先在第一張等一下。萬一還是追上了，就停在原地等，不會播到沒有骨架的地方
  - **不要改回「把正在分析的每一張放到大畫面上」**：分析比播放快，看起來就像整支影片先被快轉一次（使用者反映過兩次，加說明文字也沒有用）
  - **也不要改回「分析完才開始播」**：試過，使用者要的是邊分析邊播放
- 分析頁在分析中被關掉時：`VideoAnalyzer.analyze` 每張畫面前都會檢查工作是否已取消，取消就馬上停；頁面消失時（`onDisappear`）停掉播放器，之後就算分析剛好做完也不會再播。**不要拿掉這兩個檢查**：少了它們，分析會在背景跑完（60 秒的影片是 600 張），看不見的播放器也會繼續播，匯入的影片還會有聲音
- App 不在畫面上時（鎖上手機、切到別的 App），系統不讓它讀影片。讀不到的那一張會等使用者回來再讀一次（`waitIfAway`），不會跳過；分析與匯出期間螢幕也不會自動鎖定。**不要改回讀不到就跳過**：那樣剩下的畫面會在一瞬間全部跳過，結果只有前半段有骨架
- 某一刻的前後 0.2 秒內沒有分析過的畫面，就不畫骨架、不顯示角度（`nearest(to:)`），不會把別的時刻的骨架留在畫面上
- `SkeletonVideoExporter` + `SkeletonRenderer`：輸出含骨架的影片（H.264 約 8 Mbps，不含聲音，檔名 `skeleton_{Unix 秒}.mp4`），整支或只有選的那一段（`stretch`），存到相簿；存完後暫存資料夾裡的那一份會刪掉。流程在 `SkeletonExport`，頁面關掉也會做完。相簿權限在寫檔之前就問，不是寫完才問
- **外來的影片**（匯入的影片不像 App 自己錄的那樣固定是 1080p、沒有旋轉標記、一般色彩），骨架影片匯出時：
  - `SkeletonFrameLayout`：輸出尺寸是影片「播放時看到的」尺寸（套用旋轉標記之後），長邊超過 1920 就等比例縮小，寬高取偶數。手機直拍的影片在檔案裡是橫的畫面加一個旋轉標記，匯出時每一張都轉正（90°、180°、270° 都有測試）
  - 檔案裡存的畫面不一定就是播放時看到的畫面。舊式攝影機與廣播格式的像素不是正方形（存 720×480、播放時是 853×480），有的外圍還有一圈不顯示的邊。匯出時每一張都先問這張畫面「實際顯示的是哪一塊」（`CVImageBufferGetCleanRect`），把那一塊裁出來、拉成播放時的形狀，再轉正與縮放（`frameTransform(forFrameShowing:)`）。一般的影片（正方形像素、整張都顯示，包含 App 自己錄的）這一步什麼都不做。**不要改回直接用整張存的畫面**：那樣畫面會被壓窄、旁邊多一條黑邊或多出不該有的邊，骨架也對不到人身上
  - 線寬與關節點大小依短邊比例縮放（短邊 1080 時是 4 與 5 像素，最多縮到四分之一），不同解析度看起來一樣粗
  - 色彩：重畫過的畫面一律是一般色彩。HDR（iPhone 相機預設錄的就是）或廣色域的影片，每一張都重畫，輸出是一般色彩。只有「一般色彩（標示 BT.709 或沒有標示）而且不需要轉正、縮放」的影片——也就是 App 自己錄的片段——才把沒有骨架的畫面原樣寫出去（`hasPlainColours`）。**不要讓 HDR 影片走原樣寫出的路**：兩種畫面混在同一支影片裡會忽亮忽暗
- 左右分色（左藍、右橘、中間黃）只定義在 `Theme`，哪個點屬於哪一側在 `PoseModel`；畫面、角度表、匯出影片共用

## 問題回饋（Settings）

用 Google 表單「ReplayCam 問題回饋」，2026-12-28 發布。在那之前是寄郵件，郵件版沒有上架過。

- 表單的連結和「裝置資料」那一題的編號寫在 `Feedback` 最上面。**已經裝出去的版本會一直用同一個連結**，所以在 Google 上改表單時：
  - 表單不要刪除，也不要取消發布
  - 題目的文字可以改，**「裝置資料」那一題不要刪掉重做**：重做會換編號，資料就填不進去，而且不會有任何錯誤
  - 不要打開「僅限回覆 1 次」（每個人就只能填一次），作答者不要改成「僅限國家運動科學中心」
  - 「收集電子郵件地址」也不要打開：隱私權政策寫的是「僅登入 Google 帳戶時，表單不會記錄您的身分」，打開就不對了
  - 改完從 App 打開一次：登入之後，裝置資料有自動填好，就是對的
- 「截圖或影片」那一題（檔案上傳，非必填）是 2026-12-28 加的。**表單裡只要有這種題目，Google 就規定每個人都要先登入才打得開**，不上傳的人也一樣。這是知道代價之後的決定；要回到不用登入，只能把這一題拿掉
  - 檔案放在表單擁有者的 Google 雲端硬碟，在「ReplayCam 問題回饋 (File responses)」資料夾裡，占用那個帳號的空間。資料夾的權限和表單是分開的：中心裡拿到資料夾連結的人都能檢視（2026-12-28 決定維持這樣）。一次最多 5 個、每個 100 MB，全部加起來 10 GB。**到了 10 GB，整份表單就不再收任何回覆**，要到表單的「設定」→「回覆」調高
  - 上傳檔案的人，他 Google 帳戶的名稱、Email 和相片會一起被記下來（表單最上面 Google 自己寫的）；只登入、沒有上傳的不會
  - 要刪除一筆回饋時，表單的回覆和雲端硬碟裡的檔案兩邊都要看：刪掉回覆時檔案會不會一起刪，Google 沒有寫
  - 表單裡選不到 App 片段庫裡的影片，要先在播放器按分享、存到相簿。按鈕下面的說明有寫
- 全部的文字與設定都在 `docs/feedback-form/create-form.js`，在 Google 上改了什麼，那裡也跟著改。要重做一份表單的步驟也寫在裡面
- 表單和 App 裡一律稱「您」。題目下面不放說明文字（原本每一題都有，太囉嗦，2026-12-28 拿掉了），標題自己要看得懂
- 表單放在開發者的中心帳號裡。換人維護時，把擁有權轉給同事或把他加成編輯者，連結不會變。「共用」裡的「編輯者檢視權限」是「限制」，只有擁有者和加進來的人打得開編輯頁和回覆（2026-12-28 改的，原本中心裡拿到編輯連結的人都能檢視）；「作答者檢視權限」是另一個設定，要維持「知道連結的任何人」。有新回覆時的 Email 通知在表單的「回覆」→「⋮」，每個編輯者各自開，寄到自己的信箱（2026-12-28 開發者的已經打開，也收到過信）
- 表單用系統的 Safari 元件（`SFSafariViewController`，在 `WebPage` 裡）打開。它和 Safari 的登入是分開的，所以每個人第一次都要在這裡登入一次。網頁是系統載入的，不經過 App：App 看不到使用者寫了什麼，**App 自己仍然不連網**（2026-12-28 在模擬器看網路紀錄：打開、填寫、送出的過程中，App 的程序沒有任何連線），擋 Google 的那兩道也不會影響它
- 裝置資料是放在連結裡帶過去的，所以**表單一打開，資料就已經傳到 Google 了**，不是按「提交」才傳。按鈕下面那段說明寫的就是這件事，不要改成「送出後才會傳」。沒登入的人會先被帶到登入頁，資料也跟著帶過去，登入後要回去的網址裡一字不差（2026-12-28 用最長的一份資料確認過）
- 自動附上的資料可以整個關掉，也可以在表單裡刪掉。裡面沒有影片內容，也沒有片段和資料夾的名稱（有測試）。附了什麼，頁面上那段說明和隱私權政策就要寫什麼，增減時三邊一起改。補幀數來自 `ClipMetadata`，「錄出來的影片幀數不正常」這類問題就靠它判斷
- 連結裡的文字是自己編碼的，只留英文字母、數字和 `-._~`。**不要改用 `.urlQueryAllowed`**：`&` 會把資料從中間切斷，`+` 會變成空白
- 不用 `sheet`，用 `fullScreenCover`：`sheet` 不小心往下拉就關掉，寫到一半的內容會不見
- 表單裡的 Email（選填）和上傳時記下的 Google 帳戶資料，只能用來處理那一次的回饋（回覆、請對方補資料），不要拿去做別的事。回覆不用處理完就刪，但有人寫信來要求刪除時要真的刪，用不到的舊回覆也要偶爾清掉；這幾點都是隱私權政策裡對使用者的承諾。要求刪除的信是寄到中心的 service@tiss.org.tw，收那個信箱的同事要知道轉給誰
- App Store 審查指南 1.5 要求 App 裡和支援網址上都要有容易聯絡到開發者的方式。App 裡的就是這份表單

## 第三方套件：MediaPipe

骨架模型在 2026-12-22 由 Apple Vision 換成 MediaPipe。這是 App 唯一的第三方套件。

- Swift Package `https://github.com/google-ai-edge/mediapipe`，固定在 `1.5.0`（專案裡設的是 `exactVersion`），用到的產品是 `MediaPipeTasksVision`。這個套件發版很頻繁、常有不相容的改動，要升版時先跑完整測試
- 內容是 Google 編譯好的 5 個框架（真機版合計約 28 MB），只有 arm64 的版本（真機、模擬器、macOS），沒有 Intel Mac 的模擬器版，也沒有 visionOS 版。第一次開啟專案時 Xcode 會自動下載（套件本體約 1 GB）
- **分析完全在手機上做，影片和分析的結果都不會送到網路上。** 但 Google 編譯好的 MediaPipe 內建「使用統計回報」：每做一次分析，它會想把 App 的識別碼與版本、iOS 版本、做的是哪一種分析、處理了幾張與花多久，送到 `https://play.googleapis.com/log`（不含影片或畫面；不擋的話實測每次在網路上送出約 2 KB，其中回報本身約 210 位元組）。實測是在分析結束、放掉模型的時候送；一次分析超過 60 秒的話，在第 60 秒先送一次。公開的 API 沒有關閉的選項：MediaPipe 的公開原始碼裡這個回報是空的（`tasks_dummy_logger.h`），只有 Google 編譯的版本才會真的送。App 本身沒有任何網路功能（問題回饋的表單和隱私權政策是使用者按了才由系統打開的網頁），所以用兩道把它擋在手機裡：
  - 第一道 `Shared/OfflineGuard`：連到 `googleapis.com`（含底下所有主機）的請求在 App 內直接失敗，結果和手機沒有網路時一樣（錯誤 -1009），不查網址、不開連線。App 一啟動就裝上（`ReplayCamApp`），`PoseDetector` 載入模型之前再確認一次（測試程式不經過 App 的入口）。做法是把系統「發出連線設定」的兩個方法（一般的、暫時性的）各包一層，讓每一個連線設定第一個問的都是 `RefusedRequest`。MediaPipe 用的是它自己建立的暫時性連線，不這樣攔不到
  - 第二道 `Info.plist` 的 `NSAppTransportSecurity` → `NSPinnedDomains`：規定 `googleapis.com` 的憑證指紋必須「全部是 0」，沒有任何憑證會符合，所以就算有請求繞過第一道，系統也會在送出任何資料之前中止連線（錯誤 -1200）。只靠這一道的話，手機還是會先和 Google 的主機握手（對方知道有裝置連上來，但收不到任何內容），所以才需要第一道
  - **兩道都不要拿掉。** 實測（模擬器，2026-12-24，看系統的網路紀錄）：兩道都在時，分析期間 App 沒有建立任何連線，MediaPipe 的請求 1 毫秒內就失敗；只有第二道時，連線在驗證憑證時被中止，送出 0 位元組；都沒有時，每次分析送出約 2 KB
  - 被擋下來不影響分析（2026-12-24 實測）：每次分析它只試一次，失敗就算了——不重試、不累積（每次要送的大小都一樣）、不印錯誤。同一個模型連續分析 150 秒（一萬三千多張）只試了 1 次；連續做 60 次分析試了 60 次；兩種情況記憶體用量都持平，每一張都照常辨識
  - MediaPipe 自己的隱私權清單（打包進 App 之後是 `MediaPipeTasks_MediaPipeTasksLinker.bundle/PrivacyInfo.xcprivacy`）仍然寫著它收集「效能資料」與「其他診斷資料」（用途為分析、不連結身分、不用於追蹤），Xcode 產生的隱私權報告也會照這個列出來。實際上資料送不出去；上架時 App Store 的隱私權標示要怎麼填，由負責上架的人決定
  - Google 對這件事的說法（2026-12-24 查的）：
    - [MediaPipe Tasks Privacy Notice](https://developers.google.com/edge/mediapipe/solutions/privacy)（2026-06-05 版）與 [MediaPipe APIs Terms of Service](https://developers.google.com/edge/mediapipe/legal/tos)（2026-04-07 版）都寫：輸入的影像不會送到 Google，但程式庫會送出效能與使用情形的統計；有送的話，App 的開發者要依當地法律負責取得使用者的同意。兩份都沒有提供關閉的方法，也沒有禁止阻擋的條文
    - MediaPipe 的維護者在官方的問題討論（[google-ai-edge/mediapipe#6291](https://github.com/google-ai-edge/mediapipe/issues/6291)，2026-07-06 的回覆）說：不會提供關閉的開關；不想送的話，可以自己從原始碼編譯，或擋掉那個主機。App 用的是後者
    - 上面那份條款另外引用 Google 的[通用 API 條款](https://developers.google.com/terms)，其中 3a 有一句「不得干擾 Google 對 API 使用情形的監測」。它沒有提到程式庫的使用統計，適不適用於這裡，條文本身沒有答案。對這一點有疑慮時，改成自己從原始碼編譯 MediaPipe（公開原始碼裡沒有回報功能），就不存在「擋」這件事
    - 條款也寫程式庫「可能不定期連回 Google 取得修正、新模型、硬體相容資訊」。1.5.0 打包進 App 的五個框架裡，只找得到 `https://play.googleapis.com/log` 這一個連線位址，實測也只有這一種連線
  - **升級 MediaPipe 時要重新確認**：新版可能換主機或換送法。測試裡有一項是「實際執行 MediaPipe，它要送的回報有被攔到」，攔不到就會失敗；另外照「測試」一節最後的方法，重新看一次系統的網路紀錄
- 來源、版本、授權記在 `THIRD_PARTY_NOTICES.md`；換模型檔或升版時要一起更新

## 併發（Swift concurrency）

App target 的設定是「所有型別預設在主執行緒」（`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`），測試腳本則用一般的 `swiftc` 編譯同一份原始碼。為了讓兩邊意思一樣：

- 會在背景執行緒使用的型別（緩衝、每幀處理、匯出、骨架模型與計算、純規則）都明確標 `nonisolated`
- 畫面與 `ObservableObject` 維持預設（主執行緒）
- 新增「不碰畫面」的型別時記得標 `nonisolated`，否則 App 建置會出現 main actor 警告
- **光標 `nonisolated` 不會讓 `async` 函式離開主執行緒**：App target 開了 `SWIFT_APPROACHABLE_CONCURRENCY`，這種函式在呼叫它的執行緒上跑，從頁面呼叫就是主執行緒。真的有事要做的（讀寫檔案、準備影片、問相機規格）要再標 `@concurrent`，例如 `ClipSaver.writeClip`、`ClipTrimmer.save`、`SkeletonVideoExporter.export`、`ClipStore.bytesUsed`。測試腳本沒有開這個設定，測試抓不到漏標的

## 測試

模擬器沒有相機，`Tests/SimHarness/` 把 App 的原始碼與測試一起編譯，在模擬器內執行。目前 709 項檢查，分成六組同時跑（各有自己的資料夾，互不影響），編譯完大約半分鐘：

```bash
xcrun simctl boot "iPhone 17 Pro"
Tests/SimHarness/run.sh        # 加 -v 顯示每一項
```

同時開著好幾台模擬器時，用的是清單上第一台 iPhone，整次測試都在那一台；要換別台，前面加 `SIM_DEVICE="名稱或編號"`。測試途中那一台不能關機，否則每一組都會變成「沒有跑完」。

- 純邏輯：匯出時間軸、格式選擇與各幀率的上限、緩衝、日期分組、每天的總時長、拍攝頁規則、按鈕與小視窗的位置、每幀時間規則、相機文字與方向、時間軸（抓把手、最短長度、循環）、回放規則、邊分析邊播放的規則（分析快、慢、中途變慢）、角度計算、速度計算（已知速度的動作、來回擺動的最高速度、左右認反、辨識不到、時間間隔不一）、曲線資料與刻度、選擇要看的內容與它存進設定的文字、表格的高度、在人形上點部位（最小的 iPhone 橫放到 iPad）、骨架影片的尺寸與色彩規則
- 餵合成畫面：每幀處理、延遲播放流程（緩衝 → 延遲畫面 → 回放 → 選一段存檔 → 中斷 → 中斷時存檔 → 恢復）、匯出、存檔流程（含失敗後再試一次、離開 App 造成的失敗自己重做）、骨架影片匯出（整支與一段）
- 回放與播放器：播放、速度、一張一張看（含 120fps、剛按下暫停時）、拉把手、循環、連續拖曳時不排隊、拔掉耳機、關掉之後不再播放、跟在分析後面播（等、開始、追上時停下來、接著播）；另存一段的長度、內容、日期、檔名、失敗時不留檔
- 匯入：測試程式自己寫出測試影片再匯入——檔名與日期、超過長度、不是影片、同一秒匯入兩次、複製到一半時片段庫還看不到這支影片、複製失敗或片段庫寫不進去時不留檔、上次中斷留下的檔案會清掉、片段庫列得出 `.mov`
- 骨架模型：對照表（純邏輯）；用真的模型邊分析邊播放（正常速度、只播一次、播到哪裡都有骨架）；實際執行 MediaPipe 模型，畫面裡的人是程式畫的人形（不是照片）— 關節位置、左右、3D 方向、角度、整支影片的分析、分析到一半取消、分析到一半離開 App、骨架影片；外來的影片（旋轉標記 90°／180°／270°、比上限大、比較小、HDR、像素不是正方形、外圍有不顯示的邊）。骨架影片的畫面是整張和「播放原片時看到的畫面」比對的（60×60 個點，只允許骨架本身那一點點不同），另外確認骨架中間露出的是那個人的上衣；光看關節白點在不在不算數，因為白點是照分析出來的位置畫的，底下的畫面歪了它也還在
- 問題回饋：表單連結與題目編號的格式、連結的編碼（`&`、`+`、`%`、中文、換行還原後一字不差）、不附資料時連結裡什麼都沒帶、整份資料放進連結不會太長、裝置資料看得出哪一支掉了幀而且沒有檔名。測試不會連到 Google，表單本身有沒有被改壞要自己打開看
- 不連網：哪些主機要擋（純邏輯）；實際執行 MediaPipe，確認它要送給 Google 的回報被攔下來、分析照常；三種連線（暫時性的、一般的、共用的）連到回報主機都馬上失敗；其他主機與讀檔案的請求不受影響
- 系統事件：實際發出通知，確認事件與處理結果

`run.sh` 的 `APP_NAMES` 列出要一起編譯的 App 原始檔（只寫檔名，會自動在 `ReplayCam/` 底下找），新增需要測試的檔案時要加進去；新的測試要加進 `Main.swift` 的其中一組。測試含時間相關檢查，需在電腦醒著、負載不高時執行。「送幀穩定時幾乎沒有補幀」這一項在電腦忙、送幀不穩時會略過（會印出「略過」，總數少一項），不是失敗。

測試不會經過 App 的畫面，也不會套用 App target 的併發設定，所以改完除了跑測試，一定要再用 Xcode 建置一次 App。

測試要連結 MediaPipe。`run.sh` 會到 Xcode 的 DerivedData 裡找這個專案已經準備好的套件；找不到時自動執行一次 `xcodebuild -resolvePackageDependencies`（只有第一次，需要網路）。模型檔會先複製到暫存資料夾再交給測試程式：測試程式是在模擬器裡執行的，直接讀「文件」或「桌面」底下的檔案會被 macOS 的權限詢問卡住不動。

**確認 App 沒有連網的方法**（升級 MediaPipe 後要重做）：在模擬器裡開 App、做一次骨架分析，然後看系統的網路紀錄：

```bash
xcrun simctl spawn "iPhone 17 Pro" log show --last 2m --style compact --predicate 'process == "ReplayCam" AND subsystem == "com.apple.CFNetwork"'
```

正常的結果是每次分析只有一組「Task … resuming」緊接著「finished with error [-1009]」，沒有任何「creating secure tcp or quic connection」。出現後者就表示有請求出了 App（如果下一行是「ATS failed system trust」，是被第二道擋下的，資料沒有送出，但第一道已經失效）。用 `nettop -p <App 的 PID>` 也看得到連線，但它一秒才看一次，被擋下的連線只存在零點幾秒，常常看不到，不能只靠它。

**模擬器驗證不到、需要真機確認的**：相機格式與幀率選擇（60／120fps、降級提示）、裝置旋轉時影像方向、相機被系統暫停與恢復（來電、分割畫面、過熱）、執行錯誤後自動重啟、切換鏡頭、掉幀時的補幀、長時間錄影的記憶體與溫度、骨架偵測在真機上的準確度與速度（模擬器裡只驗證過示範影片與程式畫的人形）、速度的數字準不準（拍真人以已知的速度通過一段量好的距離來比對；目前只和動畫人形比過）、分析時 App 沒有連網（只在模擬器量過；真機上打開「設定 → 隱私權與安全性 → App 隱私權報告」，做幾次分析之後，「App 網路活動」裡不應該出現 ReplayCam；量的時候不要打開問題回饋的表單和隱私權政策，那是網頁）。

跟「離開 App」有關、只有真機測得到的（模擬器不會收走影片編碼器與解碼器）：分析、儲存、匯出骨架影片進行中鎖上手機再打開，應該接著做完；別的 App 正在用相機時打開拍攝頁；手指按著時間軸時來電；播放有聲音的影片時拔掉耳機。

重新設計之後另外要在真機確認的：回放開著時的記憶體與溫度（特別是 120fps、開著超過半分鐘）、時間軸在 60／120fps 下會不會拖慢錄影、回放與拖把手順不順、震動回饋、把手機轉橫時各頁的版面與相機方向、設定頁列出的幀率（模擬器沒有相機，三種都會列出來）、iOS 17／18 上的外觀（模擬器只裝了 iOS 26.4，按鈕與選單的樣子會不同）、另存 HDR 或很長的影片其中一段、匯出骨架影片到相簿、分析的速度（邊分析邊播放是不是馬上開始、中途會不會停下來等，由它決定）、iPad 上的小視窗與分割畫面、「選擇」頁在 iOS 17／18 上的樣子與手感。

問題回饋要在真機確認的：沒有網路時打開表單會看到什麼、iOS 17／18 上的樣子、登入 Google 之後裝置資料還在不在、從相簿附上照片和影片、用中心以外的 Google 帳號填寫和上傳（模擬器裡 iOS 26.4 只看到登入頁為止。加「截圖或影片」之前，在不用登入的情況下實際填寫、送出過一筆，在 Google 上確認收到後刪掉）。

匯入功能另外要在真機確認的：HDR 影片的顏色（App 裡播放的是 HDR，骨架影片是一般色彩，兩者亮度觀感本來就不同；模擬器裡只驗證過「同一支骨架影片每一張顏色一致」，用的是程式產生的 HDR 影片）、慢動作影片、只存在 iCloud 的影片（下載期間只看得到「匯入中…」，沒有進度）、4K 影片的分析時間、其他相機拍的影片（像素不是正方形、外圍有不顯示的邊的格式，只用程式產生的測試影片驗證過，沒有用真的攝影機檔案試過）、iOS 17／18 上的畫面與挑選器（模擬器只裝了 iOS 26.4）——特別是從相簿選完影片後，分析頁或「匯入失敗」提示是在挑選器還在收起來的時候跳出來的，在 iOS 26.4 上正常，舊版 iOS 要各試一次（選一支幾秒的影片、選一支超過 60 秒的影片）、App 在真機上錄的片段有沒有走「原樣寫出」那條路（取決於真機寫進片段的色彩標示；模擬器裡是沒有標示。就算不是，結果只是每一張都重畫，不會忽亮忽暗）。

## 權限（已設定在 project.pbxproj 的 build settings）
- `NSCameraUsageDescription`
- `NSPhotoLibraryAddUsageDescription`
- `NSPhotoLibraryUsageDescription`

匯入影片用的是系統的照片挑選器與檔案挑選器，不需要任何新的權限。

## App Store 現況（2026-12-26 查的）

App 已經在架上（[App Store 頁面](https://apps.apple.com/tw/app/id6776966446)）：2026-06-08 第一版，6 月 13 日起是 2.0 版。重構後的版本還沒有送審過。已經裝了舊版的人會直接更新上來，所以「使用者資料要相容」那幾條不能破。

App 對資料的做法有改變時（多附一項資料、片段改放別的地方、開始連網或錄聲音），`docs/privacy-policy.html` 也要跟著改。

下一版送審之前要處理：

- **版本號**：專案裡還是 2.0（1），和架上的一樣，要改成更大的
- **隱私權政策的連結是壞的**：App Store 上填的是 `https://stcm.tiss.org.tw/privacy-policy.htm`（404），頁面其實在 `privacy-policy.html`，少了最後一個字母。在 App Store Connect 改，[要等下一版上架才會生效](https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy)；請網站管理者讓舊網址也能打開比較快。`APP_STORE_CHECKLIST.md` 裡寫的 GitHub 網址也是 404
- **隱私權政策的內容**：倉庫裡的 `docs/privacy-policy.html` 已經改好（2026-12-28），網站上的還是 6 月那份，和現在的 App 不符（寫著不涉及任何雲端或伺服器、不收集 Email，沒有提到骨架分析、匯入影片和問題回饋，還有一個錯字「不整合 any 第三方分析」）。送審之前換上去，「最後更新」改成放上去那一天。換之前請中心看過，裡面有幾句是對使用者的承諾：Email 和 Google 帳戶資料只用來處理那一次的回饋、回饋保存到不再需要為止、可以隨時寫信來查詢或要求刪除。整份用正式的書面語（「本應用程式」「本中心」「您」），和 App 裡的白話不同，以後改內容也照這個寫法
- **App Store 的隱私權標示**：現在寫的是「不收集資料」。問題回饋會收到使用者寫的內容、截圖或影片（選填）、Email（選填）、裝置資料，以及上傳檔案的人的 Google 帳戶名稱、Email 和相片，[App 裡的網頁收集的也要申報](https://developer.apple.com/app-store/app-privacy-details/)，所以大概要改，怎麼填由負責上架的人決定
- **App 裡的隱私權政策連結**（[審查指南](https://developer.apple.com/app-store/review/guidelines/) 5.1.1(i) 要求的）：設定頁最下面已經有了，打開的是網站上的 `privacy-policy.html`。網站換上新的那一份之前，看到的是 6 月的舊內容。已經裝出去的版本會一直用這個位址，網站上的檔案不能改名或搬走
- **App 自己的隱私權清單**：見「已知問題」最後一項
- **商店的說明與截圖**都是舊版的。說明裡寫「17 個關節」，現在的骨架是 13 個點

## Git 分支

| 分支 | 說明 |
|------|------|
| `main` | 重構前的版本。App Store 上的 2.0 版是其中的 `2c5bb5f`（2026-06-12），之後只多了 `b769903`（2026-12-22，拍攝與匯出的修正） |
| `v2-refactor` | 重構後的版本（第二版），全部內容都在這一個分支：結構重構（步驟 0–15）、骨架模型由 Apple Vision 換成 MediaPipe、匯入影片做骨架分析（步驟 16–20，含外來影片的處理）、擋掉 MediaPipe 的使用統計、畫面與美術重新設計（含立即回放、另存一段）、選擇要看的角度和速度、問題回饋 |

重構後的版本只用這一個分支。做的時候原本分成三個分支，一個接一個往下開（`refactor/structure` → `feature/mediapipe-pose` → `feature/pose-import`）；2026-12-24 起前兩個分支的名稱刪掉了，最後一個改名為 `v2-refactor`（規格文件與舊紀錄裡寫的 `feature/pose-import` 指的就是它）。前兩個分支的提交都還在 `v2-refactor` 的歷史裡。要回去看那兩個階段做完時的樣子：`6379cfa`（重構做完，骨架模型還是 Apple Vision）、`a202cb1`（換成 MediaPipe，還沒有匯入功能）。重新設計之前的樣子是 `e5b2380`。

GitHub 上另外還有六個 2026-06 的舊分支（五個 `feature/…`、`refactor/clean-architecture`）。內容都已經併進 `main`，只有 `feature/microphone` 沒有（錄聲音，沒有採用）。

**提交時要注意**：工作目錄裡有幾樣東西刻意沒有納入 git——`docs/` 底下的報告（`.docx`）與錄影、`image/`、`logo/`、`qrcode/`。這個 GitHub 倉庫不用登入就讀得到，推上去等於公開。提交時指名要加的檔案或資料夾（例如 `git add ReplayCam Tests CLAUDE.md`），不要在根目錄用 `git add -A` 或 `git add .`。

## 已知問題（還沒修，動到時不要順手改）

規格文件 `docs/ReplayCam_重構Prompt.md` 第 10 節有完整的清單與說明（哪些在 2026-12-24 的重新設計裡修掉了也標在那裡）。還在的：

- 骨架只分析每秒 10 張，快動作的關鍵瞬間會漏掉，速度的最高點因此偏低；沒有平滑處理，曲線有鋸齒。改成每秒 30 張的話（2026-12-24 用動畫人形量的，手腕、手肘、膝蓋、腳踝平均），速度的最高點從抓得到八成變成九成以上，但每一刻的平均誤差幾乎不變（約兩成，來自模型每一張點的位置會抖），分析時間約變成三倍
- 從側面拍時，模型偶爾把某一張的左右腳認反：骨架的顏色會閃一下，那一張的左右角度也對調（速度已經處理，見「骨架分析」）
- 肢體打直時用 3D 位置算出來的角度偏小（實測約 5–25°；鏡頭正對動作平面時用 2D 算的較接近）
- 畫面裡有多人時只分析一個人，而且每張可能挑到不同的人
- 一般色彩的影片（包含 App 自己錄的），骨架影片裡重畫過的畫面比原片略亮（最多約 11／255）；沒辨識到人而原樣寫出的畫面則和原片相同，所以這兩種畫面之間有細微的亮度差
- 匯入時沒有進度顯示，也不能取消（只存在 iCloud 的影片要先下載，可能很久）
- 首頁寫的「看見 N 秒前的自己」是照設定的幀率算的。如果打開後那顆鏡頭做不到、自動降了幀率，延遲的上限會變長，實際的秒數可能比首頁寫的多（只有設定的延遲超過該幀率上限時才會遇到）
- App 自己沒有隱私權清單（`PrivacyInfo.xcprivacy`）。App 用到 `UserDefaults`、檔案建立日期（`ClipStore`）和開機後經過的時間（`PoseAnalysis` 的 `systemUptime`），這三種都在 Apple 要求寫明使用理由的清單裡。[Apple 的文件](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api)說 2024-05-01 起沒寫的 App 不收；git 歷史裡從來沒有這個檔案，2.0 版還是上架了，但不能指望下一次也會過，送審之前要補
