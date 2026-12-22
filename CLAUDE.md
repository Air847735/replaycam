# ReplayCam

iOS 相機 App，以延遲畫面為主畫面，讓使用者可以「看到幾秒前的自己」，並儲存最近一段時間的影片片段；存下來的片段可以做骨架分析（關節角度）。

## 專案結構

```
ReplayCam/
├── ReplayCam.xcodeproj/        # Xcode 專案設定（檔案系統同步群組：檔案放進資料夾就會被編譯，不用改專案檔）
└── ReplayCam/
    ├── App/        入口、首頁
    ├── Capture/    拍攝與延遲錄影（相機、每幀處理、緩衝、匯出、拍攝畫面）
    ├── Pose/       骨架分析（偵測、角度計算、骨架影片、分析畫面）
    ├── Library/    片段庫、播放器
    ├── Settings/   設定頁、設定值
    ├── Shared/     共用（設計常數、品牌背景、影片寫入工具、存相簿、分享、格式化）
    ├── Info.plist
    └── Assets.xcassets/        # 圖示與顏色資源（含 tiss_pattern、tiss_logo）

Tests/SimHarness/               # 模擬器測試（不屬於 Xcode target，不影響 App 建置）
THIRD_PARTY_NOTICES.md          # 用到的第三方套件與模型（MediaPipe）：來源、版本、授權
docs/ReplayCam_重構Prompt.md     # 重構與新功能的完整規格（畫面、美術、資料、步驟）；目前只在本機，未納入 git
```

**引用規則**：`Capture/` 和 `Pose/` 互不引用。兩者都可以引用 `Library/`（片段存在哪、怎麼列出）和 `Shared/`；`Library/` 和 `Shared/` 不能反過來引用 `Capture/` 或 `Pose/`。

### 各資料夾的檔案

| 資料夾 | 檔案 | 內容 |
|---|---|---|
| App | `ReplayCamApp` / `RootView` | 入口、根視圖 |
| | `HomeView` / `HomeCards` | 首頁；`FeatureCard`（大卡片）、`GlassCard`（玻璃小卡），直向橫向共用 |
| Capture | `ContentView` | 拍攝頁：組合下面三個元件、返回鍵、提示框 |
| | `DelayedFeedView` / `LivePreviewWindow` / `CaptureControlPanel` | 延遲畫面（含啟動中／倒數／暫停）、可拖曳縮放的即時小視窗、控制列 |
| | `CaptureScreenMath` | 拍攝頁的規則（倒數、滑桿範圍、儲存鍵狀態、小視窗位置）— 純函式 |
| | `CameraManager` | 拍攝頁的資料來源：對外的狀態與操作，把下面三個幫手接起來 |
| | `CaptureSessionController` | 相機 session：建立、格式與幀率、方向、重新啟動、停止 |
| | `FrameProcessor` / `FrameTiming` | 每一幀的處理（時間戳、緩衝、兩個畫面）／其中的時間規則（純函式） |
| | `CaptureEventMonitor` / `CaptureMessages` | 系統通知轉成事件／相機相關的提示文字 |
| | `CaptureFormatPicker` | 相機格式／幀率選擇（≤1080p，不支援時自動降幀率） |
| | `FrameBuffer` / `TimestampedFrame` | Thread-safe 滾動緩衝區／幀資料 + `CaptureClock`（統一時間基準） |
| | `ClipSaver` / `VideoExporter` / `ExportTimeline` | 存檔流程／寫出 MP4 + `ClipMetadata`／依真實時間戳排幀 |
| Pose | `PoseAnalysisView` / `PoseAnalysisResultView` | 選片頁（重用片段庫）／分析結果頁 |
| | `AngleGrid` / `AngleChart` / `AngleSeries` | 8 張角度卡片／角度圖表（直向彈出、橫向側欄）／圖表資料（純邏輯） |
| | `PoseDetector` / `VideoAnalyzer` | MediaPipe 偵測（含 `PoseLandmarkMap`：模型的 33 個點對應到 App 的 13 個關節）／每秒取樣 10 張做分析 |
| | `pose_landmarker_full.task` | MediaPipe 的骨架模型檔（約 9.4 MB）；放在資料夾裡就會被打包進 App |
| | `PoseModel` / `JointAngles` | 關節點、骨架連線、左右分色／8 個角度的定義與計算（純函式） |
| | `SkeletonRenderer` / `SkeletonVideoExporter` | 把骨架畫到畫面上／讀原片、寫出骨架影片 |
| | `PoseOverlayView` / `RunningFigureView` / `TopDownPoseView` | 疊在影片上的骨架／首頁圖示／俯視圖（目前沒有地方用到，先保留） |
| Library | `ClipStore` | 片段檔案、最愛、資料夾 |
| | `ClipGrouping` | 依日期分組、計算總時長（純邏輯） |
| | `DateLibraryView` / `FolderDetailView` / `DayDetailView` | 片段庫首頁（資料夾｜日期）／資料夾內頁／當日片段方格 |
| | `LibraryRows` / `ClipCell` / `MoveToFolderSheet` | 清單列／片段縮圖格／移至資料夾 |
| | `PlayerView` / `PlayerModel` / `ThumbnailScrubber` / `ScrubberMath` | 播放器畫面／播放狀態／縮圖 scrubber／scrubber 的計算（純函式） |
| Settings | `SettingsView` / `AppSettings` | 設定頁／三個設定值的 key 與預設值（只在這裡定義一次） |
| Shared | `Theme` / `BrandBackground` | 顏色、圓角等設計常數／品牌漸層背景 + 紋理 |
| | `PlainVideoPlayer` / `ShareSheet` / `PhotoLibrarySaver` | 無控制列的影片容器／分享面板（中文「儲存影片」）／存到相簿 |
| | `AssetWriterSupport` | `ResumeOnce`、`AssetWriterWatchdog`、`AssetWriterError`（拍攝匯出與骨架匯出共用） |
| | `UIImage+Video` / `TimeFormat` / `Comparable+Clamped` | 影像縮放與轉 pixel buffer／時間文字／clamp |

