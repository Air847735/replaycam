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
SRC="${HERE:h:h}/ReplayCam"
OUT="${OUT_DIR:-$(mktemp -d)}"
# App sources compiled into the tests. Listed by file name only and looked up
# anywhere under ReplayCam/, so moving a file to another folder needs no change here.
APP_NAMES=(CameraManager.swift SkeletonVideoExporter.swift PoseDetector.swift VideoAnalyzer.swift
           VideoExporter.swift ExportTimeline.swift CaptureFormatPicker.swift TimestampedFrame.swift
           FrameBuffer.swift UIImage+Video.swift ClipStore.swift AssetWriterSupport.swift
           Comparable+Clamped.swift ClipGrouping.swift TimeFormat.swift
           ScrubberMath.swift AngleSeries.swift PoseModel.swift JointAngles.swift SkeletonRenderer.swift
           CaptureScreenMath.swift ClipSaver.swift FrameTiming.swift FrameProcessor.swift
           CaptureMessages.swift CaptureEventMonitor.swift CaptureSessionController.swift)
APP_FILES=()
for name in $APP_NAMES; do
  found=$(find "$SRC" -name "$name" -type f | head -1)
  if [ -z "$found" ]; then echo "‼️ 找不到原始檔 $name"; exit 2; fi
  APP_FILES+=("$found")
done

rm -f "$OUT/harness_bin"
xcrun -sdk iphonesimulator swiftc -target arm64-apple-ios17.6-simulator -swift-version 5 -Onone \
  -parse-as-library "${APP_FILES[@]}" "$HERE"/*.swift -o "$OUT/harness_bin" 2> "$OUT/compile.log"
if [ ! -x "$OUT/harness_bin" ]; then
  echo "‼️ 編譯失敗"; grep "error:" "$OUT/compile.log" | sort -u | head -20; exit 2
fi

START=$(date +%s)
# Keep the Mac awake; give up after 5 minutes (a normal run takes about 1 minute).
caffeinate -dimsu perl -e 'alarm 300; exec @ARGV' xcrun simctl spawn booted "$OUT/harness_bin" > "$OUT/test.log" 2>&1
CODE=$?
TOOK=$(( $(date +%s) - START ))

if [ "$1" = "-v" ]; then cat "$OUT/test.log"; else grep -E "❌|^結果：|Terminating app|Abort trap" "$OUT/test.log"; fi
grep -q "結果：" "$OUT/test.log" || echo "‼️ 測試沒有跑完（當機或逾時），詳見 $OUT/test.log"
echo "（耗時 ${TOOK} 秒；完整紀錄：$OUT/test.log）"
[ $TOOK -gt 150 ] && echo "⚠️ 耗時異常偏長，電腦可能中途睡眠或負載過高，時間相關的檢查結果不可靠，請重跑。"
exit $CODE
