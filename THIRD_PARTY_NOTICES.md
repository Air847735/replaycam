# 第三方套件與模型

ReplayCam 只用到一個第三方套件：Google 的 MediaPipe，用來做骨架分析。升版或換模型檔時，請一起更新這份文件。

## MediaPipe Tasks Vision

| 項目 | 內容 |
|---|---|
| 用途 | 骨架分析（Pose Landmarker） |
| 來源 | <https://github.com/google-ai-edge/mediapipe>（Swift Package，產品 `MediaPipeTasksVision`） |
| 版本 | 1.5.0（commit `e8d09278e6b868635011a1c95f2863772be20606`），在 Xcode 專案裡固定為這一版 |
| 形式 | Google 編譯好的框架：MediaPipeTasksCommon、MediaPipeTasksRuntime、MediaPipeTasksGpuRuntime、MediaPipeTasksGraphRuntime、MediaPipeTasksVision |
| 授權 | Apache License 2.0（<https://www.apache.org/licenses/LICENSE-2.0>） |

Google 編譯好的這些框架內建使用統計回報（每做一次分析就送往 `play.googleapis.com`）。ReplayCam 把這個回報擋在手機裡，不會送出；做法與驗證方式見 `CLAUDE.md`「第三方套件：MediaPipe」。

## 骨架模型 `pose_landmarker_full.task`

| 項目 | 內容 |
|---|---|
| 檔案 | `ReplayCam/Pose/pose_landmarker_full.task`，9,398,198 bytes |
| SHA-256 | `4eaa5eb7a98365221087693fcc286334cf0858e2eb6e15b506aa4a7ecdcec4ad` |
| 內容 | Google 的 BlazePose GHUM 3D 模型（Full、float16），未經修改 |
| 來源 | 與 Google 官方提供的檔案相同：<https://storage.googleapis.com/mediapipe-models/pose_landmarker/pose_landmarker_full/float16/latest/pose_landmarker_full.task>；官方文件目前列的下載頁是 <https://huggingface.co/litert-community/MediaPipe-PoseLandmarker-Full> |
| 授權 | 模型頁面標示為 Apache License 2.0 |

模型頁面列出的適用範圍：單人、距離鏡頭約 4 公尺內、看得到頭的畫面；不適用於監控或身分辨識。