## 核心功能

- **延遲畫面**：主畫面顯示 N 秒前的鏡頭畫面（可選 1–30 秒，預設可在設定調整）
- **即時小視窗**：拍攝畫面上的小視窗顯示當下即時畫面，可拖曳、可雙指縮放
- **循環緩衝區**：依幀率保留 35 秒（30fps）／30 秒（60fps）／20 秒（120fps），以 JPEG 壓縮（quality 0.45）儲存在記憶體
- **儲存影片**：儲存最近一段時間，匯出為 H.264 MP4（直向 1080×1920、橫向 1920×1080）存到 App 片段庫（首頁稱「日期記錄」，不是系統相簿）
- **片段庫**：資料夾與日期兩種瀏覽方式、縮圖方格（支援 pinch 調整欄數）、最愛、多選刪除、移至資料夾
- **播放器**：縮圖 scrubber 拖曳定位、¼× / ½× / 1× 速度切換、最愛、中文匯出分享
- **骨架分析**：選一支片段，分析 8 個關節角度（左右的肘、膝、髖、肩），可看角度圖表、匯出含骨架的影片到相簿

延遲錄影和骨架分析是分開的兩件事：拍攝時不做即時骨架分析（會拖慢幀率），骨架分析只對存下來的片段做。

## 導航流程

```
ReplayCamApp → RootView → HomeView
                              ├── ContentView（延遲錄影，fullScreenCover）
                              ├── PoseAnalysisView（骨架分析選片）→ PoseAnalysisResultView（fullScreenCover）
                              ├── DateLibraryView（日期記錄）
                              │     ├── FolderDetailView → DayDetailView → PlayerView
                              │     └── DayDetailView → PlayerView
                              └── SettingsView
```

## 拍攝（Capture）

### `CameraManager`（`@MainActor` ObservableObject）

拍攝頁唯一接觸的型別。對外的屬性與方法：

| 屬性 | 說明 |
|------|------|
| `realtimeImage` / `delayedImage` | 即時畫面、延遲畫面 |
| `bufferFrameCount` / `bufferDuration` | 緩衝區目前幀數、涵蓋秒數（每 0.5 秒更新） |
| `isRunning` / `isStalled` | 相機是否啟動、是否暫停中（超過 1 秒沒有畫面） |
| `errorMessage` / `interruptionMessage` / `fpsNotice` | 啟動失敗原因、被系統暫停的原因、幀率被降級的提示 |
| `isSaving` / `showSuccess` / `saveError` | 存檔狀態 |
| `currentPosition` / `activeFPS` / `maxDelay` | 目前鏡頭、實際幀率、可用的最長延遲 |

