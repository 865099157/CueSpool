import CoreGraphics
import Foundation

enum CoverChoice: String, CaseIterable, Identifiable, Sendable {
    case automatic = "自动判断", concrete = "具体", abstract = "抽象"
    var id: Self { self }
}

enum BriefStyleChoice: Equatable, Sendable {
    case automatic
    case builtIn(Style)
    case preset(UUID)
}

enum BriefRevision: String, CaseIterable, Identifiable, Sendable {
    case both = "重做音乐和配图", music = "只重做音乐", artwork = "只重做配图"
    var id: Self { self }
}

struct BriefCover: Sendable {
    let id = UUID()
    let image: CGImage
    let kind: CoverChoice
    let explanation: String
    let foregroundSubject: Bool
}

struct CoverWork: Sendable {
    let prompt: String
    let reading: BriefReading
    let choice: CoverChoice
    let music: Style

    func draw(_ token: Cancellation) async -> BriefCover? {
        guard !Task.isCancelled else { return nil }
        return BriefCoverRenderer.render(prompt: prompt, reading: reading, choice: choice, music: music,
                                         variation: UInt64.random(in: .min ... .max), cancellation: token)
    }
}

struct BriefReading: Sendable {
    enum Mood { case neutral, calm, nostalgic, bright, tense }
    enum Scene: String, Sendable {
        case cafe = "咖啡馆", street = "街道", shore = "海岸", mountain = "山景"
        case forest = "林间", room = "室内", transit = "车站", garden = "花园", sky = "天空"
    }
    enum Subject: String, Sendable {
        case cup = "杯子", book = "书", person = "人物", cat = "猫", dog = "狗"
        case flower = "花", bicycle = "自行车", boat = "船", piano = "钢琴"
    }
    enum Light { case day, dawn, dusk, night }

    let scene: Scene?
    let subjects: [Subject]
    let mood: Mood
    let light: Light
    let rain: Bool
    let style: Style

    init(_ prompt: String) {
        let words = BriefWords(prompt)
        let places: [(Scene, [String])] = [
            (.cafe, ["咖啡馆", "咖啡厅", "咖啡店", "小咖啡馆", "cafe", "coffee shop"]),
            (.transit, ["车站", "站台", "火车", "列车", "地铁", "train", "platform"]),
            (.shore, ["海边", "海岸", "海滩", "海浪", "大海", "海面", "湖边", "湖面", "江边", "河岸", "河面", "河畔", "beach", "coast", "sea", "ocean", "lake", "riverbank", "riverside"]),
            (.street, ["街道", "老街", "街角", "巷子", "马路", "公路", "城市", "街头", "street", "alley", "city", "road"]),
            (.mountain, ["群山", "远山", "山间", "山脉", "山顶", "雪山", "山谷", "重叠的山", "山峰", "山峦", "mountain", "mountains", "hills"]),
            (.forest, ["森林", "林间", "树林", "松树", "林道", "forest", "woods", "pine trees"]),
            (.garden, ["花园", "花田", "公园", "草地", "田野", "春花", "garden", "meadow", "flowers"]),
            (.room, ["房间", "卧室", "窗前", "窗边", "客厅", "厨房", "屋里", "room", "bedroom", "by the window"]),
            (.sky, ["日出", "日落", "月亮", "星空", "云层", "星辰", "天空", "下雨", "雨夜", "落日", "sunrise", "sunset", "moon", "stars", "sky", "rain"]),
        ]
        let objects: [(Subject, [String])] = [
            (.cup, ["咖啡", "杯子", "茶杯", "马克杯", "coffee", "mug", "cup"]),
            (.book, ["看书", "一本书", "书本", "书页", "阅读", "book", "reading"]),
            (.cat, ["小猫", "猫咪", "一只猫", "黑猫", "橘猫", "猫", "cat", "kitten"]),
            (.dog, ["小狗", "狗狗", "一只狗", "柴犬", "dog", "puppy"]),
            (.person, ["一个人", "两个人", "散步", "奔跑", "行人", "女孩", "男孩", "孩子", "背影", "person", "people", "walking", "running", "girl", "boy", "child"]),
            (.flower, ["花朵", "玫瑰", "向日葵", "花束", "flower", "rose", "bouquet"]),
            (.bicycle, ["自行车", "骑车", "单车", "bicycle", "biking", "cycling"]),
            (.boat, ["小船", "渔船", "帆船", "船只", "boat", "sailboat"]),
            (.piano, ["弹钢琴", "一台钢琴", "钢琴前", "playing piano", "at the piano"]),
        ]
        let mentalImages = ["心里下雨", "心里有雨", "心里放晴", "心中的海", "心里的海岸", "心里的一束光"]
        let literal = BriefWords(mentalImages.reduce(prompt) { $0.replacingOccurrences(of: $1, with: "") })
        scene = places.first { literal.has($0.1) }?.0
        var literalObjects = objects.filter { literal.has($0.1) }.map(\.0)
        if words.has(["两个人", "two people"]), let person = literalObjects.firstIndex(of: .person) {
            literalObjects.insert(.person, at: person)
        }
        subjects = literalObjects

        if words.has(["紧张", "压迫", "不安", "焦虑", "紧迫", "tension", "tense", "anxious"]) {
            mood = .tense
        } else if words.has(["怀念", "想念", "怀旧", "惆怅", "忧伤", "失落", "回忆", "nostalgia", "nostalgic", "melancholy"]) {
            mood = .nostalgic
        } else if words.has(["心安", "平静", "安静", "松弛", "温柔", "治愈", "呼吸", "平和", "calm", "quiet", "peaceful", "gentle"]) {
            mood = .calm
        } else if words.has(["轻快", "开心", "明快", "愉快", "活力", "阳光", "upbeat", "happy", "energetic", "bright"]) {
            mood = .bright
        } else {
            mood = .neutral
        }

        if words.has(["雨夜", "夜晚", "深夜", "月光", "星空", "night", "moonlight", "stars"]) {
            light = .night
        } else if words.has(["日落", "黄昏", "落日", "傍晚", "夕阳", "sunset", "dusk"]) {
            light = .dusk
        } else if words.has(["清晨", "早晨", "日出", "黎明", "晨光", "morning", "sunrise", "dawn"]) {
            light = .dawn
        } else {
            light = .day
        }
        rain = literal.has(["下雨", "雨夜", "雨后", "雨天", "雨水", "rain", "rainy"])

        let explicit: [(Style, [String])] = [
            (.lofi, ["lo-fi", "lofi", "低保真"]), (.jazz, ["爵士", "jazz", "swing jazz"]),
            (.rock, ["摇滚", "rock"]), (.guofeng, ["国风", "古风", "古筝", "guzheng", "chinese instrumental"]),
            (.epic, ["史诗", "管弦", "orchestral", "epic"]), (.neon, ["电子", "霓虹", "electronic"]),
            (.folk, ["民谣", "指弹", "folk", "fingerstyle"]), (.children, ["童趣", "八音盒", "music box"]),
            (.festival, ["节庆", "喜庆", "锣鼓", "festive"]), (.intro, ["片头", "intro"]),
            (.outro, ["片尾", "outro"]), (.narration, ["旁白", "口播", "narration"]),
            (.transition, ["转场", "transition"]), (.ad, ["广告", "商业宣传", "advert"]),
            (.mystery, ["悬疑", "mystery"]), (.drive, ["热血", "冲刺", "triumphant"]),
            (.comedy, ["搞笑", "喜剧", "comedy"]), (.healing, ["治愈", "healing"]),
            (.sadness, ["悲伤", "忧伤", "melancholy"]),
            (.ambient, ["空灵", "氛围", "冷清", "ambient", "synth"]),
        ]
        let named = Style.allCases.first { words.has([$0.rawValue]) }
        if let named { style = named }
        else if let matched = explicit.first(where: { words.has($0.1) }) { style = matched.0 }
        else if mood == .tense { style = .tense }
        else if words.has(["原声", "木吉他", "钢琴", "acoustic", "piano"]) { style = .warm }
        else if mood == .bright { style = .bright }
        else if mood == .nostalgic || light == .night || rain { style = .lofi }
        else if mood == .calm { style = .ambient }
        else { style = .warm }
    }

