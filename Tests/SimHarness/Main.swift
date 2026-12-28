import Foundation

// ReplayCam simulator test harness — see run.sh.
// Compiles the app's real source files together with these tests and runs them
// inside the iOS Simulator, feeding synthetic frames where a camera would be.

@main
struct Harness {
    /// The tests in groups that do not depend on each other. run.sh starts one copy of
    /// this program per group, all at the same time, each with its own folders.
    /// Add a new test to the group it belongs to; keep the groups about equally long.
    static let groups: [(name: String, run: @MainActor () async -> Void)] = [
        ("rules", {
            testTimeline()
            testFormatPicker()
            testFrameBuffer()
            testClipGrouping()
            testCaptureScreenMath()
            testStageCorners()
            testFrameTiming()
            testRangeStrip()
            testReplayMath()
            testReadyFootage()
            testCaptureMessages()
            testAppearance()
            testReadingSeries()
            testReadingChoice()
            testReadingTableLayout()
            testBodyLayout()
            testJointAngles()
            testJointSpeeds()
            testSkeletonRenderer()
            testPoseLandmarkMap()
            await testExport()
            await testClipMetadata()
            await testRotation()
            await testExportFailure()
            await testClipSaver()
            await testVideosForAlbum()
            await testClipImport()
            await testFeedback()
        }),
        ("skeleton", {
            await testSkeletonExport()
            await testPoseDetector()
            await testOfflineGuard()
        }),
        ("outside", {
            await testOutsideVideos()
        }),
        ("frames", {
            testDisplayDecode()
            await testReplayPlayer()
            await testFrameProcessor()
            await testCaptureEvents()
        }),
        ("pipeline", {
            await testPipeline()
        }),
        ("clips", {
            await testClipPlayer()
            await testClipTrimmer()
        }),
    ]

    static func main() async {
        // One whole line at a time, so library log lines (written separately) cannot
        // land in the middle of a result line.
        setlinebuf(stdout)
        // Without a group name everything runs, one group after the other.
        let wanted = ProcessInfo.processInfo.environment["REPLAYCAM_TEST_GROUP"]
        if wanted == "list" { print(groups.map(\.name).joined(separator: " ")); exit(0) }
        for group in groups where wanted == nil || wanted == group.name { await group.run() }
        print("\n結果：\(checks - failures)/\(checks) 通過")
        exit(failures == 0 && checks > 0 ? 0 : 1)
    }
}
