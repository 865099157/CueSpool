import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class TrendCenter: ObservableObject {
    private struct SearchSnapshot: Codable {
        let query: String
        let candidates: [FreeCandidate]
    }

    @Published private(set) var catalog = TrendCatalog()
    @Published private(set) var candidates: [FreeCandidate] = []
    @Published private(set) var searching = false
    @Published private(set) var searchedQuery = ""
    @Published private(set) var note: String?
    private var retryAt: Date?
    private var inboxDate: Date?
    private let directory: URL
    private var store: URL { directory.appendingPathComponent("observations.json") }
    private var searchStore: URL { directory.appendingPathComponent("last-search.json") }

    init(directory: URL = TrendCatalog.directory) {
        self.directory = directory
        do { catalog = try TrendCatalog.load(store) }
        catch { note = "无法读取本地观察记录。原文件已保留。"; readOnly = true }
        if let data = try? TrendCatalog.read(searchStore), let saved = try? JSONDecoder().decode(SearchSnapshot.self, from: data) {
            candidates = Array(saved.candidates.prefix(12))
            searchedQuery = saved.query
        }
    }

    private var readOnly = false

    @discardableResult
    func add(_ rows: [TrendRecord], origin: String = "手动观察", intake: TrendIntake = .manual,
             importName: String? = nil, joining trackID: String? = nil) throws -> String? {
        guard !readOnly else { throw TrendFailure.message("本地记录需要先恢复读取。") }
        var updated = catalog
        let count = try updated.merge(rows, intake: intake, importName: importName, joining: trackID)
        if count > 0 {
            updated.report("\(origin)：写入 \(count) 条观察")
            try updated.save(store)
            catalog = updated
        }
        note = count > 0 ? "已记录 \(count) 条观察。" : "来源文件与已有观察一致。"
        guard count > 0, let latestID = updated.records.last?.id else { return trackID }
        return updated.tracks.first { track in track.evidence.contains { $0.id == latestID } }?.id
    }

    func confirmSameTrack(_ first: String, _ second: String) throws -> String {
        guard !readOnly else { throw TrendFailure.message("本地记录需要先恢复读取。") }
        var updated = catalog
        let id = try updated.confirmSameTrack(first, second)
        updated.report("手动确认同曲，历史观察均保留")
        try updated.save(store)
        catalog = updated
        note = "已归入同一曲目，历史观察均保留。"
        return id
    }

    func importFile(_ url: URL, origin: String = "本地导入") throws {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        try add(TrendCatalog.importJSON(url), origin: origin, intake: .file, importName: url.lastPathComponent)
    }

    func pollLocalInbox() async {
        while !Task.isCancelled {
            let inbox = directory.appendingPathComponent("inbox.json")
            if let stamp = try? inbox.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
               stamp != inboxDate {
                inboxDate = stamp
                do { try importFile(inbox, origin: "定时读取本地文件") }
                catch let error as TrendFailure { logFailure("本地榜单未导入。\(error.localizedDescription) 历史已保留。") }
                catch { logFailure("本地榜单文件格式无效。已保留历史记录。") }
            }
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
        }
    }

    func search(_ value: String, excluding original: TrendRecord? = nil) async {
        guard !searching else { return }
        guard value.utf8.count <= 512 else { note = "请缩短检索词。已保留上次结果。"; return }
        if let retryAt, retryAt > .now {
            note = TrendFailure.limited(retryAt).localizedDescription
            return
        }
        searching = true
        note = nil
        defer { searching = false }
        do {
            let results = try await FreeMusic.search(value)
            candidates = results.filter { result in
                guard let original else { return true }
                return result.title.compare(original.title, options: [.caseInsensitive, .widthInsensitive]) != .orderedSame
            }
            searchedQuery = value
            note = candidates.isEmpty ? "没有找到合适的候选。可减少标签后再查。" : nil
            do {
                let snapshot = SearchSnapshot(query: value, candidates: candidates)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try JSONEncoder().encode(snapshot).write(to: searchStore, options: .atomic)
            } catch { logFailure("可查看本次结果，暂时无法保存查询记录。") }
        } catch let error as TrendFailure {
            if case .limited(let date) = error { retryAt = date }
            logFailure(error.localizedDescription + " 已保留上次结果。")
        } catch {
            logFailure("免费曲库暂不可达。已保留上次结果，可稍后重试。")
        }
    }

    func logFailure(_ message: String) {
        note = message
        catalog.report(message)
        if !readOnly { try? catalog.save(store) }
    }
}