    var automaticKind: CoverChoice {
        scene == nil && subjects.isEmpty ? .abstract : .concrete
    }

    var literalSubjects: String {
        var seen: Set<Subject> = []
        let names = subjects.filter { seen.insert($0).inserted }.map(\.rawValue)
        return ([scene?.rawValue].compactMap { $0 } + names).joined(separator: "、")
    }
}

private struct BriefWords {
    let literal: String
    let english: String

    init(_ value: String) {
        literal = value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        let tokens = literal.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        english = " " + tokens.joined(separator: " ") + " "
    }

    func has(_ phrases: [String]) -> Bool {
        phrases.contains { phrase in
            if phrase.utf8.allSatisfy({ $0 < 128 }) {
                return english.contains(" " + phrase.replacingOccurrences(of: "-", with: " ") + " ")
            }
            return literal.contains(phrase)
        }
    }
}

enum BriefCoverRenderer {
    static func render(prompt: String, reading: BriefReading, choice: CoverChoice, music: Style,
                       variation: UInt64, cancellation: Cancellation) -> BriefCover? {
        guard !cancellation.isCancelled, var painter = CoverPainter(prompt: prompt, variation: variation) else { return nil }
        let kind = choice == .automatic ? reading.automaticKind : choice
        let palette = CoverColors(style: music, reading: reading)
        if kind == .concrete {
            painter.scene(reading, palette)
        } else {
            painter.abstract(reading.mood, palette)
        }
        guard !cancellation.isCancelled else { return nil }
        painter.texture(palette)
        guard !cancellation.isCancelled, let image = painter.context.makeImage() else { return nil }
        let explanation: String
        if kind == .concrete {
            explanation = reading.literalSubjects.isEmpty ? "手动选择具体图 · 用静物和光线表达氛围"
                : "识别到 \(reading.literalSubjects) · 色调随配乐风格和句子氛围调整"
        } else {
            explanation = choice == .automatic ? "未识别到具体绘制主体 · 用色彩、光影与纹理表现氛围" : "手动选择抽象配图"
        }
        return BriefCover(image: image, kind: kind, explanation: explanation,
                          foregroundSubject: kind == .concrete && (reading.scene == .cafe || !reading.subjects.isEmpty || reading.scene == nil))
    }
}
