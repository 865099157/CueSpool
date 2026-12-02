import SwiftUI

private enum Depth: String, CaseIterable {
    case standard = "常用"
    case expert = "高级"
}

struct ProPage: View {
    @ObservedObject var studio: Studio
    @Binding var finish: DeckFinish
    let back: () -> Void
    @State private var depth: Depth = .standard
    @State private var name = ""
    @State private var nameOpen = false
    @State private var removal: UserPreset?
    @State private var sendPrompt = false
    @State private var promptForClaude = ""

    private var promptBinding: Binding<String> {
        Binding(get: { studio.editablePrompt }, set: { studio.editablePrompt = $0 })
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(deckLine)
            ScrollViewReader { scroller in
                ScrollView {
                    VStack(alignment: .leading, spacing: 15) {
                        presetSection.id("presets")
                        rhythmSection
                        briefSection
                        if studio.video != nil { videoSection }
                        outputSection
                        if depth == .expert { expertSection.id("expert") }
                    }.padding(.horizontal, 18).padding(.vertical, 14)
                }
                .onChange(of: depth) { _, next in
                    if next == .expert { scroller.scrollTo("expert", anchor: .bottom) }
                    else { scroller.scrollTo("presets", anchor: .top) }
                }
            }
            Divider().overlay(deckLine)
            toolbar
        }
        .sheet(isPresented: $nameOpen) { presetSheet }
        .sheet(item: $removal) { preset in removalSheet(preset) }
        .sheet(isPresented: $sendPrompt) { claudeSheet }
    }

    private var presetSheet: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("保存自定义预设").font(.headline)
            TextField("预设名称", text: $name)
                .textFieldStyle(.plain).padding(7).deckWell()
            Text("最多 40 字。同名预设会更新。").font(.caption).foregroundStyle(deckMuted)
            HStack {
                Spacer()
                Button("取消") { nameOpen = false }.keyboardShortcut(.cancelAction)
                Button("保存") { studio.savePreset(named: name); nameOpen = false }
                    .buttonStyle(KeyFace(emphasis: true, small: true))
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name.count > 40)
            }
        }.padding(18).frame(width: 350).deckSheet()
    }

    private func removalSheet(_ preset: UserPreset) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("移除此预设？").font(.headline)
            Text(preset.name).foregroundStyle(deckMuted)
            HStack {
                Spacer()
                Button("取消") { removal = nil }.keyboardShortcut(.cancelAction)
                Button("移除", role: .destructive) { studio.deletePreset(preset); removal = nil }
                    .buttonStyle(KeyFace(emphasis: true, small: true))
            }
        }.padding(18).frame(width: 350).deckSheet()
    }

    private var claudeSheet: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("使用 Claude 改写提示词？").font(.headline)
            Text("将配乐描述与参数发送至 Anthropic，按账户费率计费。视频和音轨留在本机。")
                .foregroundStyle(deckMuted).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("取消") { sendPrompt = false }.keyboardShortcut(.cancelAction)
                Button("发送提示词") { sendPrompt = false; studio.refinePrompt(promptForClaude) }
                    .buttonStyle(KeyFace(emphasis: true, small: true))
            }
        }.padding(18).frame(width: 390).deckSheet()
    }

    private var header: some View {
        HStack(spacing: 9) {
            Button(action: back) { Label("返回", systemImage: "chevron.left") }
                .buttonStyle(KeyFace(small: true))
                .accessibilityIdentifier("return-to-player")
            Text("专业调整").font(.system(size: 18, weight: .semibold))
                .foregroundStyle(finish.palette.nameplateInk)
            Spacer()
            FinishMenu(selection: $finish)
            ChoiceBar(selection: depth, choices: Depth.allCases, name: \.rawValue) { depth = $0 }
                .frame(width: 128)
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
    }

    private var presetSection: some View {
        section("整体风格与预设", icon: "waveform") {
            HStack(spacing: 7) {
                Menu {
                    MusicStyleItems(presets: studio.presets, automatic: studio.mode == .text, choose: studio.selectMusicStyle)
                } label: {
                    Text(studio.mode == .text && studio.textStyleChoice == .automatic ? "自动推荐" : studio.baselineName)
                        .lineLimit(1)
                }
                    .menuStyle(.borderlessButton).accessibilityLabel("选择配乐预设")
                    .help(studio.style.profile.details)
                Spacer()
                if studio.presetModified {
                    Text("已修改").font(.system(size: 11)).foregroundStyle(deckAmber)
                }
                Button("重置到预设") { studio.applyRecipe(studio.baseline) }
                    .buttonStyle(TextKey()).disabled(!studio.presetModified)
            }.disabled(studio.working)
            Divider()
            HStack(spacing: 6) {
                Button { name = ""; nameOpen = true } label: { Label("另存预设", systemImage: "plus") }
                Button("导入 JSON", action: studio.importPreset)
                Button("导出 JSON") { studio.exportPreset(named: studio.baselineName) }
                Spacer()
                if !studio.presets.isEmpty {
                    Menu("管理") {
                        ForEach(studio.presets) { preset in Button(preset.name) { removal = preset } }
                    }.menuStyle(.borderlessButton).fixedSize()
                        .help("选择要移除的预设")
                }
            }
            .buttonStyle(KeyFace(small: true)).disabled(studio.working)
        }
    }

    private var rhythmSection: some View {
        section("节奏与结构", icon: "metronome") {
            number("目标 BPM", value: $studio.bpm, range: Recipe.tempos, defaultValue: studio.baseline.bpm)
            Divider()
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("循环收尾").font(.system(size: 12, weight: .medium))
                    Text("开启或关闭 · 预设为\(studio.baseline.loop ? "开" : "关")")
                        .font(.system(size: 10)).foregroundStyle(deckMuted)
                }
                Spacer()
                Toggle("循环收尾", isOn: $studio.loop).toggleStyle(.switch).labelsHidden().controlSize(.small)
                    .accessibilityLabel("循环收尾")
                reset { studio.loop = studio.baseline.loop }
                    .disabled(studio.loop == studio.baseline.loop)
            }
        }.disabled(studio.working)
    }

    private var briefSection: some View {
        section(studio.mode == .text ? "配乐说明" : "已提取的画面要素", icon: "text.alignleft") {
            TextEditor(text: promptBinding).font(.system(size: 12)).scrollContentBackground(.hidden)
                .padding(6).frame(height: 66)
                .deckWell(Color.black.opacity(0.46), radius: 6)
                .accessibilityLabel("编辑完整配乐说明").disabled(studio.working)
            if studio.editablePrompt.utf8.count > 4_000 {
                Text("配乐说明太长，请缩短一些。")
                    .font(.system(size: 10)).foregroundStyle(deckError)
            }
        }
    }

    private var videoSection: some View {
        section("视频叠加试听", icon: "film") {
            if let video = studio.video {
                HStack {
                    Text(video.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("移除", action: studio.removeVideo).buttonStyle(TextKey()).disabled(studio.working)
                }.font(.system(size: 11)).foregroundStyle(deckMuted)
                VideoSurface(player: studio.player)
                    .frame(height: 142).clipShape(RoundedRectangle(cornerRadius: 8))
                if studio.take != nil {
                    let maximum = max(0.01, video.seconds - 0.1)
                    SliderRow(title: "视频试听起点", detail: String(format: "0–%.1f 秒 · 默认 0", maximum),
                              value: $studio.videoStart, upper: maximum, display: String(format: "%.1f 秒", studio.videoStart),
                              reset: { studio.videoStart = 0; studio.refreshPlayback() },
                              ended: studio.refreshPlayback)
                    SliderRow(title: "试听 BGM 音量", detail: "0–100% · 默认 30%", value: $studio.volume, upper: 1,
                              display: "\(Int(studio.volume * 100))%",
                              reset: { studio.volume = 0.30; studio.refreshPlayback() },
                              ended: studio.refreshPlayback)
                }
            }
        }
    }

    private var outputSection: some View {
        section("时长与输出", icon: "waveform.path") {
            number("生成时长（秒）", value: $studio.seconds, range: Recipe.duration, defaultValue: studio.baseline.seconds)
            Divider()
            HStack {
                Text("导出 WAV").font(.system(size: 12, weight: .medium))
                Spacer()
                Text("生成音轨 · 不含视频原声").font(.system(size: 10)).foregroundStyle(deckMuted)
            }
            versions
        }.disabled(studio.working)
    }

    private var versions: some View {
        VStack(alignment: .leading, spacing: 7) {
            if !studio.history.takes.isEmpty {
                Divider()
                if studio.video == nil, let take = studio.take { WaveStrip(peaks: take.peaks) }
                HStack {
                    Text("版本对比").font(.system(size: 11, weight: .semibold))
                    Spacer()
                    Button("清理试听", action: studio.clearTakes).buttonStyle(TextKey()).disabled(studio.busy)
                }
                ForEach(Array(studio.history.takes.enumerated()), id: \.element.id) { index, take in
                    HStack(spacing: 7) {
                        Button {
                            studio.select(take)
                        } label: {
                            Label(index == 0 ? "A" : "B", systemImage: take.id == studio.take?.id ? "largecircle.fill.circle" : "circle")
                        }.buttonStyle(KeyFace(small: true, selected: take.id == studio.take?.id))
                            .accessibilityAddTraits(take.id == studio.take?.id ? .isSelected : [])
                            .accessibilityLabel(index == 0 ? "试听最新版本 A" : "试听上一版 B")
                        Text("\(take.request.style.rawValue) · \(take.request.bpm) BPM · \(clock(take.duration))")
                            .font(.system(size: 11)).foregroundStyle(deckMuted).lineLimit(1)
                            .help("版本 \(take.id.uuidString.prefix(8)) · \(take.request.style.profile.details)")
                        Spacer(minLength: 4)
                        Button("恢复参数") { studio.loadSettings(take) }.buttonStyle(TextKey())
                    }
                }
            }
        }
    }

    private var expertSection: some View {
        section("高级选项", icon: "slider.horizontal.3") {
            Toggle("固定随机种子", isOn: $studio.fixedSeed)
            if studio.fixedSeed {
                number("固定种子", value: $studio.seed, range: Recipe.seeds, defaultValue: studio.baseline.seed)
            }
            if studio.fixedSeed {
                Text("固定种子会发送给云端，便于比较相同参数的结果。")
                    .font(.system(size: 10)).foregroundStyle(deckMuted)
            }
            Divider()
            HStack {
                Text("云端生成").font(.system(size: 12, weight: .medium))
                Spacer()
                SettingsLink { Text("服务设置…") }
            }
            Divider()
            HStack {
                Button(studio.polishing ? "Claude 改写中…" : "Claude 改写") {
                    promptForClaude = studio.envelope.modelPrompt
                    sendPrompt = true
                }
                .disabled(studio.polishing || studio.envelope.prompt.isEmpty || studio.envelope.prompt.utf8.count > 4000)
            }.buttonStyle(KeyFace(small: true))
        }.disabled(studio.working)
    }

    private var toolbar: some View {
        VStack(alignment: .leading, spacing: 4) {
            StatusLine(studio: studio)
            HStack(spacing: 8) {
                Button {
                    if studio.working { studio.cancel() }
                    else if studio.canRetryGeneration { studio.retryGeneration() }
                    else { studio.create() }
                } label: {
                    Label(studio.working ? "取消" : studio.canRetryGeneration ? "重试" : "生成", systemImage: studio.working ? "stop.fill" : "waveform.badge.plus")
                }.buttonStyle(KeyFace(emphasis: true)).disabled(!studio.working && !studio.canGenerate && !studio.canRetryGeneration)
                    .keyboardShortcut(.return, modifiers: .command)
                if studio.take != nil || studio.video != nil {
                    Button {
                        studio.togglePlay()
                    } label: {
                        Label(studio.playing ? "暂停" : "试听", systemImage: studio.playing ? "pause.fill" : "play.fill")
                    }.buttonStyle(KeyFace())
                }
                Spacer()
                Button {
                    studio.exportTake()
                } label: {
                    Label("导出 WAV", systemImage: "arrow.down.to.line")
                }.buttonStyle(KeyFace())
                    .disabled(studio.take == nil || studio.working)
                    .accessibilityIdentifier("export-wav")
                    .keyboardShortcut("s", modifiers: .command)
            }
        }.padding(8).deckWell(deckDisplay).padding(.horizontal, 18).padding(.vertical, 8)
    }

    private func number(_ title: String, value: Binding<Int>, range: ClosedRange<Int>, defaultValue: Int) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 12, weight: .medium))
                Text("\(range.lowerBound)–\(range.upperBound) · 预设 \(defaultValue)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(range.contains(value.wrappedValue) ? deckMuted : deckError)
            }
            Spacer()
            TextField(title, value: value, format: .number.grouping(.never))
                .textFieldStyle(.plain).multilineTextAlignment(.trailing)
                .font(.system(size: 12, design: .monospaced))
                .padding(.horizontal, 7).frame(width: 102, height: 25).deckWell()
                .accessibilityLabel(title)
                .onSubmit { value.wrappedValue = min(range.upperBound, max(range.lowerBound, value.wrappedValue)) }
            reset { value.wrappedValue = defaultValue }.disabled(value.wrappedValue == defaultValue)
        }
    }

    private func reset(_ action: @escaping () -> Void) -> some View {
        Button("重置", action: action).buttonStyle(TextKey())
    }

    private func section<Content: View>(_ title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon)
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(finish.palette.nameplateInk)
            VStack(alignment: .leading, spacing: 8, content: content)
                .padding(11).frame(maxWidth: .infinity, alignment: .leading)
                .deckWell(finish.palette.tray)
        }
    }
}

