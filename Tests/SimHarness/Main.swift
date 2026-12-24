import Foundation

// ReplayCam simulator test harness — see run.sh.
// Compiles the app's real source files together with these tests and runs them
// inside the iOS Simulator, feeding synthetic frames where a camera would be.

@main
struct Harness {
    static func main() async {
        // One whole line at a time, so library log lines (written separately) cannot
        // land in the middle of a result line.
        setlinebuf(stdout)
        testTimeline()
        testFormatPicker()
        testFrameBuffer()
        testClipGrouping()
        testCaptureScreenMath()
        testFrameTiming()
        testCaptureMessages()
        testScrubberMath()
        testAngleSeries()
        testJointAngles()
        testSkeletonRenderer()
        testPoseLandmarkMap()
        await testExport()
        await testClipMetadata()
        await testRotation()
        await testSkeletonExport()
        await testPoseDetector()
        await testOfflineGuard()
        await testOutsideVideos()
        await testExportFailure()
        await testClipSaver()
        await testClipImport()
        testDisplayDecode()
        await testFrameProcessor()
        await testCaptureEvents()
        await testPipeline()
        print("\n結果：\(checks - failures)/\(checks) 通過")
        exit(failures == 0 ? 0 : 1)
    }
}
