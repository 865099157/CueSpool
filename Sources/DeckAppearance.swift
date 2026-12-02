import AppKit
import SwiftUI

enum DeckFinish: String, CaseIterable, Identifiable {
    case black, clear, sage

    static let preference = "deckFinish"
    static let initial: Self = .black
    var id: Self { self }

    var title: String {
        switch self {
        case .black: "经典黑"
        case .clear: "透明"
        case .sage: "鼠尾草绿"
        }
    }

    var palette: DeckPalette {
        switch self {
        case .black: .black
        case .clear: .clear
        case .sage: .sage
        }
    }
}

struct DeckPalette {
    let chassis: [Color]
    let rim: Color
    let tray: Color
    let key: [Color]
    let keyEdge: Color
    let keyFoot: Color
    let keyInk: Color
    let recordKey: [Color]
    let recordInk: Color
    let nameplateInk: Color

    static let black = Self(
        chassis: [Color(deck: 0x303130), Color(deck: 0x121313)], rim: Color(deck: 0x77766E),
        tray: Color(deck: 0x222423), key: [Color(deck: 0x4E514E), Color(deck: 0x242624)],
        keyEdge: Color(deck: 0x7D7D75), keyFoot: Color(deck: 0x121312), keyInk: Color(deck: 0xF1EDDE),
        recordKey: [Color(deck: 0x96513C), Color(deck: 0x552318)], recordInk: Color(deck: 0xFFF0E2),
        nameplateInk: Color(deck: 0xF1EDDE)
    )
    static let clear = Self(
        chassis: [Color(deck: 0xBFC2B8).opacity(0.35), Color(deck: 0x2F3230).opacity(0.58)],
        rim: Color(deck: 0xE1E3DB), tray: Color(deck: 0x292C2A),
        key: [Color(deck: 0x747B75), Color(deck: 0x363C38)], keyEdge: Color(deck: 0xB0B8B1),
        keyFoot: Color(deck: 0x5C635D), keyInk: Color(deck: 0xFFF8E9),
        recordKey: [Color(deck: 0xF8CF91), Color(deck: 0xCB7B35)], recordInk: Color(deck: 0x211309),
        nameplateInk: Color(deck: 0xFFF8E9)
    )
    static let sage = Self(
        chassis: [Color(deck: 0xA2AE97), Color(deck: 0x52634F)], rim: Color(deck: 0xCED6BE),
        tray: Color(deck: 0x28372B), key: [Color(deck: 0xEEE8D6), Color(deck: 0xC4BAA0)],
        keyEdge: Color(deck: 0xF6EFDA), keyFoot: Color(deck: 0x797057), keyInk: Color(deck: 0x24241E),
        recordKey: [Color(deck: 0xF88E65), Color(deck: 0xD75B35)], recordInk: Color(deck: 0x28130D),
        nameplateInk: Color(deck: 0x17201A)
    )
}

private struct DeckFinishKey: EnvironmentKey {
    static let defaultValue = DeckFinish.initial
}

extension EnvironmentValues {
    var deckFinish: DeckFinish {
        get { self[DeckFinishKey.self] }
        set { self[DeckFinishKey.self] = newValue }
    }
}

private extension Color {
    init(deck hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255)
    }
}

let deckInk = Color(deck: 0xF5F0E4)
let deckMuted = Color(deck: 0xC6C7BA)
let deckAmber = Color(deck: 0xFFD197)
let deckError = Color(deck: 0xFFC0AA)
let deckLine = Color.white.opacity(0.17)
let deckDisplay = Color(deck: 0x271D16)
let deckRecess = Color(deck: 0x1B1F1C)

struct DeckShell: View {
    @Environment(\.deckFinish) private var finish
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var usesWindowMaterial = false

    var body: some View {
        let palette = finish.palette
        let bevel = RoundedRectangle(cornerRadius: 14)
        ZStack {
            if finish == .clear && !reduceTransparency && usesWindowMaterial {
                DeckGlass()
            } else {
                Color(deck: 0x232624)
            }
            LinearGradient(colors: palette.chassis, startPoint: .topLeading, endPoint: .bottomTrailing)
            if finish != .clear {
                Canvas { context, size in
                    var strokes = Path()
                    for x in stride(from: -size.height, through: size.width, by: 3.0) {
                        strokes.move(to: CGPoint(x: x, y: size.height))
                        strokes.addLine(to: CGPoint(x: x + size.height * 0.22, y: 0))
                    }
                    context.stroke(strokes, with: .color(.white.opacity(0.034)), lineWidth: 0.5)
                }.accessibilityHidden(true)
            }
            bevel.strokeBorder(palette.rim.opacity(finish == .clear ? 0.67 : 0.5), lineWidth: 1)
            bevel.inset(by: 3).strokeBorder(.white.opacity(finish == .clear ? 0.38 : 0.08))
        }
        .clipShape(bevel)
    }
}

private struct DeckGlass: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

struct DeckWindow: NSViewRepresentable {
    @Environment(\.deckFinish) private var finish
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func makeNSView(context: Context) -> WindowBackground { WindowBackground() }

    func updateNSView(_ view: WindowBackground, context: Context) {
        view.seeThrough = finish == .clear && !reduceTransparency
        view.update()
    }

    final class WindowBackground: NSView {
        var seeThrough = false
        private var applied: Bool?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            applied = nil
            update()
        }

        func update() {
            guard let window, applied != seeThrough else { return }
            applied = seeThrough
            window.isOpaque = !seeThrough
            window.backgroundColor = seeThrough ? .clear : NSColor(calibratedWhite: 0.09, alpha: 1)
        }
    }
}

struct FinishMenu: View {
    @Environment(\.deckFinish) private var finish
    @Binding var selection: DeckFinish

    var body: some View {
        Menu {
            ForEach(DeckFinish.allCases) { option in
                Button { selection = option } label: {
                    if finish == option { Label(option.title, systemImage: "checkmark") }
                    else { Text(option.title) }
                }
            }
        } label: {
            Label(finish.title, systemImage: "circle.lefthalf.filled")
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 7).frame(height: 24)
                .background(finish.palette.tray, in: RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(deckLine))
                .foregroundStyle(deckInk)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden)
        .tint(finish.palette.nameplateInk)
        .fixedSize().accessibilityLabel("机身外观，当前\(finish.title)")
        .accessibilityIdentifier("deck-finish")
        .help("切换经典黑、透明或鼠尾草绿")
    }
}

extension View {
    func deckWell(_ color: Color = deckRecess, radius: CGFloat = 6) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        return background(color, in: shape)
            .overlay(shape.strokeBorder(deckLine))
    }

    func deckSheet() -> some View {
        foregroundStyle(deckInk)
            .tint(deckAmber)
            .buttonStyle(KeyFace(small: true))
            .background {
                DeckShell()
                RoundedRectangle(cornerRadius: 9)
                    .fill(deckRecess)
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(deckLine))
                    .padding(5)
            }
            .environment(\.colorScheme, .dark)
    }
}

@MainActor
enum DeckArtwork {
    private static var loaded: [DeckFinish: NSImage] = [:]

    static func chamber(_ finish: DeckFinish) -> NSImage? {
        if let image = loaded[finish] { return image }
        let name = "deck-" + finish.rawValue
        let bundled = Bundle.main.url(forResource: name, withExtension: "jpg")
        let development = Bundle.main.executableURL?
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources", isDirectory: true)
            .appendingPathComponent(name + ".jpg")
        guard let url = bundled ?? development, let image = NSImage(contentsOf: url) else { return nil }
        loaded[finish] = image
        return image
    }
}
