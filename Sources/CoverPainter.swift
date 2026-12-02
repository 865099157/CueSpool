import CoreGraphics
import Foundation

struct CoverPigment {
    let red: Double
    let green: Double
    let blue: Double

    init(_ hex: UInt32) {
        red = Double((hex >> 16) & 255) / 255
        green = Double((hex >> 8) & 255) / 255
        blue = Double(hex & 255) / 255
    }

    private init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    func toward(_ other: Self, by weight: Double) -> Self {
        Self(red: red + (other.red - red) * weight, green: green + (other.green - green) * weight,
             blue: blue + (other.blue - blue) * weight)
    }

    func color(_ opacity: Double = 1) -> CGColor {
        CGColor(srgbRed: red, green: green, blue: blue, alpha: opacity)
    }

    static let ink = Self(0x100F17)
    static let paper = Self(0xFFF0DA)
}

struct CoverColors {
    let deep: CoverPigment
    let mid: CoverPigment
    let light: CoverPigment
    let accent: CoverPigment

    init(style: Style, reading: BriefReading) {
        let palette: (UInt32, UInt32, UInt32, UInt32)
        switch style {
        case .warm: palette = (0x25282B, 0x825445, 0xF2C592, 0xAE704E)
        case .bright: palette = (0x25343D, 0x4A7F87, 0xFFD198, 0xED7954)
        case .ambient: palette = (0x101F32, 0x3B6874, 0xCCDEC8, 0x7C87AC)
        case .lofi: palette = (0x27233A, 0x74566C, 0xE4AD92, 0x708889)
        default:
            switch style.profile.feel {
            case .warm, .calm: palette = (0x282D29, 0x65765C, 0xF1D2A7, 0xBA8668)
            case .sad, .eerie, .tense: palette = (0x191B2D, 0x59445A, 0xCBACA5, 0x996560)
            case .spacious, .focused: palette = (0x152638, 0x436C75, 0xCBDED5, 0x829AA6)
            case .energetic, .playful, .festive: palette = (0x302C37, 0x81615F, 0xFCE0AB, 0xE18969)
            }
        }
        let mood: CoverPigment
        let amount: Double
        switch reading.mood {
        case .neutral: mood = CoverPigment(0); amount = 0
        case .calm: mood = CoverPigment(0x658879); amount = 0.23
        case .nostalgic: mood = CoverPigment(0xAD796D); amount = 0.28
        case .bright: mood = CoverPigment(0xEFB66D); amount = 0.22
        case .tense: mood = CoverPigment(0xA44449); amount = 0.32
        }
        let warmLight: Double = reading.light == .dusk ? 0.35 : reading.light == .dawn ? 0.23 : 0
        let dark: Double = reading.light == .night ? 0.34 : 0
        deep = CoverPigment(palette.0).toward(.ink, by: dark)
        mid = CoverPigment(palette.1).toward(mood, by: amount).toward(.ink, by: dark)
        light = CoverPigment(palette.2).toward(CoverPigment(0xF7A668), by: warmLight)
        accent = CoverPigment(palette.3).toward(mood, by: amount)
    }
}

struct CoverPainter {
    let context: CGContext
    private var state: UInt64
    private let canvas = CGRect(x: 0, y: 0, width: 1000, height: 300)

    init?(prompt: String, variation: UInt64) {
        guard let context = CGContext(data: nil, width: 900, height: 270,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        self.context = context
        state = prompt.utf8.reduce(14_695_981_039_346_656_037) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 } ^ variation
        context.translateBy(x: 0, y: 270)
        context.scaleBy(x: 0.9, y: -0.9)
    }

    private mutating func fraction() -> CGFloat {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return CGFloat(state >> 40) / CGFloat(1 << 24)
    }

