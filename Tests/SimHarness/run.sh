#!/bin/zsh
# ReplayCam simulator tests.
#
#   Tests/SimHarness/run.sh        # summary (failures + result line)
#   Tests/SimHarness/run.sh -v     # every check
#
# Needs a booted iOS Simulator (any iPhone):  xcrun simctl boot "iPhone 17 Pro"
# With several running, the first iPhone is used; SIM_DEVICE="<name or id>" picks another.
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
           Reading.swift ReadingSeries.swift PoseModel.swift JointAngles.swift JointSpeeds.swift ReadingTableLayout.swift
           BodyFigure.swift RunnerFigure.swift SkeletonRenderer.swift
           CaptureScreenMath.swift ClipSaver.swift FrameTiming.swift FrameProcessor.swift
           CaptureMessages.swift CaptureEventMonitor.swift CaptureSessionController.swift
           ClipImporter.swift OfflineGuard.swift
           RangeStripMath.swift RangePlayback.swift ReplayMath.swift ReplayPlayer.swift LiveFilmstrip.swift
           ClipPlayer.swift ReadyFootage.swift ClipTrimmer.swift ClipMetadata.swift SaveButtonState.swift Saving.swift
           PhotoLibrarySaver.swift
           PoseAnalysis.swift Theme.swift StageCorners.swift AppPresence.swift
           Feedback.swift AppSettings.swift)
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

# ── Compile ──
rm -f "$OUT/harness_bin"
xcrun -sdk iphonesimulator swiftc -target arm64-apple-ios17.6-simulator -swift-version 5 -Onone \
  -wmo -num-threads 6 \
  -parse-as-library "${FRAMEWORK_DIRS[@]/#/-F}" "${APP_FILES[@]}" "$HERE"/*.swift -o "$OUT/harness_bin" 2> "$OUT/compile.log"
if [ ! -x "$OUT/harness_bin" ]; then
  echo "‼️ 編譯失敗"; grep "error:" "$OUT/compile.log" | sort -u | head -20; exit 2
fi
[ -n "$COMPILE_ONLY" ] && exit 0

# ── Which simulator ──
# Chosen once, by its id. With plain "booted", simctl takes any running one, which may
# be one that somebody else shuts down in the middle of the tests.
DEVICE="${SIM_DEVICE:-$(xcrun simctl list devices booted | sed -nE 's/^ *iPhone.*\(([0-9A-F-]{36})\) \(Booted\).*/\1/p' | head -1)}"
if [ -z "$DEVICE" ]; then echo "‼️ 沒有開著的 iPhone 模擬器。請先執行：xcrun simctl boot \"iPhone 17 Pro\""; exit 2; fi

# ── Run ──
# The tests are in groups that do not depend on each other (see Main.swift). They run
# at the same time, each as its own process with its own home and temporary folder, so
# one group never sees the files another one is writing.
# SIMCTL_CHILD_* variables are handed to the test program inside the simulator.
run_group() {
  local home="$OUT/home_$1"
  mkdir -p "$home/Documents" "$home/Library" "$home/tmp"
  # Keep the Mac awake; give up after 5 minutes (a normal run takes about half a minute).
  SIMCTL_CHILD_DYLD_FRAMEWORK_PATH="${(j.:.)FRAMEWORK_DIRS}" SIMCTL_CHILD_REPLAYCAM_POSE_MODEL="$POSE_MODEL" \
  SIMCTL_CHILD_CFFIXED_USER_HOME="$home" SIMCTL_CHILD_HOME="$home" SIMCTL_CHILD_TMPDIR="$home/tmp/" \
  SIMCTL_CHILD_REPLAYCAM_TEST_GROUP="$1" \
    caffeinate -dimsu perl -e 'alarm 300; exec @ARGV' xcrun simctl spawn "$DEVICE" "$OUT/harness_bin" > "$OUT/test_$1.log" 2>&1
}
GROUP_NAMES=(${=$(SIMCTL_CHILD_DYLD_FRAMEWORK_PATH="${(j.:.)FRAMEWORK_DIRS}" SIMCTL_CHILD_REPLAYCAM_TEST_GROUP=list \
                  xcrun simctl spawn "$DEVICE" "$OUT/harness_bin" 2>/dev/null)})
if [ ${#GROUP_NAMES} -eq 0 ]; then echo "‼️ 測試程式無法在模擬器裡執行（模擬器有開機嗎？）"; exit 2; fi

START=$(date +%s)
for name in $GROUP_NAMES; do run_group $name & done
wait
TOOK=$(( $(date +%s) - START ))

# ── Report ──
# What the test program wrote, without two kinds of noise from libraries: lines
# starting with INFO: / WARNING: (MediaPipe starting up), and "unrecognised
# property key", which the simulator's video decoder writes when it opens the HDR
# test clip — with no line break, so it lands in front of the next result line.
: > "$OUT/test.log"
PASSED=0; TOTAL=0; UNFINISHED=()
for name in $GROUP_NAMES; do
  sed 's/unrecognised property key//g' "$OUT/test_$name.log" | grep -v -E "^(INFO|WARNING): " >> "$OUT/test.log"
  line=$(grep "結果：" "$OUT/test_$name.log" | tail -1)
  if [[ "$line" =~ '結果：([0-9]+)/([0-9]+)' ]]; then
    PASSED=$(( PASSED + match[1] )); TOTAL=$(( TOTAL + match[2] ))
  else
    UNFINISHED+=($name)
  fi
done
if [ "$1" = "-v" ]; then grep -v "^結果：" "$OUT/test.log"; else grep -E "❌|略過|Terminating app|Abort trap" "$OUT/test.log"; fi
for name in $UNFINISHED; do echo "‼️ 「$name」這一組沒有跑完（當機或逾時），詳見 $OUT/test_$name.log"; done
echo "結果：$PASSED/$TOTAL 通過"
echo "（耗時 ${TOOK} 秒；完整紀錄：$OUT/test.log）"
[ $TOOK -gt 100 ] && echo "⚠️ 耗時異常偏長，電腦可能中途睡眠或負載過高，時間相關的檢查結果不可靠，請重跑。"
[ $PASSED -eq $TOTAL ] && [ $TOTAL -gt 0 ] && [ ${#UNFINISHED} -eq 0 ]
