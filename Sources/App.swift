import AppKit
import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

@main
struct WorkbenchApp: App {
    @StateObject private var studio = Studio()
    @StateObject private var trendCenter = TrendCenter()
    @AppStorage(DeckFinish.preference) private var finish = DeckFinish.initial
    @Environment(\.openWindow) private var openWindow
    @FocusedValue(\.openProfessional) private var openProfessional
    @NSApplicationDelegateAdaptor(WorkbenchLifecycle.self) private var lifecycle
    var body: some Scene {
        Window("CueSpool", id: "workbench") {
            WorkbenchView(studio: studio, finish: $finish)
                .onAppear { lifecycle.studio = studio }
                .task { await trendCenter.pollLocalInbox() }
                .background { DeckWindow().frame(width: 1, height: 1) }
                .environment(\.deckFinish, finish)
        }
        .windowResizability(.contentSize)
        .defaultSize(width: WorkbenchView.homeWidth, height: WorkbenchView.homeHeight)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("外观") {
                Picker("机身外观", selection: $finish) {
                    ForEach(DeckFinish.allCases) { Text($0.title).tag($0) }
                }
            }
            CommandMenu("配乐") {
                Button("专业调整…") { openProfessional?() }
                    .keyboardShortcut("e", modifiers: .command)
                    .disabled(openProfessional == nil)
                Button("热门 BGM 追踪与查找…") { openWindow(id: "trends") }
                    .keyboardShortcut("t", modifiers: [.command, .shift])
            }
        }
        Window("热门 BGM 追踪与查找", id: "trends") {
            TrendPage(center: trendCenter, studio: studio, finish: $finish)
                .task { await trendCenter.pollLocalInbox() }
                .background { DeckWindow().frame(width: 1, height: 1) }
                .environment(\.deckFinish, finish)
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 780, height: 585)
        .windowResizability(.contentMinSize)
        Settings { CloudSettings() }
    }
}

private struct CloudSettings: View {
    @AppStorage(Studio.cloudCandidatesPreference) private var moreCandidates = false
    @State private var key = ""
    @State private var connected = false
    @State private var error: String?

    var body: some View {
        Form {
            Section("云端生成") {
                Text("使用 Stability 生成音乐和配图。点击生成时会发送文字描述并按服务费率扣除额度。")
                    .fixedSize(horizontal: false, vertical: true)
                SecureField(connected ? "输入新密钥可替换现有连接" : "Stability API 密钥", text: $key)
                    .accessibilityIdentifier("stability-key")
                HStack {
                    Button("保存到钥匙串") {
                        update {
                            try CloudKey.save(key)
                            key = ""
                            connected = true
                        }
                    }.disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if connected {
                        Button("断开连接") { update { try CloudKey.remove(); connected = false } }
                    }
                    Spacer()
                    Link("获取密钥", destination: URL(string: "https://platform.stability.ai/account/keys")!)
                    Link("查看费率", destination: URL(string: "https://platform.stability.ai/pricing")!)
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            Toggle("每项生成两个候选", isOn: $moreCandidates)
            Text("会增加等待时间和额度消耗。应用会筛除无效媒体，并按技术指标挑选一个。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(20).frame(width: 440)
        .onAppear { connected = CloudKey.read() != nil }
    }

    private func update(_ action: () throws -> Void) {
        do { try action(); error = nil }
        catch { self.error = error.localizedDescription }
    }
}

@MainActor
final class WorkbenchLifecycle: NSObject, NSApplicationDelegate {
    weak var studio: Studio?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if Bundle.main.bundleURL.pathExtension != "app" {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate()
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let studio, studio.busy else { return .terminateNow }
        studio.cancel()
        Task { @MainActor in
            while studio.busy { try? await Task.sleep(for: .milliseconds(60)) }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) { studio?.releaseSession() }
}