| 方法 | 說明 |
|------|------|
| `checkPermissions()` | 請求相機授權，成功後啟動相機 |
| `switchCamera()` / `applyFPSSetting(_:)` / `setDelay(_:)` | 切換鏡頭、設定幀率、設定延遲秒數 |
| `saveRecentFrames(duration:)` | 取出最近 N 秒的幀交給 `ClipSaver` |
| `stop()` | 離開拍攝頁時停止相機、移除監聽、清空緩衝 |
| `process(_:)` / `noteDroppedFrame(reason:)` / `handle(_:)` / `startMonitoring()` / `trimBuffer(toLast:)` | 測試用的入口：直接餵幀、餵系統事件，不需要真的相機 |

實際的工作由三個幫手做，`CameraManager` 只負責接線和狀態：

- **`CaptureSessionController`**：擁有 `AVCaptureSession`，所有 session 操作都在它自己的循序佇列上。`start(position:requestedFPS:orientation:completion:)` 先停掉舊的再建新的；幀率由 `CaptureFormatPicker` 挑選 ≤1080p 且真的支援該幀率的格式，不支援就降一級。它同時是相機輸出的 delegate，把每一幀交給 `FrameProcessor`。
- **`FrameProcessor`**：每一幀的處理。相機在 `queue` 上送幀進 `process(_:)`；畫面透過 `onLivePicture` / `onDelayedPicture` 在主執行緒送出。`reset()` 會等正在處理的那一幀結束再清空。時間規則寫在 `FrameTiming` / `FrameClock`（純函式，有測試）。
- **`CaptureEventMonitor`**：把六種系統通知（轉向、記憶體警告、相機被暫停／恢復、溫度、執行錯誤）轉成 `CaptureEvent`，由 `CameraManager.handle(_:)` 決定怎麼處理。

**效能與正確性設計（修過的問題，不要改回去）：**
- 畫面更新以「每 N 幀更新一次」計算（延遲畫面 30 次/秒、即時小視窗 15 次/秒）。不要改回時間門檻：門檻若不能整除幀間隔會默默跳幀（舊版設 25fps 實際只有 15fps）
- 延遲畫面直接解碼原尺寸（`decodedForDisplay`），不重畫放大；上一張還在解碼時跳過，不排隊
- 幀時間戳用相機的 PTS（`CaptureClock`，host clock，單調遞增），不是 `Date()`；PTS 和現在差 1 秒以上才退回用收到的時間
- 幀間隔超過 1 秒視為中斷：清空緩衝重新累積；`isStalled` 時畫面顯示「相機暫停中」而不是凍結的舊畫面
- `CIContext` 建立一次、重複使用；每 300 幀 flush cache；收到記憶體警告時緩衝只留最近 15 秒
- 拍攝頁顯示期間停用自動鎖定（`isIdleTimerDisabled`）；返回鍵要在安全區內

### `FrameBuffer`
- `NSLock` 保護內部陣列，可安全從任意 thread 讀寫
- `configure(maxDuration:fps:)`、`append(_:)`（加幀並清除過期資料）、`findFrame(nearTimestamp:tolerance:)`、`frames(since:)`、`trimToLastSeconds(_:)`、`clear()`

### 存檔：`ClipSaver` → `VideoExporter`
- `ClipSaver.save(frames:fps:intrinsics:completion:)`：匯出、搬進片段庫、申請背景時間、更新 `ClipStore`，在主執行緒回報成功或失敗原因；失敗時不留殘檔
- `VideoExporter.export(frames:fps:intrinsics:)`：匯出 MP4（固定幀率，5Mbps H.264）至暫存目錄
- 每幀的播放時間來自真實擷取時間（`ExportTimeline`）：相機掉幀時補上前一張，影片長度永遠等於實際錄製長度。**不要改回「第 N 幀 × 1/fps」**，那會讓掉幀的影片變短變快
- `requestMediaDataWhenReady` 必須用**循序佇列**；用 `.global()` 並行佇列會偶發當機（兩個回呼同時 append）
- 寫入器中途失敗會丟出錯誤而不是永遠等待（`ResumeOnce` + `AssetWriterWatchdog`）；失敗時刪除殘檔
- `ClipMetadata`：把擷取狀況寫進影片的 description 欄位，例如 `ReplayCam v1 fps=30 source=92 output=121 held=29 capture=1080x1920 size=1080x1920`（`held` = 補幀數）。MP4 只保留少數標準欄位，自訂 key 會被丟棄
- 檔名 `replay_{Unix 秒}.mp4`，完成後搬到 `Documents/ReplayCamClips/`

