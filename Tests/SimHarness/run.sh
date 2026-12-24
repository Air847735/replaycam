#!/bin/zsh
# ReplayCam simulator tests.
#
#   Tests/SimHarness/run.sh        # summary (failures + result line)
#   Tests/SimHarness/run.sh -v     # every check
#
# Needs a booted iOS Simulator (any iPhone):  xcrun simctl boot "iPhone 17 Pro"
# The simulator has no camera, so the tests feed synthetic frames into the app's
# real capture/buffer/export code. Timing checks need the Mac awake and not
# heavily loaded; the script holds off sleep while it runs.
#
# These files are NOT part of the Xcode target and do not affect the app build.

HERE="${0:A:h}"
ROOT="${HERE:h:h}"
SRC="$ROOT/ReplayCam"
OUT="${OUT_DIR:-$(mktemp -d)}"
# App sources compiled into the tests. Listed by file name only and looked up
# anywhere under ReplayCam/, so moving a file to another folder needs no change here.
APP_NAMES=(CameraManager.swift SkeletonVideoExporter.swift PoseDetector.swift VideoAnalyzer.swift
           VideoExporter.swift ExportTimeline.swift CaptureFormatPicker.swift TimestampedFrame.swift
           FrameBuffer.swift UIImage+Video.swift ClipStore.swift AssetWriterSupport.swift
           Comparable+Clamped.swift ClipGrouping.swift TimeFormat.swift
           ScrubberMath.swift AngleSeries.swift PoseModel.swift JointAngles.swift SkeletonRenderer.swift
           CaptureScreenMath.swift ClipSaver.swift FrameTiming.swift FrameProcessor.swift
           CaptureMessages.swift CaptureEventMonitor.swift CaptureSessionController.swift
           ClipImporter.swift OfflineGuard.swift)
APP_FILES=()
for name in $APP_NAMES; do
  found=$(find "$SRC" -name "$name" -type f | head -1)
  if [ -z "$found" ]; then echo "‼️ 找不到原始檔 $name"; exit 2; fi
  APP_FILES+=("$found")
done

# MediaPipe (the pose model's library) comes from the Swift package in the Xcode
# project. Xcode unpacks it into the project's DerivedData folder; the tests link
# against that copy. MEDIAPIPE_ARTIFACTS can point somewhere else.
find_mediapipe() {
  if [ -n "$MEDIAPIPE_ARTIFACTS" ]; then echo "$MEDIAPIPE_ARTIFACTS"; return; fi
  for dd in "$HOME"/Library/Developer/Xcode/DerivedData/ReplayCam-*(N/); do
    project=$(/usr/libexec/PlistBuddy -c 'Print :WorkspacePath' "$dd/info.plist" 2>/dev/null)
    if [ "$project" = "$ROOT/ReplayCam.xcodeproj" ] && [ -d "$dd/SourcePackages/artifacts/mediapipe" ]; then
      echo "$dd/SourcePackages/artifacts/mediapipe"; return
    fi
  done
}
MEDIAPIPE=$(find_mediapipe)
if [ -z "$MEDIAPIPE" ]; then
  echo "準備 MediaPipe 套件（只有第一次，需要網路，可能要幾分鐘）…"
  xcodebuild -resolvePackageDependencies -project "$ROOT/ReplayCam.xcodeproj" -scheme ReplayCam > "$OUT/resolve.log" 2>&1
  MEDIAPIPE=$(find_mediapipe)
fi
FRAMEWORK_DIRS=("$MEDIAPIPE"/*/*.xcframework/ios-arm64-simulator(N/))
if [ -z "$MEDIAPIPE" ] || [ ${#FRAMEWORK_DIRS} -eq 0 ]; then
  echo "‼️ 找不到 MediaPipe 套件。請先用 Xcode 開啟專案一次（會自動下載），或查看 $OUT/resolve.log"; exit 2
fi
POSE_MODEL=$(find "$SRC" -name "pose_landmarker_full.task" -type f | head -1)
if [ -z "$POSE_MODEL" ]; then echo "‼️ 找不到骨架模型檔 pose_landmarker_full.task"; exit 2; fi
# The test program runs inside the simulator and must not read the project folder
# itself: if that is under Documents or Desktop, macOS asks for permission and the
# program waits for an answer forever. So it gets a copy in the output folder.
cp "$POSE_MODEL" "$OUT/pose_landmarker_full.task"
POSE_MODEL="$OUT/pose_landmarker_full.task"

rm -f "$OUT/harness_bin"
xcrun -sdk iphonesimulator swiftc -target arm64-apple-ios17.6-simulator -swift-version 5 -Onone \
  -parse-as-library "${FRAMEWORK_DIRS[@]/#/-F}" "${APP_FILES[@]}" "$HERE"/*.swift -o "$OUT/harness_bin" 2> "$OUT/compile.log"
if [ ! -x "$OUT/harness_bin" ]; then
  echo "‼️ 編譯失敗"; grep "error:" "$OUT/compile.log" | sort -u | head -20; exit 2
fi

START=$(date +%s)
# Keep the Mac awake; give up after 5 minutes (a normal run takes about 1 minute).
# SIMCTL_CHILD_* variables are handed to the test program inside the simulator.
SIMCTL_CHILD_DYLD_FRAMEWORK_PATH="${(j.:.)FRAMEWORK_DIRS}" SIMCTL_CHILD_REPLAYCAM_POSE_MODEL="$POSE_MODEL" \
  caffeinate -dimsu perl -e 'alarm 300; exec @ARGV' xcrun simctl spawn booted "$OUT/harness_bin" > "$OUT/test.log" 2>&1
CODE=$?
TOOK=$(( $(date +%s) - START ))

# What the test program wrote, without two kinds of noise from libraries: lines
# starting with INFO: / WARNING: (MediaPipe starting up), and "unrecognised
# property key", which the simulator's video decoder writes when it opens the HDR
# test clip — with no line break, so it lands in front of the next result line.
results() { sed 's/unrecognised property key//g' "$OUT/test.log" | grep -v -E "^(INFO|WARNING): " }
if [ "$1" = "-v" ]; then results; else results | grep -E "❌|^結果：|Terminating app|Abort trap"; fi
grep -q "結果：" "$OUT/test.log" || echo "‼️ 測試沒有跑完（當機或逾時），詳見 $OUT/test.log"
echo "（耗時 ${TOOK} 秒；完整紀錄：$OUT/test.log）"
[ $TOOK -gt 150 ] && echo "⚠️ 耗時異常偏長，電腦可能中途睡眠或負載過高，時間相關的檢查結果不可靠，請重跑。"
exit $CODE
