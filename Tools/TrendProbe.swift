import Foundation

@main
struct TrendProbe {
    @MainActor
    static func main() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("bgm-trends-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let inbox = directory.appendingPathComponent("inbox.json")
        let center = TrendCenter(directory: directory)
        var first = TrendRecord(title: "Probe Midnight", artist: "Probe Artist", platform: .bilibili,
                                chart: "测试热歌榜 · 7 天", source: "https://m.bilibili.com/audio/au6789?share=web",
                                observedAt: .now.addingTimeInterval(-86_400), features: TrendFeatures(genre: .ambient, bpm: 78),
                                authorized: true, authorizationNote: "测试数据",
                                metrics: [.init(name: "榜单排名", value: "第14名", kind: .rank)])
        var second = first
        second.title = "Probe Midnight (Official Audio)"
        second.source = "https://www.bilibili.com/audio/au6789/?share=mobile"
        second.observedAt = .now.addingTimeInterval(-30)
        second.platformTrackID = "AU6789"
        second.metrics = [.init(name: "播放量", value: "2.3万", kind: .views)]
        second.features = TrendFeatures(genre: .ambient, bpm: 78, instrument: .piano)
        var correction = second
        correction.metrics = [.init(name: "播放量", value: "2.4万", kind: .views)]
        var otherPlatform = second
        otherPlatform.platform = .xiaohongshu
        otherPlatform.platformTrackID = nil
        otherPlatform.chart = "测试话题 · 24 小时"
        otherPlatform.source = "https://www.xiaohongshu.com/explore/601a87f50000000001000a07?fixture=note"
        otherPlatform.metrics = [.init(name: "话题热度", value: "1.8万", kind: .heat)]
        var share = otherPlatform
        share.source = "笔记分享 https://xhslink.com/a/testing，打开笔记"
        share.observedAt = .now.addingTimeInterval(-120)

        let encode = JSONEncoder()
        encode.dateEncodingStrategy = .iso8601
        let rows = [first, second, correction, otherPlatform, share]
        var inputs = try JSONSerialization.jsonObject(with: encode.encode(rows)) as! [[String: Any]]
        inputs[3]["observedAt"] = "2026-12-01T12:30:00+08:00"
        try JSONSerialization.data(withJSONObject: inputs).write(to: inbox)
        let poll = Task { await center.pollLocalInbox() }
        for _ in 0..<80 {
            if center.catalog.records.count == 5 { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        poll.cancel()
        precondition(center.catalog.tracks.count == 3)
        guard let bili = center.catalog.tracks.first(where: { $0.latest.platform == .bilibili }), bili.evidence.count == 3,
              let xhs = center.catalog.tracks.first(where: { $0.latest.observedTimeZone == "+08:00" }) else {
            throw TrendFailure.message("unexpected domestic timelines")
        }
        precondition(xhs.needsConfirmation && xhs.latest.observationTimeLabel == "2026-12-01 12:30:00 UTC+08:00")
        precondition(xhs.latest.normalizedEvidence == "https://www.xiaohongshu.com/discovery/item/601a87f50000000001000a07")
        precondition(xhs.latest.metrics?.first?.value == "1.8万" && xhs.latest.metrics?.first?.number == nil)
        precondition(bili.evidence.contains { $0.metrics?.first?.number == 23_000 })
        precondition(bili.evidence.contains { $0.metrics?.first?.number == 24_000 })
        precondition(center.catalog.records.allSatisfy { $0.intake == .file && $0.importName == "inbox.json" && $0.collectedAt != nil })
        precondition(center.catalog.records.contains { $0.source == "https://xhslink.com/a/testing" })
        try center.importFile(inbox)
        precondition(center.catalog.records.count == 5)
        var zoneMissing = inputs[0]
        zoneMissing["observedAt"] = "2026-12-01T12:30:00"
        let missingZone = directory.appendingPathComponent("missing-zone.json")
        try JSONSerialization.data(withJSONObject: [zoneMissing]).write(to: missingZone)
        do { try center.importFile(missingZone); throw TrendFailure.message("import accepted a timezone-less observation") }
        catch let error as TrendFailure { precondition(error.localizedDescription.contains("时区")) }
        precondition(center.catalog.records.count == 5)
        let id = try center.confirmSameTrack(bili.id, xhs.id)
        guard let track = center.catalog.tracks.first(where: { $0.id == id }) else { throw TrendFailure.message("missing confirmed group") }
        precondition(track.evidence.count == 4 && !track.needsConfirmation)
        var missingAuthorization = first
        missingAuthorization.authorized = false
        var additional = first
        additional.observedAt = .now.addingTimeInterval(-5)
        let invalid = directory.appendingPathComponent("unauthorized.json")
        try encode.encode([additional, missingAuthorization]).write(to: invalid)
        do { try center.importFile(invalid); throw TrendFailure.message("import accepted a denied row") }
        catch let error as TrendFailure { precondition(error.localizedDescription.contains("第 2 条") && error.localizedDescription.contains("有权")) }
        precondition(center.catalog.records.count == 5)
        let updatedID = try center.add([additional], joining: track.id)
        precondition(updatedID == id && center.catalog.records.count == 6)
        precondition(center.catalog.records.last?.intake == .manual)
        first.source = "https://user:secret@example.org"
        do {
            try center.add([first])
            throw TrendFailure.message("invalid source unexpectedly accepted")
        } catch let error as TrendFailure {
            precondition(error.localizedDescription.contains("HTTPS"))
        }
        let reopened = TrendCenter(directory: directory)
        precondition(reopened.catalog.records.count == 6 && reopened.catalog.tracks.count == 2)

        let legacyURL = directory.appendingPathComponent("legacy.json")
        let legacy = TrendRecord(title: "Old entry", artist: "Example", platform: .douyin, chart: "Fixture",
                                 source: "https://example.org/older", observedAt: .now.addingTimeInterval(-100), rank: 12, uses: 300)
        try TrendCatalog(records: [legacy]).save(legacyURL)
        let old = try TrendCatalog.load(legacyURL)
        precondition(old.records.first?.rank == 12 && old.records.first?.authorized == nil)
        precondition(old.tracks.first?.needsConfirmation == true)

        let studio = Studio(presetsURL: directory.appendingPathComponent("presets.json"), previewRoot: directory)
        studio.prompt = "Rainy night street scene"
        studio.seconds = 5
        let applied = studio.useTrendReference(track.features)
        precondition(applied && studio.bpm == 78 && studio.style == .ambient)
        precondition(studio.prompt.contains("Rainy night") && !studio.prompt.contains("Probe Artist") && !studio.prompt.contains("Probe Midnight"))
        studio.create()
        for _ in 0..<300 {
            if !studio.busy { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        precondition(studio.take != nil && studio.phase == .success)
        studio.releaseSession()

        let limited = Data(#"{"error":{"code":"maxlag","lag":9}}"#.utf8)
        do {
            _ = try FreeMusic.decode(limited, query: "ambient")
            throw TrendFailure.message("throttled response unexpectedly succeeded")
        } catch TrendFailure.limited { }

        let fixture = Data(#"""
        {"query":{"pages":[
          {"pageid":1,"title":"File:Review.ogg","categories":[{"title":"Category:License review needed (audio)"}],
            "imageinfo":[{"descriptionurl":"https://commons.wikimedia.org/wiki/File:Review.ogg","extmetadata":{
              "Artist":{"value":"Example Artist"},"LicenseShortName":{"value":"CC BY 4.0"},
              "LicenseUrl":{"value":"https://creativecommons.org/licenses/by/4.0/"},"AttributionRequired":{"value":"true"}}}]},
          {"pageid":2,"title":"File:Own work.ogg","imageinfo":[{"descriptionurl":"https://commons.wikimedia.org/wiki/File:Own_work.ogg",
            "extmetadata":{"LicenseShortName":{"value":"CC0"},"LicenseUrl":{"value":"http://creativecommons.org/publicdomain/zero/1.0/deed.en"}}}]}
        ]}}
        """#.utf8)
        let parsed = try FreeMusic.decode(fixture, query: "ambient")
        precondition(parsed.first { $0.id == 1 }?.rights == .pending)
        precondition(parsed.first { $0.id == 2 }?.rights == .cc0)

        await center.search(track.features.searchTerms)
        if center.candidates.filter({ $0.rights != .pending }).isEmpty {
            await center.search("ambient music")
        }
        let candidate = center.candidates.first { $0.rights != .pending }
        guard let candidate else { throw TrendFailure.message("No verified candidates from actual API. \(center.note ?? "")") }
        precondition(candidate.licenseURL?.host == "creativecommons.org" && candidate.page.host == "commons.wikimedia.org")
        precondition(candidate.rights == .cc0 || candidate.attribution != nil)
        let retained = center.candidates.map(\.id)
        await center.search("!!!")
        precondition(center.candidates.map(\.id) == retained)
        precondition(TrendCenter(directory: directory).candidates.map(\.id) == retained)
        print("Observed: two domestic platforms, original metrics, timezone, stable and manually confirmed identity, unauthorized batch rollback, legacy history, generator and live free lookup")
        for result in center.candidates {
            print("\(result.rights): \(result.title) [\(result.license)] \(result.page.absoluteString)")
        }
    }
}