## 片段庫（Library）

### `ClipStore`（`@MainActor` ObservableObject, singleton）
- 管理 `Documents/ReplayCamClips/` 目錄下的 `.mp4` 檔案；`clips` 依建立日期降序
- 最愛 `favoriteIDs`、資料夾 `folders`、片段所在資料夾 `clipFolderMap`，都持久化到 `UserDefaults`
- `refresh()`、`delete(_:)`、`toggleFavorite(_:)`、`createFolder` / `renameFolder` / `deleteFolder`、`assignClips(_:to:)`

**使用者資料要相容，不能改**：Bundle ID、`Documents/ReplayCamClips/`、UserDefaults 的 key（`favoriteClipIDs`、`clipFolders`、`clipFolderMap`、`defaultDelay`、`recordingFPS`、`defaultCamera`）。改了，使用者更新後片段和設定會不見。

### 播放器
- `PlayerModel` 包裝 `AVPlayer`（播放狀態、時間、30 格縮圖）；`PlayerView` 是畫面；`ThumbnailScrubber` 拖曳時顯示預覽氣泡
- 匯出用 `ShareSheet`（`UIActivityViewController`），排除「拷貝」，以中文「儲存影片」取代系統 Save Video

## 骨架分析（Pose）

- `VideoAnalyzer`：每秒取樣 10 張，平均分布在整支影片上，交給 `PoseDetector`
- `PoseDetector`：MediaPipe Pose Landmarker（模型檔 `pose_landmarker_full.task`）。一次分析一張畫面（image 模式：每張獨立，不做追蹤、不做平滑），只取畫面裡最明顯的一個人，用 CPU 執行。同一個 `PoseDetector` 一次只能在一個執行緒上用
- `PoseLandmarkMap`：把模型的 33 個點對應到 App 用的 13 個關節（鼻、左右的肩、肘、腕、髖、膝、踝；眼睛與耳朵不使用）。信心值取模型的 visibility 與 presence 兩者中較低的；0.1 以下當作沒找到
- 3D 位置（`Keypoint.worldPos`）：單位公尺，x 向畫面右、y 向上、z 朝鏡頭（越大越近），原點在兩髖中間。MediaPipe 原本是 y 向下、z 越小越近，在 `PoseLandmarkMap.worldPosition` 轉過來。**不要改方向**：畫面上的骨架靠 z 判斷遠近（近的畫得粗、實）
- `JointAngles`：8 個角度（左右的肘、膝、髖、肩），三個點的信心值都高於 0.3 才算有效；有 3D 位置就用 3D 算，沒有才用 2D
- 模型在第一次分析時才載入（在 `VideoAnalyzer` 這個 actor 裡，不佔主執行緒）。找不到模型檔或載入失敗時不當機，結果是每一張都「未辨識到」
- `SkeletonVideoExporter` + `SkeletonRenderer`：輸出含骨架的影片（H.264 約 8 Mbps，檔名 `skeleton_{Unix 秒}.mp4`），存到相簿
- 左右分色（左藍、右橘、中間黃）只定義在 `PoseModel`，畫面和匯出影片共用

## 第三方套件：MediaPipe

骨架模型在 2026-12-22 由 Apple Vision 換成 MediaPipe。這是 App 唯一的第三方套件。

- Swift Package `https://github.com/google-ai-edge/mediapipe`，固定在 `1.5.0`（專案裡設的是 `exactVersion`），用到的產品是 `MediaPipeTasksVision`。這個套件發版很頻繁、常有不相容的改動，要升版時先跑完整測試
- 內容是 Google 編譯好的 5 個框架（真機版合計約 28 MB），只有 arm64 的版本（真機、模擬器、macOS），沒有 Intel Mac 的模擬器版，也沒有 visionOS 版。第一次開啟專案時 Xcode 會自動下載（套件本體約 1 GB）
- **使用時會連線到 Google**：開始分析時，程式庫會向 `play.googleapis.com` 送出一筆使用統計（實測約 2 KB，不含影片或畫面）。它自己的隱私權清單寫的是「效能資料」與「其他診斷資料」，用途為分析、不連結身分、不用於追蹤。App 本身沒有任何網路功能。上架時 App Store 的隱私權標示要照這個填；公開的 API 裡找不到關閉這項回報的選項
- 來源、版本、授權記在 `THIRD_PARTY_NOTICES.md`；換模型檔或升版時要一起更新