private enum TrendTab: String, CaseIterable, Identifiable {
    case trends = "热门追踪", finder = "免费 BGM 查找"
    var id: String { rawValue }
}

struct TrendPage: View {
    @ObservedObject var center: TrendCenter
    @ObservedObject var studio: Studio
    @Binding var finish: DeckFinish
    @Environment(\.openWindow) private var openWindow
    @State private var tab: TrendTab = .trends
    @State private var selected: String?
    @State private var draft = TrendRecord()
    @State private var editOpen = false
    @State private var joining: String?
    @State private var mergeFrom: String?
    @State private var mergeWith = ""
    @State private var mergeOpen = false
    @State private var importOpen = false
    @State private var showLog = false
    @State private var query = ""

    init(center: TrendCenter, studio: Studio, finish: Binding<DeckFinish>, showFinder: Bool = false) {
        self.center = center
        self.studio = studio
        _finish = finish
        _tab = State(initialValue: showFinder ? .finder : .trends)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("曲库").font(.system(size: 17, weight: .bold)).tracking(1)
                    .foregroundStyle(finish.palette.nameplateInk)
                Spacer()
                ChoiceBar(selection: tab, choices: TrendTab.allCases, name: \.rawValue) { tab = $0 }
                    .frame(width: 250)
                FinishMenu(selection: $finish)
            }.padding(.horizontal, 12).padding(.vertical, 9)
            Group {
                if tab == .trends { trends } else { finder }
            }.deckWell(finish.palette.tray, radius: 8).padding(.horizontal, 12)
            HStack {
                Text(center.note ?? "热门原曲仅作参考。免费候选需按每个文件的许可使用。")
                    .font(.caption).lineLimit(2).accessibilityAddTraits(.updatesFrequently)
                Spacer()
                Button("来源与日志") { showLog = true }
            }.padding(7).deckWell(deckDisplay).padding(12)
        }
        .frame(minWidth: 690, minHeight: 520)
        .sheet(isPresented: $editOpen) {
            TrendEditor(initial: draft) { row in
                if let id = try center.add([row], joining: joining) { selected = id }
            }
        }
        .fileImporter(isPresented: $importOpen, allowedContentTypes: [.json]) { result in
            do { try center.importFile(result.get()) }
            catch let error as CocoaError where error.code == .userCancelled { }
            catch let error as TrendFailure { center.logFailure("未导入。\(error.localizedDescription) 历史已保留。") }
            catch { center.logFailure("导入失败。请检查 JSON 格式，已有观察仍可用。") }
        }
        .sheet(isPresented: $showLog) { sources }
        .sheet(isPresented: $mergeOpen) { mergePicker }
        .foregroundStyle(deckInk).tint(deckAmber)
        .buttonStyle(KeyFace(small: true))
        .background(DeckShell(usesWindowMaterial: true))
    }

    private var trends: some View {
        let tracks = center.catalog.tracks
        return VStack(spacing: 0) {
            HStack {
                Button("添加观察", systemImage: "plus") { draft = TrendRecord(); joining = nil; editOpen = true }
                Button("导入 JSON", systemImage: "square.and.arrow.down") { importOpen = true }
                Spacer()
                Text("手动记录或授权文件").font(.caption).foregroundStyle(.secondary)
            }.padding(12)
            Divider()
            if tracks.isEmpty {
                ContentUnavailableView("还没有观察记录", systemImage: "chart.line.uptrend.xyaxis",
                                       description: Text("添加一个视频或榜单链接，填入你观察到的曲目、热度和风格。"))
            } else {
                HSplitView {
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(tracks) { item in
                                let isSelected = item.id == (selected ?? tracks.first?.id)
                                Button { selected = item.id } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.latest.title).lineLimit(1)
                                        Text([item.latest.platform.rawValue, item.latest.artist.isEmpty ? nil : item.latest.artist,
                                              item.needsConfirmation ? "同曲待确认" : nil].compactMap { $0 }.joined(separator: " · "))
                                            .font(.caption).lineLimit(1)
                                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 7)
                                }
                                .buttonStyle(KeyFace(transport: true, selected: isSelected))
                                .accessibilityAddTraits(isSelected ? .isSelected : [])
                            }
                        }.padding(8)
                    }
                    .background(deckRecess.opacity(0.70))
                    .frame(minWidth: 175, idealWidth: 200, maxWidth: 245)
                    if let track = tracks.first(where: { $0.id == selected }) ?? tracks.first {
                        ScrollView { trackDetail(track).padding(15) }.frame(minWidth: 420)
                    }
                }
            }
        }
    }

    private func trackDetail(_ track: TrendTrack) -> some View {
        let latest = track.latest
        let features = track.features
        return VStack(alignment: .leading, spacing: 12) {
            Text(latest.title).font(.title3.bold()).textSelection(.enabled)
            Text(latest.artist.isEmpty ? "艺人未标明" : latest.artist).foregroundStyle(.secondary)
            if track.needsConfirmation {
                Text(TrendLinks.isShort(latest.source) ? "短链按原样保存。可补录曲目 ID，或手动确认同曲。" : "当前没有足以确认同曲的链接或 ID。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Button("追加同曲观察") {
                    draft = latest
                    draft.features = track.evidence.contains { $0.authorized == true } ? features : latest.features
                    draft.observedAt = .now
                    draft.rank = nil
                    draft.uses = nil
                    draft.metrics = []
                    joining = track.id
                    editOpen = true
                }
                Button("手动确认同曲") { mergeFrom = track.id; mergeWith = ""; mergeOpen = true }
                    .disabled(center.catalog.tracks.count < 2)
                Spacer()
                if let link = latest.sourceURL { Link("打开来源", destination: link) }
            }
            Divider()
            Text("热度依据").font(.headline)
            Text("保留各平台原始口径与数值").font(.caption).foregroundStyle(.secondary)
            LazyVStack(alignment: .leading, spacing: 8) {
                ForEach(track.evidence) { observation in observationView(observation) }
            }
            Divider()
            Text("声音特征").font(.headline)
            Text(features.rows.map { "\($0.0) \($0.1 ?? "未知")" }.joined(separator: " · "))
                .font(.callout).textSelection(.enabled)
            if let preview = features.generationPrompt { Text(preview).font(.caption).foregroundStyle(.secondary) }
            HStack {
                Button("应用到生成器") {
                    if studio.useTrendReference(features) { openWindow(id: "workbench") }
                }.disabled(features.generationPrompt == nil || studio.working)
                Button("找免费替代") {
                    query = features.searchTerms
                    tab = .finder
                    Task { await center.search(query, excluding: latest) }
                }.disabled(features.searchTerms.isEmpty || center.searching)
            }
            if features.searchTerms.isEmpty { Text("补录风格、情绪或乐器后可查找替代。 ").font(.caption).foregroundStyle(.secondary) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func observationView(_ observation: TrendRecord) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text([observation.platform.rawValue, observation.chart.isEmpty ? nil : observation.chart, observation.observationTimeLabel]
                .compactMap { $0 }.joined(separator: " · "))
            Text("\(observation.intakeLabel) · \(observation.authorized == true ? "有权使用（录入时确认）" : "授权未记录")")
                .foregroundStyle(.secondary)
            if let basis = observation.authorizationNote, !basis.isEmpty { Text(basis).foregroundStyle(.secondary) }
            ForEach(Array((observation.metrics ?? []).enumerated()), id: \.offset) { _, metric in
                Text("\(metric.name)：\(metric.value)  ·  映射为\(metric.kind.rawValue)\(metric.number.map { " \($0.formatted())" } ?? "")")
            }
            if let rank = observation.rank { Text("旧记录名次 \(rank) · 原始指标名未记录") }
            if let uses = observation.uses { Text("旧记录使用量 \(uses) · 原始指标名未记录") }
            HStack {
                if let collected = observation.collectedAt { Text("收录 \(collected.formatted(date: .abbreviated, time: .shortened))") }
                if let link = observation.sourceURL { Link("打开原始依据", destination: link) }
            }.foregroundStyle(.secondary)
        }.font(.caption).textSelection(.enabled)
    }

    private var mergePicker: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("手动确认同曲").font(.headline)
            Text("请选择你已确认是同一版本的条目。两边的观察时间、来源和指标会保留。")
            Picker("合并对象", selection: $mergeWith) {
                Text("选择条目").tag("")
                ForEach(center.catalog.tracks.filter { $0.id != mergeFrom }) { item in
                    Text("\(item.latest.title) · \(item.latest.platform.rawValue) · \(item.latest.observationTimeLabel)").tag(item.id)
                }
            }
            HStack {
                Spacer()
                Button("取消") { mergeOpen = false }.keyboardShortcut(.cancelAction)
                Button("确认是同曲") {
                    guard let mergeFrom else { return }
                    do { selected = try center.confirmSameTrack(mergeFrom, mergeWith); mergeOpen = false }
                    catch { center.logFailure(error.localizedDescription); mergeOpen = false }
                }.disabled(mergeWith.isEmpty).keyboardShortcut(.defaultAction)
            }
        }.padding(18).frame(width: 530).deckSheet()
    }

    private var finder: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                TextField("例如 ambient piano 或 acoustic guitar", text: $query)
                    .textFieldStyle(.plain).padding(.horizontal, 8).frame(height: 27)
                    .deckWell()
                    .onSubmit { requestSearch() }
                Button("查找", action: requestSearch)
                    .buttonStyle(KeyFace(emphasis: true, small: true))
                    .disabled(center.searching || query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }.padding(12)
            if center.searching { ProgressView().controlSize(.small).padding(.horizontal, 12) }
            if !center.searchedQuery.isEmpty {
                Text("Wikimedia Commons · 查询 \(center.searchedQuery) · 相近程度按标题与描述排序")
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 12).padding(.bottom, 8)
            }
            Divider()
            if center.candidates.isEmpty {
                ContentUnavailableView("查找可授权配乐", systemImage: "music.note.list",
                                       description: Text("输入关键词，或从热门观察带入风格标签。"))
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(center.candidates) { candidate in
                            HStack(alignment: .top, spacing: 9) {
                                Image(systemName: "music.note")
                                    .font(.system(size: 18)).foregroundStyle(deckAmber)
                                    .frame(width: 36, height: 32).deckWell(.black.opacity(0.4))
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(candidate.title).font(.headline).textSelection(.enabled)
                                    if !candidate.artist.isEmpty { Text(candidate.artist).font(.caption).foregroundStyle(deckMuted) }
                                    Text("\(candidate.license) · \(candidate.rights.text)").font(.subheadline)
                                        .foregroundStyle(candidate.rights == .pending ? deckError : deckAmber)
                                    if !candidate.matched.isEmpty {
                                        Text("文字匹配 \(candidate.matched.joined(separator: " · "))")
                                            .font(.caption).foregroundStyle(deckMuted)
                                    }
                                    HStack {
                                        Link("文件页与试听", destination: candidate.page)
                                        if let link = candidate.licenseURL { Link("许可原文", destination: link) }
                                        if let attribution = candidate.attribution {
                                            Button("复制署名") {
                                                NSPasteboard.general.clearContents()
                                                NSPasteboard.general.setString(attribution, forType: .string)
                                            }
                                        }
                                        Text(candidate.verifiedAt.formatted(date: .abbreviated, time: .omitted))
                                            .foregroundStyle(deckMuted)
                                    }.font(.caption)
                                }
                                Spacer(minLength: 0)
                            }.padding(9).frame(maxWidth: .infinity, alignment: .leading).deckWell()
                        }
                    }.padding(9)
                }
            }
        }
    }

    private func requestSearch() {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        Task { await center.search(query) }
    }

    private var sources: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("来源与日志").font(.headline)
            Text("小红书、哔哩哔哩、抖音、TikTok、YouTube 支持手动录入及授权 JSON。应用每分钟检查本地文件。链接只在你点击时由浏览器打开。")
            Text(TrendCatalog.directory.appendingPathComponent("inbox.json").path).font(.caption).textSelection(.enabled)
            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(center.catalog.activity.enumerated()), id: \.offset) { _, event in Text(event).font(.caption) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: 160)
            Button("完成") { showLog = false }.keyboardShortcut(.defaultAction)
        }.padding(18).frame(width: 475).deckSheet()
    }
}