private struct SliderRow: View {
    let title: String
    let detail: String
    @Binding var value: Double
    let upper: Double
    let display: String
    let reset: () -> Void
    let ended: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 12, weight: .medium))
                Text(detail).font(.system(size: 10)).foregroundStyle(deckMuted)
            }
            Spacer()
            Slider(value: $value, in: 0...upper, onEditingChanged: { if !$0 { ended() } })
                .accessibilityLabel(title).frame(maxWidth: 165)
            Text(display).font(.system(size: 11, design: .monospaced)).frame(width: 66, alignment: .trailing)
            Button("重置", action: reset).buttonStyle(TextKey())
        }
    }
}

private struct WaveStrip: View {
    let peaks: [Float]
    var body: some View {
        Canvas { context, size in
            guard !peaks.isEmpty else { return }
            let step = size.width / CGFloat(peaks.count)
            let reference = max(0.001, peaks.max() ?? 1)
            for (index, value) in peaks.enumerated() {
                let height = max(2, CGFloat(value / reference) * size.height * 0.65)
                let rect = CGRect(x: (CGFloat(index) + 0.5) * step, y: (size.height - height) / 2,
                                  width: max(1, step * 0.46), height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(deckAmber.opacity(0.64)))
            }
        }.padding(.horizontal, 8).frame(height: 35)
            .deckWell(deckDisplay)
            .accessibilityLabel("当前试听波形")
    }
}