## 併發（Swift concurrency）

App target 的設定是「所有型別預設在主執行緒」（`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`），測試腳本則用一般的 `swiftc` 編譯同一份原始碼。為了讓兩邊意思一樣：

- 會在背景執行緒使用的型別（緩衝、每幀處理、匯出、骨架模型與計算、純規則）都明確標 `nonisolated`
- 畫面與 `ObservableObject` 維持預設（主執行緒）
- 新增「不碰畫面」的型別時記得標 `nonisolated`，否則 App 建置會出現 main actor 警告

## 測試

模擬器沒有相機，`Tests/SimHarness/` 把 App 的原始碼與測試一起編譯，在模擬器內執行。目前 333 項檢查：

```bash
xcrun simctl boot "iPhone 17 Pro"
Tests/SimHarness/run.sh        # 加 -v 顯示每一項
```

- 純邏輯：匯出時間軸、格式選擇、緩衝、日期分組、拍攝頁規則、每幀時間規則、相機文字與方向、scrubber、角度計算、圖表資料
- 餵合成畫面：每幀處理、延遲播放流程（緩衝 → 延遲畫面 → 中斷 → 恢復 → 存檔）、匯出、存檔流程、骨架影片匯出
- 骨架模型：對照表（純邏輯）；實際執行 MediaPipe 模型，畫面裡的人是程式畫的人形（不是照片）— 關節位置、左右、3D 方向、角度、整支影片的分析、骨架影片
- 系統事件：實際發出通知，確認事件與處理結果

`run.sh` 的 `APP_NAMES` 列出要一起編譯的 App 原始檔（只寫檔名，會自動在 `ReplayCam/` 底下找），新增需要測試的檔案時要加進去。測試含時間相關檢查，需在電腦醒著、負載不高時執行。

測試要連結 MediaPipe。`run.sh` 會到 Xcode 的 DerivedData 裡找這個專案已經準備好的套件；找不到時自動執行一次 `xcodebuild -resolvePackageDependencies`（只有第一次，需要網路）。模型檔會先複製到暫存資料夾再交給測試程式：測試程式是在模擬器裡執行的，直接讀「文件」或「桌面」底下的檔案會被 macOS 的權限詢問卡住不動。

**模擬器驗證不到、需要真機確認的**：相機格式與幀率選擇（60／120fps、降級提示）、裝置旋轉時影像方向、相機被系統暫停與恢復（來電、分割畫面、過熱）、執行錯誤後自動重啟、切換鏡頭、掉幀時的補幀、長時間錄影的記憶體與溫度、骨架偵測在真機上的準確度與速度（模擬器裡只驗證過示範影片與程式畫的人形）。

## 權限（已設定在 project.pbxproj 的 build settings）
- `NSCameraUsageDescription`
- `NSPhotoLibraryAddUsageDescription`
- `NSPhotoLibraryUsageDescription`

## Git 分支

| 分支 | 說明 |
|------|------|
| `main` | 重構前的版本 |
| `refactor/structure` | 結構重構（第一階段，步驟 0–15），行為不變 |
| `feature/mediapipe-pose` | 從 `refactor/structure` 分出：骨架模型由 Apple Vision 換成 MediaPipe |

## 已知問題（還沒修，動到時不要順手改）

完整清單在規格文件 `docs/ReplayCam_重構Prompt.md` 第 10 節。重點：骨架只分析每秒 10 張、沒有平滑處理；肢體打直時用 3D 位置算出來的角度偏小（實測約 5–25°；鏡頭正對動作平面時用 2D 算的較接近）；畫面裡有多人時只分析一個人，而且每張可能挑到不同的人；分析結果頁沒有播放鍵；播放器與分析結果頁的邊距是寫死的數字；資料夾與片段的刪除沒有確認步驟；縮圖沒有快取；設定頁用處理器核心數判斷能否選 120fps；儲存的是「現在往回算 N 秒」而不是延遲畫面上那一段；拍攝頁用螢幕尺寸判斷橫直向。