private struct TrendEditor: View {
    private struct MetricDraft: Identifiable {
        let id = UUID()
        var metric: TrendMetric
    }

    @Environment(\.dismiss) private var dismiss
    @State private var draft: TrendRecord
    @State private var authorized = false
    @State private var authorizationNote: String
    @State private var zoneOffset: String
    @State private var musicID: String
    @State private var officialTrackLink: Bool
    @State private var metrics: [MetricDraft]
    @State private var error: String?
    let save: (TrendRecord) throws -> Void

    init(initial: TrendRecord, save: @escaping (TrendRecord) throws -> Void) {
        _draft = State(initialValue: initial)
        _authorizationNote = State(initialValue: initial.authorizationNote ?? "")
        _zoneOffset = State(initialValue: initial.observedTimeZone ?? TrendClock.offset(for: initial.observedAt))
        _musicID = State(initialValue: initial.platformTrackID ?? "")
        _officialTrackLink = State(initialValue: initial.officialTrackLink == true)
        _metrics = State(initialValue: (initial.metrics ?? []).map { MetricDraft(metric: $0) })
        self.save = save
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("记录热门配乐观察").font(.headline)
            Form {
                Section("来源与使用权") {
                    Picker("平台", selection: $draft.platform) { ForEach(TrendPlatform.allCases) { Text($0.rawValue).tag($0) } }
                    TextField("来源 HTTPS 链接", text: $draft.source)
                    Toggle("已确认有权记录或导入这些数据", isOn: $authorized)
                    TextField("授权依据（可选）", text: $authorizationNote)
                }
                Section("曲目信息与时间") {
                    TextField("曲名", text: $draft.title)
                    TextField("艺人（可选）", text: $draft.artist)
                    TextField("平台曲目 ID（可选）", text: $musicID)
                    if [.douyin, .tiktok, .youtube].contains(draft.platform) {
                        Toggle("来源链接指向已确认的单曲页面", isOn: $officialTrackLink)
                    }
                    TextField("观察时区（例如 +08:00）", text: $zoneOffset)
                    DatePicker("观察时间", selection: $draft.observedAt, in: ...Date.now)
                        .environment(\.timeZone, TrendClock.zone(zoneOffset) ?? .current)
                }
                Section("原始指标") {
                    TextField("榜单、地区、周期或统计口径", text: $draft.chart)
                    ForEach($metrics) { $row in
                        VStack(alignment: .leading, spacing: 6) {
                            TextField("原始指标名（例如 播放量）", text: $row.metric.name)
                            TextField("原始数值（例如 2.3万）", text: $row.metric.value)
                            Picker("映射到", selection: $row.metric.kind) {
                                ForEach(TrendMetricKind.allCases) { Text($0.rawValue).tag($0) }
                            }
                            let id = row.id
                            Button("移除此项") { metrics.removeAll { $0.id == id } }
                        }
                    }
                    Button("添加原始指标", systemImage: "plus") { metrics.append(MetricDraft(metric: TrendMetric())) }
                        .disabled(metrics.count >= 6)
                }
                Section("配乐特征（可选）") {
                    optional("风格", selection: $draft.features.genre, items: TrendGenre.allCases)
                    TextField("BPM（20–300）", value: $draft.features.bpm, format: .number)
                    Picker("调性", selection: $draft.features.key) {
                        Text("未知").tag(nil as String?)
                        ForEach(TrendFeatures.keys, id: \.self) { Text($0).tag(Optional($0)) }
                    }
                    optional("情绪", selection: $draft.features.mood, items: TrendMood.allCases)
                    optional("主要乐器", selection: $draft.features.instrument, items: TrendInstrument.allCases)
                    optional("结构", selection: $draft.features.structure, items: TrendStructure.allCases)
                    TextField("参考时长（秒）", value: $draft.features.seconds, format: .number)
                    optional("原参考人声", selection: $draft.features.vocals, items: TrendVocals.allCases)
                }
            }.formStyle(.grouped).scrollContentBackground(.hidden).deckWell()
            if let error { Text(error).foregroundStyle(deckError) }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    var item = draft
                    item.authorized = authorized
                    item.authorizationNote = authorizationNote.isEmpty ? nil : authorizationNote
                    item.observedTimeZone = zoneOffset.trimmingCharacters(in: .whitespacesAndNewlines)
                    item.platformTrackID = musicID
                    item.officialTrackLink = officialTrackLink ? true : nil
                    item.metrics = metrics.map(\.metric)
                    do { try save(item); dismiss() }
                    catch { self.error = error.localizedDescription }
                }.buttonStyle(KeyFace(emphasis: true, small: true))
                    .disabled(!authorized).keyboardShortcut(.defaultAction)
            }
        }.padding(18).frame(width: 485, height: 590).deckSheet()
    }

    private func optional<Value: RawRepresentable & Hashable>(_ label: String, selection: Binding<Value?>,
                                                               items: [Value]) -> some View where Value.RawValue == String {
        Picker(label, selection: selection) {
            Text("未知").tag(nil as Value?)
            ForEach(items, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
        }
    }
}
