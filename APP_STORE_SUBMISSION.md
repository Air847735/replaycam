# App Store 送審步驟（更新版本）

> 給接手的人和 AI 模型看的操作步驟。**要先做完什麼、每個欄位填什麼，都在 `APP_STORE_CHECKLIST.md`**，這裡不重複。
>
> 原本是第一次上架的指南（2026-06），已經用不到，2026-12-28 改成更新版本用的。選單名稱照 [Apple 的中文說明](https://developer.apple.com/tw/help/app-store-connect/)。

## 已經設定好、不用再做的

- Apple 開發者帳號、App 紀錄（App ID `6776966446`）、Bundle ID `com.tiss.ReplayCam`（**不能改**，改了就變成另一個 App）
- 自動簽署（Automatically manage signing）、1024 × 1024 的 App 圖示
- 權限說明文字：三段，寫在 `project.pbxproj` 的 `INFOPLIST_KEY_NS…UsageDescription`

## 誰能做

- 程式、版本號、測試、文件：模型可以做，提交和推送要使用者同意
- 登入 App Store Connect、上傳、送審、發佈：由使用者自己操作。上傳需要「開發者」以上的角色，送審和發佈需要「帳號持有人」「管理」或「App 管理」
- 模型不要替使用者輸入帳號密碼。送審、發佈這類收不回來的動作，要使用者明確說了才做

## 步驟

### 1. 準備程式

1. 做完 `APP_STORE_CHECKLIST.md`「送審前要做完的事」裡和程式有關的項目（版本號、`PrivacyInfo.xcprivacy`）
2. 做一次「送審前的檢查」
3. 全部提交，記下是哪一個提交

### 2. 封存與上傳（Xcode）

1. 執行裝置選 **Any iOS Device (arm64)**（選模擬器時不能封存）
2. **Product → Archive**，完成後會打開 Organizer
3. 先按 **Validate App**：只檢查，不會送出去
4. 再按 **Distribute App → App Store Connect → Upload**
5. 上傳之後 Apple 還要處理一段時間，好了會寄 Email，這時 App Store Connect 上才看得到

- 要用 Xcode 26 以上（2026-04-28 起的規定；這台 Mac 是 26.4）
- 上傳失敗、改了再傳：版本號不變，建置號加 1

### 3. 用 TestFlight 試（建議）

先從 App Store 裝 2.0 版、錄幾支片段，再用 TestFlight 更新到新版，確認片段、資料夾、最愛、設定都在。這是最接近真實使用者的測法。模擬器測不到的項目也在這時候一起看（`CLAUDE.md`「測試」）。

### 4. 建立新版本（App Store Connect）

1.「App」→ ReplayCam → 側邊欄 iOS 旁邊的「＋」→ 輸入版本編號 →「建立」
2. 舊版的文字和截圖會自動帶過來，**全部換成 `APP_STORE_CHECKLIST.md` 裡核可過的內容**
3.「建置版本」區段按「＋」，選剛上傳的那一個。出現「缺少合規資訊」時按「管理」回答：App 只用系統的 HTTPS，屬於豁免的加密
4.「App 審查資訊」：不需要登入帳號，備註照清單填
5. 右上角「儲存」

### 5. 其他頁面

- 「App 隱私權」：改正隱私權政策 URL；重填收集的資料，**先儲存、不要按「發佈」**（原因在清單）
- 「定價與供應狀況」：Mac 與 Apple Vision 要不要供應

### 6. 選擇怎麼發佈

- 「App Store 版本發佈」選 **手動發佈此版本**：核准之後自己決定時間，才能和隱私權標示一起換
- 「階段性發佈自動更新」可以選 **於 7 天內階段性發佈更新**：自動更新的人分七天慢慢換過去，有問題可以暫停（最多 30 天）；自己去 App Store 按更新的人，馬上就拿得到

### 7. 送審

1. 右上角 **新增以供審查**（這一步還沒有送出）
2. 右下角「提交項目草稿」打開 → **提交以供審查**
3. [Apple 的說法](https://developer.apple.com/distribute/app-review/)：至少一半在 24 小時內、九成在 48 小時內審完
4. 沒通過時會寫明是哪一條。只是文字或說明的問題，改完或回覆就好；要改程式的話，建置號加 1 重新上傳

### 8. 發佈

1. 核准後狀態變成「等待開發者發佈」，按 **發佈此版本**，最久可能要 24 小時才看得到
2. 同一時間到「App 隱私權」按 **發佈**
3. 做 `APP_STORE_CHECKLIST.md`「上架之後」

## 這個 App 要特別留意的審查規定

| [審查指南](https://developer.apple.com/app-store/review/guidelines/) | 內容 | 現在的情況 |
|---|---|---|
| 1.5 | App 裡和支援網址都要容易聯絡到開發者 | 有：設定 → 問題回饋；支援網址有電話和信箱 |
| 2.1 | 不能當機、連結不能壞、資料要完整 | 隱私權政策的連結現在是壞的，送審前要改好 |
| 2.3、2.3.3 | 描述和截圖要和實際功能相同 | 舊文字寫「17 個關節」，新版是 13 個點 |
| 5.1.1(i) | 隱私權政策連結要同時放在 App Store Connect 和 App 裡 | App 裡有：設定頁最下面 |
| 5.1.1(ii) | 權限說明要寫清楚用途 | 相機和「加入照片」有寫。`NSPhotoLibraryUsageDescription`（「此應用程式需要存取相簿」）沒寫用途，不過 App 現在不會跳出這一段；審查人員問起時改文字就好 |
| 5.1.1(v) | 主要功能不能強迫登入 | 不用登入。只有回饋表單要登入 Google，備註裡有說明 |

舊版的指南把權限說明寫成 2.5.4，那是錯的：2.5.4 講的是背景執行。

## 相關連結

- [App Store Connect](https://appstoreconnect.apple.com)
- [截圖規格](https://developer.apple.com/tw/help/app-store-connect/reference/app-information/screenshot-specifications)
- [每個欄位的規定](https://developer.apple.com/tw/help/app-store-connect/reference/app-information/platform-version-information)
- [隱私權標示的規定](https://developer.apple.com/app-store/app-privacy-details/)
- [即將生效的規定](https://developer.apple.com/news/upcoming-requirements/)（送審前看一次）
