import SwiftUI

struct BriefOptionsPanel: View {
    @ObservedObject var studio: Studio
    @Environment(\.dismiss) private var dismiss
    let redo: Bool
    let submit: (BriefRevision, BriefStyleChoice, CoverChoice) -> Void

    @State private var revision: BriefRevision = .both
    @State private var style: BriefStyleChoice
    @State private var cover: CoverChoice = .automatic

    init(studio: Studio, redo: Bool, submit: @escaping (BriefRevision, BriefStyleChoice, CoverChoice) -> Void) {
        self.studio = studio
        self.redo = redo
        self.submit = submit
        _style = State(initialValue: studio.textStyleChoice)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(redo ? "重做选项" : "生成选项").font(.headline)
            if redo {
                Picker("重做内容", selection: $revision) {
                    ForEach(BriefRevision.allCases) { Text($0.rawValue).tag($0) }
                }.accessibilityIdentifier("brief-revision")
            }
            if revision != .artwork {
                HStack(spacing: 10) {
                    Text("配乐风格")
                    Spacer()
                    styleMenu
                }
                Text(styleDetail)
                    .font(.caption).foregroundStyle(deckMuted)
            }
            if revision != .music {
                HStack(spacing: 10) {
                    Text("配图方式")
                    Spacer()
                    ChoiceBar(selection: cover, choices: CoverChoice.allCases, name: \.rawValue) { cover = $0 }
                        .frame(width: 210)
                }
            }
            if redo && revision != .both {
                Text(revision == .music ? "保留当前配图原样。" : "保留当前音轨原样。")
                    .font(.caption).foregroundStyle(deckMuted)
            }
            HStack {
                if redo && studio.history.takes.count > 1 {
                    Button("回到上一版") {
                        studio.previousTake()
                        dismiss()
                    }.buttonStyle(KeyFace(small: true))
                }
                Spacer()
                Button(redo ? "开始重做" : style == .automatic ? "直接生成" : "开始生成") {
                    submit(revision, style, cover)
                }
                .buttonStyle(KeyFace(emphasis: true, small: true))
                .disabled(revision == .artwork ? !studio.canRedrawCover : !studio.canGenerate)
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("brief-submit")
            }
        }
        .padding(14).frame(width: 350)
        .deckSheet()
    }

    private var styleMenu: some View {
        Menu {
            MusicStyleItems(presets: studio.presets, automatic: true) { style = $0 }
        } label: {
            HStack(spacing: 6) {
                Text(styleName).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
            }.frame(maxWidth: 180, alignment: .trailing)
        }.accessibilityLabel("选择配乐风格").accessibilityIdentifier("brief-style")
    }

    private var styleName: String {
        switch style {
        case .automatic: return "自动推荐"
        case .builtIn(let item): return item.rawValue
        case .preset(let id): return studio.presets.first { $0.id == id }?.name ?? "自动推荐"
        }
    }

    private var styleDetail: String {
        switch style {
        case .automatic:
            let recommended = BriefReading(studio.prompt).style
            return "推荐\(recommended.rawValue) · \(recommended.listeningNote)"
        case .builtIn(let item): return item.listeningNote
        case .preset(let id):
            guard let entry = studio.presets.first(where: { $0.id == id }) else { return "按原句自动推荐" }
            return "\(entry.recipe.bpm) BPM · \(entry.recipe.seconds) 秒 · \(entry.recipe.style.listeningNote)"
        }
    }
}

struct MusicStyleItems: View {
    let presets: [UserPreset]
    let automatic: Bool
    let choose: (BriefStyleChoice) -> Void

    var body: some View {
        if automatic {
            Button("自动推荐") { choose(.automatic) }
            Divider()
        }
        ForEach(MusicCategory.allCases) { group in
            Menu(group.rawValue) {
                ForEach(group.styles) { item in
                    Button(item.rawValue) { choose(.builtIn(item)) }.help(item.profile.details)
                }
                let saved = presets.filter { $0.recipe.style.profile.category == group }
                if !saved.isEmpty { Divider() }
                ForEach(saved) { preset in Button(preset.name) { choose(.preset(preset.id)) } }
            }
        }
    }
}
