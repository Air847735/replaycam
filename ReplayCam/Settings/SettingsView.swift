import AVFoundation
import SwiftUI

struct SettingsView: View {
    @AppStorage(AppSettings.Key.defaultDelay) private var defaultDelay: Double = AppSettings.defaultDelay
    @AppStorage(AppSettings.Key.quickSaveSeconds) private var quickSaveSeconds: Double = AppSettings.quickSaveSeconds
    @AppStorage(AppSettings.Key.recordingFPS) private var recordingFPS: Int = AppSettings.defaultRecordingFPS
    @AppStorage(AppSettings.Key.defaultCamera) private var defaultCamera: String = AppSettings.defaultCamera
    @AppStorage(AppSettings.Key.shownReadings) private var shownReadings = ReadingChoice.standard
    @AppStorage(AppSettings.Key.appearance) private var appearance = AppSettings.appearance
    @ObservedObject private var store = ClipStore.shared
    /// What the cameras of this device can do. Empty: not known.
    @State private var backFormats: [CaptureFormatCandidate] = []
    @State private var frontFormats: [CaptureFormatCandidate] = []
    @State private var usedBytes: Int64?
    @State private var asksToDeleteAll = false
    /// The page of the web that is open.
    @State private var openPage: WebLink?

    var body: some View {
        GeometryReader { geo in
            List {
                Section("拍攝") {
                    delayRow
                    quickSaveRow
                    cameraRow
                    frameRateRow
                }
                Section {
                    NavigationLink { UsualReadingsPage(usual: $shownReadings) } label: { fact("分析後顯示", shownReadings.counts) }
                        .listRowBackground(Theme.card)
                } header: {
                    Text("骨架分析")
                } footer: {
                    Text("影片下方要顯示哪些部位的角度和速度。分析時也可以只為那一支影片另外選。")
                        .font(.footnote).foregroundStyle(Theme.inkSoft)
                }
                Section {
                    row {
                        Picker("外觀", selection: $appearance) {
                            ForEach(Appearance.allCases, id: \.self) { Text($0.name).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                } header: {
                    Text("外觀")
                } footer: {
                    Text("拍攝、播放和分析的畫面一律是黑底。")
                        .font(.footnote).foregroundStyle(Theme.inkSoft)
                }
                Section("片段") {
                    fact("數量", "\(store.clips.count) 個")
                    fact("占用空間", usedBytes?.formatted(.byteCount(style: .file)) ?? "計算中…")
                    Button("刪除全部片段", role: .destructive) { asksToDeleteAll = true }
                        .foregroundStyle(store.clips.isEmpty ? Theme.inkSoft : Theme.danger)
                        .disabled(store.clips.isEmpty)
                        .listRowBackground(Theme.card)
                }
                Section {
                    NavigationLink("問題回饋") { FeedbackPage() }
                        .listRowBackground(Theme.card)
                    policyRow
                    fact("版本", Bundle.main.version)
                } footer: {
                    InstituteLogo().padding(.top, 24)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .contentMargins(.horizontal, max(Theme.pageMargin, (geo.size.width - 640) / 2), for: .scrollContent)
        }
        .foregroundStyle(Theme.ink)
        .background(Theme.page.ignoresSafeArea())
        .navigationTitle("設定")
        .pageNavigationBar()
        .task {
            (backFormats, frontFormats) = await Self.readFormats()
        }
        .task(id: store.clips.map(\.id)) {
            usedBytes = await ClipStore.bytesUsed(in: ClipStore.clipsDirectory)
        }
        // An alert rather than a confirmation dialog: on iOS 26 a dialog opened by a
        // double tap stays on screen with buttons that no longer do anything.
        .alert("刪除全部 \(store.clips.count) 個片段？", isPresented: $asksToDeleteAll) {
            Button("取消", role: .cancel) {}
            Button("全部刪除", role: .destructive) { store.clips.forEach(store.delete) }
        } message: {
            Text("刪掉之後無法復原。資料夾會留著，已經存到相簿的影片不受影響。")
        }
        .webPage($openPage)
    }

    // MARK: - Recording

    private var delayRow: some View {
        let limits = CaptureScreenMath.delayRange(maxDelay: CaptureFormatPicker.longestDelay(for: recordingFPS))
        let shown = defaultDelay.clamped(to: limits)
        return row {
            LabeledContent("打開時的延遲") {
                Text("\(Int(shown)) 秒前").font(.timeFigures(20)).foregroundStyle(Theme.tint)
            }
            Slider(value: Binding(get: { shown }, set: { defaultDelay = $0 }), in: limits, step: 1) {
                Text("打開時的延遲")
            }
            // On the right is now, on the left the past, as on the capture screen.
            .environment(\.layoutDirection, .rightToLeft)
            .tint(Theme.tint)
            .id(limits)   // iOS 26 does not draw the dots again for other limits
            .accessibilityValue("\(Int(shown)) 秒前")
            HStack {
                Text("\(Int(limits.upperBound)) 秒前")
                Spacer()
                Text("\(Int(limits.lowerBound)) 秒前")
            }
            .noteStyle()
            .accessibilityHidden(true)
        }
    }

    private var quickSaveRow: some View {
        let window = CaptureFormatPicker.bufferSeconds(for: recordingFPS)
        return Picker("「儲存剛才」的長度", selection: Binding(get: { min(quickSaveSeconds, window) }, set: { quickSaveSeconds = $0 })) {
            ForEach(CaptureScreenMath.quickSaveLengths(window: window), id: \.self) { seconds in
                Text(seconds == window ? "全部（\(Int(seconds)) 秒）" : "\(Int(seconds)) 秒").tag(seconds)
            }
        }
        .tint(Theme.tint)
        .listRowBackground(Theme.card)
    }

    private var cameraRow: some View {
        row {
            Text("打開時的鏡頭")
            Picker("打開時的鏡頭", selection: $defaultCamera) {
                Text("後鏡頭").tag(AppSettings.Camera.back)
                Text("前鏡頭").tag(AppSettings.Camera.front)
            }
            .pickerStyle(.segmented)
        }
    }

    private var frameRateRow: some View {
        row {
            Text("錄影幀率")
            Picker("錄影幀率", selection: $recordingFPS) {
                ForEach(CaptureFormatPicker.offeredRates(cameras: [backFormats, frontFormats]), id: \.self) { fps in
                    Text("\(fps) fps").tag(fps)
                }
            }
            .pickerStyle(.segmented)
            Text(frameRateNote).noteStyle()
        }
    }

    private var frameRateNote: String {
        let use = switch recordingFPS {
        case 120: "適合揮棒、起跳這類很快的動作，裝置比較容易發熱。"
        case 60:  "適合較快的動作。"
        default:  "適合一般動作，裝置的負擔最小。"
        }
        let isFront = defaultCamera == AppSettings.Camera.front
        let formats = isFront ? frontFormats : backFormats
        let possible = CaptureFormatPicker.resolve(requestedFPS: recordingFPS, formats: formats).fps
        let limit = formats.isEmpty || possible >= recordingFPS ? ""
            : "\n這台裝置的\(isFront ? "前" : "後")鏡頭最高 \(possible) fps，拍攝時會自動改用。"
        return "\(use)可以往回看 \(Int(CaptureFormatPicker.bufferSeconds(for: recordingFPS))) 秒。\(limit)"
    }

    /// Asking the cameras takes a moment. It needs no permission.
    @concurrent nonisolated private static func readFormats() async -> ([CaptureFormatCandidate], [CaptureFormatCandidate]) {
        (CaptureFormatCandidate.all(of: .back), CaptureFormatCandidate.all(of: .front))
    }

    // MARK: - About the app

    private var policyRow: some View {
        Button { openPage = .privacyPolicy } label: {
            HStack {
                Text("隱私權政策").foregroundStyle(Theme.ink)
                Spacer()
                Image(systemName: "arrow.up.forward").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkSoft)
                    .accessibilityHidden(true)
            }
        }
        .listRowBackground(Theme.card)
    }

    // MARK: - Pieces

    private func row(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) { content() }
            .padding(.vertical, 6)
            .listRowBackground(Theme.card)
    }

    private func fact(_ name: String, _ value: String) -> some View {
        LabeledContent(name) { Text(value).foregroundStyle(Theme.inkSoft) }
            .listRowBackground(Theme.card)
    }
}

extension View {
    /// A few words below a setting.
    func noteStyle() -> some View {
        font(.footnote).foregroundStyle(Theme.inkSoft)
    }
}