    private func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: CoverPigment, _ alpha: Double = 1,
                      radius: CGFloat = 0) {
        let bounds = CGRect(x: x, y: y, width: w, height: h)
        context.setFillColor(color.color(alpha))
        context.addPath(CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.fillPath()
    }

    private func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: CoverPigment, _ alpha: Double = 1) {
        context.setFillColor(color.color(alpha))
        context.fillEllipse(in: CGRect(x: x, y: y, width: w, height: h))
    }

    private func polygon(_ points: [(CGFloat, CGFloat)], _ color: CoverPigment, _ alpha: Double = 1) {
        guard let first = points.first else { return }
        context.beginPath()
        context.move(to: CGPoint(x: first.0, y: first.1))
        for point in points.dropFirst() { context.addLine(to: CGPoint(x: point.0, y: point.1)) }
        context.closePath()
        context.setFillColor(color.color(alpha))
        context.fillPath()
    }

    private func line(_ points: [(CGFloat, CGFloat)], _ color: CoverPigment, _ alpha: Double, _ width: CGFloat) {
        guard let first = points.first else { return }
        context.beginPath()
        context.move(to: CGPoint(x: first.0, y: first.1))
        for point in points.dropFirst() { context.addLine(to: CGPoint(x: point.0, y: point.1)) }
        context.setStrokeColor(color.color(alpha))
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.strokePath()
    }

    private func gradient(_ top: CoverPigment, _ bottom: CoverPigment, from: CGFloat = 0, to: CGFloat = 300) {
        let colors = [top.color(), bottom.color()] as CFArray
        guard let gradient = CGGradient(colorsSpace: nil, colors: colors, locations: nil) else { return }
        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: from), end: CGPoint(x: 90, y: to),
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private func glow(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: CoverPigment, _ alpha: Double) {
        guard let gradient = CGGradient(colorsSpace: nil, colors: [color.color(alpha), color.color(0)] as CFArray,
                                        locations: nil) else { return }
        let center = CGPoint(x: x, y: y)
        context.drawRadialGradient(gradient, startCenter: center, startRadius: 2, endCenter: center,
                                   endRadius: r, options: [])
    }

    mutating func abstract(_ mood: BriefReading.Mood, _ p: CoverColors) {
        gradient(p.deep, p.mid.toward(p.deep, by: 0.53))
        let center = 480 + fraction() * 120
        glow(center, 155, 340, p.accent, 0.61)
        glow(103, 28, 260, p.light, 0.13)
        glow(865, 240, 240, p.mid, 0.77)

        for index in 0..<19 {
            let shift = CGFloat(index)
            let amp = mood == .tense ? 54 + fraction() * 33 : 25 + fraction() * 32
            let phase = fraction() * 0.10 + shift * 0.067
            let points: [(CGFloat, CGFloat)] = (0...55).map { point in
                let x = CGFloat(point) * 20 - 45
                let sway = sin(x * 0.007 + phase) * amp + sin(x * 0.014 - phase * 2) * 12
                return (x, 85 + shift * 7 + sway)
            }
            line(points, index % 4 == 0 ? p.light : p.accent, index % 4 == 0 ? 0.32 : 0.24,
                 index % 5 == 0 ? 2.8 : 0.8)
        }

        for index in 0..<52 {
            let x = fraction() * canvas.width
            let y = 65 + fraction() * 175
            let radius = fraction() * 2.4 + 0.4
            oval(x, y, radius, radius, p.light, index % 7 == 0 ? 0.52 : 0.20)
        }
    }

    mutating func scene(_ reading: BriefReading, _ p: CoverColors) {
        switch reading.scene {
        case .cafe, .room:
            interior(reading, p)
        case .street, .transit:
            city(reading, p)
        case .shore, .mountain, .forest, .garden, .sky:
            outdoors(reading, p)
        case nil:
            gradient(p.deep, p.mid)
            glow(720, 44, 320, p.light, 0.42)
            polygon([(535, 0), (775, 0), (490, 225), (135, 225)], p.light, 0.12)
            tabletop(p, y: 225)
        }

        var subjects = reading.subjects
        if reading.scene == .cafe && !subjects.contains(.cup) { subjects.insert(.cup, at: 0) }
        if reading.scene == nil && subjects.isEmpty { subjects = [.cup] }
        let slots = subjects.prefix(3).enumerated()
        let occupied = max(1, min(3, subjects.count))
        for (index, subject) in slots {
            let step: CGFloat = occupied == 1 ? 0 : 196
            let x = 600 - CGFloat(occupied - 1) * step / 2 + CGFloat(index) * step + (fraction() - 0.5) * 37
            let position: CGFloat = reading.scene == .shore && subject == .boat ? 212 : 265
            draw(subject, at: x, base: position, p)
        }

        if reading.rain {
            for _ in 0..<115 {
                let x = fraction() * 1_020
                let y = fraction() * 300
                let length = 5 + fraction() * 17
                line([(x, y), (x - length * 0.39, y + length)], p.light, 0.27, 0.75)
            }
        }
    }

    private mutating func interior(_ reading: BriefReading, _ p: CoverColors) {
        gradient(p.deep, p.mid.toward(p.deep, by: 0.45))
        rect(80, -33, 687, 268, .ink, 0.72, radius: 16)
        for pane in 0..<3 {
            let x = 98 + CGFloat(pane) * 219
            rect(x, -12, 207, 217, p.mid.toward(p.light, by: 0.27), 1, radius: 7)
            context.saveGState()
            context.clip(to: CGRect(x: x, y: 0, width: 207, height: 205))
            glow(x + 155, 38, 182, p.light, reading.light == .night ? 0.42 : 0.91)
            for block in 0..<5 {
                let height = 25 + fraction() * 65
                rect(x + CGFloat(block) * 47, 210 - height, 45, height, p.deep, 0.42)
            }
            polygon([(x + 130, 0), (x + 165, 0), (x + 20, 205), (x, 205)], p.light, 0.11)
            context.restoreGState()
        }
        rect(95, 148, 643, 4, .ink, 0.70)
        rect(77, 212, 690, 9, p.deep)
        for x in [825.0, 914] {
            line([(x, 0), (x, 73)], p.deep, 1, 3)
            polygon([(x - 39, 98), (x - 21, 74), (x + 21, 74), (x + 39, 98)], p.accent)
            oval(x - 39, 94, 78, 12, p.light, 0.8)
            glow(x, 102, 93, p.light, 0.22)
        }
        tabletop(p, y: 229)
        polygon([(358, 229), (712, 229), (897, 300), (480, 300)], p.light, 0.18)
    }

    private mutating func city(_ reading: BriefReading, _ p: CoverColors) {
        gradient(p.deep, p.mid)
        glow(546, 145, 264, p.light, 0.41)
        let vanishing: CGFloat = 562 + (fraction() - 0.5) * 82
        polygon([(0, 300), (vanishing - 42, 177), (vanishing + 42, 177), (1_000, 300)], p.deep)
        for column in 0..<9 {
            let x = CGFloat(column) * 114
            let distance = abs(x - vanishing)
            guard distance > 107 else { continue }
            let y = max(0, 154 - distance * 0.29 + fraction() * 22)
            let wall = p.deep.toward(p.mid, by: Double(fraction()) * 0.36)
            rect(x, y, 106, 245 - y - distance * 0.13, wall)
            polygon([(x - 8, y + 4), (x + 34, y - 26), (x + 100, y - 9), (x + 111, y + 5)], .ink, 0.85)
            for floor in 0..<2 {
                let level = y + CGFloat(floor) * 41 + 20
                for n in 0..<3 {
                    let left = x + 12 + CGFloat(n) * 29
                    rect(left, level, 14, 22, .ink, 0.57, radius: 1)
                    rect(left + 2, level + 2, 10, 17, p.light, 0.33 + Double(fraction()) * 0.53, radius: 1)
                }
            }
            if reading.rain {
                polygon([(x + 37, 233), (x + 45, 233), (x + 72, 300), (x + 19, 300)], p.light, 0.13)
            }
        }
        if reading.scene == .transit {
            rect(113, 128, 590, 70, p.accent, 0.95, radius: 10)
            for index in 0..<9 { rect(135 + CGFloat(index) * 61, 141, 43, 27, p.deep, 0.90, radius: 4) }
            line([(120, 185), (692, 185)], p.light, 0.75, 3)
            line([(10, 300), (448, 210), (987, 210)], p.light, 0.33, 2)
            line([(99, 300), (490, 224), (990, 224)], p.light, 0.41, 2)
        } else {
            line([(vanishing, 210), (399, 300)], p.light, 0.26, 2)
            line([(vanishing + 38, 219), (736, 300)], p.accent, 0.42, 3)
        }
    }

    private mutating func outdoors(_ reading: BriefReading, _ p: CoverColors) {
        gradient(p.deep, p.mid.toward(p.light, by: 0.52))
        let sunX = 612 + fraction() * 180
        let sunY: CGFloat = reading.light == .dusk ? 131 : 78
        glow(sunX, sunY, 210, p.light, 0.78)
        oval(sunX - 29, sunY - 29, 58, 58, p.light, 0.92)
        let horizon: CGFloat = 171
        if reading.scene == .shore {
            rect(0, horizon, 1_000, 129, p.mid.toward(p.deep, by: 0.58))
            for index in 0..<41 {
                let y = horizon + fraction() * 129
                let center = index % 3 == 0 ? sunX + (fraction() - 0.5) * 130 : fraction() * 1_000
                let width = 11 + fraction() * (y - horizon + 45)
                line([(center - width / 2, y), (center + width / 2, y)], p.light, index % 3 == 0 ? 0.38 : 0.17, 1.2)
            }
            polygon([(0, 228), (127, 230), (249, 254), (302, 273), (481, 300), (0, 300)], p.deep)
        } else if reading.scene != .sky {
            for depth in 0..<3 {
                var points: [(CGFloat, CGFloat)] = [(0, 300)]
                let offset = CGFloat(depth) * 31
                for index in 0...10 {
                    let peak = reading.scene == .mountain ? 83 : 46
                    points.append((CGFloat(index) * 100, 137 + offset - fraction() * CGFloat(peak)))
                }
                points.append((1_000, 300))
                polygon(points, p.mid.toward(p.deep, by: 0.12 + Double(depth) * 0.36))
            }
            if reading.scene == .forest {
                for _ in 0..<25 {
                    let x = fraction() * 1_000
                    let height = 26 + fraction() * 75
                    let y = 155 + fraction() * 138
                    polygon([(x, y - height), (x - height * 0.28, y), (x + height * 0.28, y)], p.deep, 0.62)
                }
            } else if reading.scene == .garden {
                for _ in 0..<70 {
                    let x = fraction() * 1_000
                    let y = 210 + fraction() * 102
                    let width = 2 + fraction() * 6
                    oval(x, y, width, width * 0.7, p.light, 0.60)
                }
            }
        } else {
            for _ in 0..<16 {
                let y = 32 + fraction() * 207
                let x = fraction() * 1_000
                let width = 130 + fraction() * 170
                line([(x, y), (x + width, y - 5)], p.light, 0.18, 0.8)
            }
        }
    }

    private func tabletop(_ p: CoverColors, y: CGFloat) {
        rect(0, y, 1_000, 300 - y, p.mid.toward(p.deep, by: 0.62))
        rect(0, y, 1_000, 2, p.light, 0.38)
        for index in 0..<7 {
            let h = y + 11 + CGFloat(index) * 11
            line([(0, h), (1_000, h + 2)], p.light, 0.14, 0.8)
        }
    }

    private func draw(_ subject: BriefReading.Subject, at x: CGFloat, base: CGFloat, _ p: CoverColors) {
        context.saveGState()
        context.translateBy(x: x, y: base)
        defer { context.restoreGState() }
        oval(-69, -3, 138, 14, .ink, 0.49)
        switch subject {
        case .cup:
            oval(-49, -10, 112, 15, p.light, 0.76)
            oval(23, -54, 39, 39, p.light)
            oval(31, -47, 22, 24, p.deep)
            polygon([(-50, -64), (41, -64), (32, -12), (17, -6), (-28, -6), (-41, -16)], p.light)
            oval(-50, -74, 90, 23, p.accent)
            oval(-43, -70, 75, 14, p.deep)
            line([(-7, -81), (-17, -95), (-16, -107), (-5, -123), (-3, -135)], p.light, 0.59, 2)
            line([(13, -84), (7, -96), (19, -118), (17, -129)], p.light, 0.33, 1.4)
        case .book:
            polygon([(-80, -23), (-8, -38), (16, -29), (75, -38), (78, -9), (10, 0), (-73, -1)], p.accent)
            polygon([(-79, -28), (-14, -41), (13, -32), (75, -42), (73, -13), (10, -4), (-74, -6)], p.light)
            line([(11, -31), (9, -6)], p.deep, 0.53, 1.6)
            for page in 0..<5 {
                let y = CGFloat(page) * 3
                line([(-65, -26 + y), (-21, -32 + y), (0, -27 + y)], p.deep, 0.39, 0.9)
                line([(22, -26 + y), (65, -34 + y)], p.deep, 0.37, 0.9)
            }
        case .person:
            oval(-13, -120, 26, 26, p.deep)
            polygon([(-14, -92), (14, -92), (24, -46), (-19, -46)], p.accent)
            line([(-10, -48), (-18, -23), (-31, 0)], p.deep, 1, 8)
            line([(10, -48), (13, -22), (28, 0)], p.deep, 1, 8)
            line([(-12, -86), (-27, -63), (-36, -50)], p.deep, 1, 5)
            line([(12, -85), (26, -62), (34, -65)], p.deep, 1, 5)
        case .cat, .dog:
            oval(-38, -53, 91, 47, p.accent)
            oval(-60, -79, 55, 44, p.accent)
            if subject == .cat {
                polygon([(-58, -68), (-56, -96), (-39, -77), (-27, -94), (-25, -67)], p.accent)
                line([(45, -26), (61, -31), (73, -57), (67, -69)], p.accent, 1, 7)
            } else {
                oval(-61, -75, 16, 32, p.deep)
                oval(-24, -74, 15, 30, p.deep)
                line([(43, -29), (63, -48)], p.accent, 1, 7)
            }
            oval(-50, -61, 5, 4, p.light)
            oval(-30, -61, 5, 4, p.light)
            rect(-24, -15, 12, 17, p.accent, 1, radius: 3)
            rect(29, -15, 12, 17, p.accent, 1, radius: 3)
        case .flower:
            for n in 0..<5 {
                let branch = CGFloat(n - 2) * 17
                let h = CGFloat(83 - abs(n - 2) * 13)
                line([(0, -17), (branch, -h)], p.mid, 1, 2.8)
                oval(branch - 12, -h - 7, 24, 18, n % 2 == 0 ? p.light : p.accent)
                oval(branch - 3, -h - 1, 6, 6, p.deep)
            }
            polygon([(-26, -42), (26, -42), (22, -3), (-19, -3)], p.accent)
        case .bicycle:
            context.setStrokeColor(p.deep.color())
            context.setLineWidth(4)
            for wheel in [-52.0, 13] {
                context.strokeEllipse(in: CGRect(x: wheel, y: -46, width: 45, height: 45))
            }
            line([(-29, -23), (-6, -55), (17, -29), (-29, -23), (0, -23), (-6, -55)], p.accent, 1, 4)
            line([(0, -23), (34, -23), (21, -64), (30, -66), (37, -59)], p.light, 1, 3)
            line([(-14, -54), (1, -54)], p.deep, 1, 5)
        case .boat:
            polygon([(-62, -18), (64, -18), (41, -5), (-45, -5)], p.deep)
            line([(1, -19), (1, -86)], p.deep, 1, 2)
            polygon([(-3, -81), (-32, -24), (-3, -24)], p.light)
            polygon([(6, -71), (41, -24), (5, -24)], p.accent)
        case .piano:
            rect(-64, -89, 120, 29, p.deep, 1, radius: 4)
            rect(-64, -60, 120, 20, p.light)
            for n in 0..<16 {
                let x = -63 + CGFloat(n) * 7.5
                line([(x, -60), (x, -40)], p.deep, 0.5, 0.8)
                if n % 3 != 1 { rect(x, -60, 3, 10, p.deep) }
            }
            rect(-61, -40, 6, 41, p.deep)
            rect(48, -40, 6, 41, p.deep)
        }
    }

    mutating func texture(_ p: CoverColors) {
        for index in 0..<4_000 {
            let x = fraction() * canvas.width
            let y = fraction() * canvas.height
            let size = 0.35 + fraction() * 1.4
            rect(x, y, size, size, index % 3 == 0 ? p.light : .ink, 0.10)
        }
        context.saveGState()
        if let vignette = CGGradient(colorsSpace: nil, colors: [CoverPigment.ink.color(0), CoverPigment.ink.color(0.39)] as CFArray,
                                     locations: nil) {
            let center = CGPoint(x: 505, y: 145)
            context.drawRadialGradient(vignette, startCenter: center, startRadius: 210,
                                       endCenter: center, endRadius: 550, options: [.drawsAfterEndLocation])
        }
        context.restoreGState()
    }
}
