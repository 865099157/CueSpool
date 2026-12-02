import Foundation

enum MusicCategory: String, CaseIterable, Identifiable, Sendable {
    case emotion = "情绪", genre = "题材", scene = "场景"
    var id: Self { self }
    var styles: [Style] { Style.allCases.filter { $0.profile.category == self } }
}

enum MusicVoice: String, Sendable {
    case nylon, piano, electricPiano, pluckedZither, flute, strings, brass, pad
    case synth, electricGuitar, bass, upright, bells, marimba, air, sweep
    case kick, snare, hat, brush, wood, gong

    var english: String {
        switch self {
        case .nylon: "fingerpicked acoustic guitar"
        case .piano: "piano"
        case .electricPiano: "electric piano"
        case .pluckedZither: "plucked zither"
        case .flute: "bamboo flute"
        case .strings: "bowed strings"
        case .brass: "synthesized brass"
        case .pad: "ambient pads"
        case .synth: "analog-style synth"
        case .electricGuitar: "overdriven guitar"
        case .bass: "electric bass"
        case .upright: "upright bass"
        case .bells: "music-box bells"
        case .marimba: "marimba"
        case .air: "filtered texture"
        case .sweep: "noise sweep"
        case .kick: "kick"
        case .snare: "snare"
        case .hat: "hi-hat"
        case .brush: "brushed snare"
        case .wood: "woodblock"
        case .gong: "gong"
        }
    }
}

enum MusicalColor: String, Sendable {
    case warm, calm, eerie, tense, sad, energetic, playful, focused, festive, spacious

    var energy: Double {
        switch self {
        case .calm, .spacious, .sad: 0.83
        case .focused, .warm: 0.89
        case .eerie, .playful: 0.94
        case .tense, .energetic, .festive: 1.08
        }
    }
}

enum HarmonyColor: Sendable {
    case major, minor, suspended, jazz, pentatonic, dark, cinematic

    var progressions: [[Int]] {
        switch self {
        case .major: [[0, 4, 5, 3], [0, 5, 3, 4], [0, 3, 1, 4]]
        case .minor: [[0, 5, 2, 6], [0, 3, 5, 4], [0, 6, 5, 6]]
        case .suspended: [[0, 3, 1, 0], [0, 4, 3, 1], [0, 1, 3, 4]]
        case .jazz: [[1, 4, 0, 5], [0, 3, 1, 4], [1, 4, 0, 4]]
        case .pentatonic: [[0, 3, 4, 0], [0, 1, 4, 3], [0, 4, 1, 0]]
        case .dark: [[0, 1, 0, 3], [0, 3, 1, 4], [0, 4, 1, 0]]
        case .cinematic: [[0, 5, 2, 4], [0, 3, 5, 6], [0, 2, 5, 4]]
        }
    }

    var scale: [Int] {
        switch self {
        case .major, .jazz: [0, 2, 4, 5, 7, 9, 11]
        case .minor, .cinematic: [0, 2, 3, 5, 7, 8, 10]
        case .suspended: [0, 2, 3, 5, 7, 9, 10]
        case .pentatonic: [0, 2, 4, 7, 9]
        case .dark: [0, 1, 3, 5, 6, 8, 10]
        }
    }
}

enum MusicGroove: Sendable {
    case fingerpick, shuffle, rock, electronic, broken, lyrical
    case drone, pulse, orchestral, festival, waltz, opening, ending, transition
}

struct StyleProfile: Sendable {
    let category: MusicCategory
    let english: String
    let tempo: Int
    let tempoRange: ClosedRange<Int>
    let length: Int
    let instruments: String
    let feel: MusicalColor
    let listening: String
    let lead: MusicVoice
    let harmony: MusicVoice
    let bass: MusicVoice?
    let color: HarmonyColor
    let groove: MusicGroove

    var isInstrumental: Bool { true }
    var details: String { "\(english) · \(tempoRange.lowerBound)–\(tempoRange.upperBound) BPM · \(length) 秒默认 · 纯器乐\n\(instruments) · \(listening)" }
}

enum Style: String, CaseIterable, Identifiable, Codable, Sendable {
    case warm = "温暖原声"
    case healing = "柔光治愈"
    case mystery = "低语悬疑"
    case tense = "脉冲紧张"
    case sadness = "雨幕悲伤"
    case drive = "热血推进"
    case comedy = "俏皮喜剧"
    case guofeng = "山水国风"
    case neon = "霓虹电子"
    case rock = "车库摇滚"
    case jazz = "深夜爵士"
    case folk = "指弹民谣"
    case epic = "史诗管弦"
    case lofi = "松弛 Lo-fi"
    case ambient = "清冷氛围"
    case children = "童趣八音盒"
    case festival = "节庆锣鼓"
    case intro = "片头标记"
    case outro = "片尾收束"
    case narration = "旁白底乐"
    case transition = "转场扫音"
    case ad = "广告轻推"
    case bright = "轻快律动"

    var id: String { rawValue }
    var bpm: Int { profile.tempo }
    var defaultSeconds: Int { profile.length }
    var listeningNote: String { profile.listening }

    var profile: StyleProfile {
        switch self {
        case .warm: make(.emotion, "Warm Acoustic", 88, 72...100, 15, "木吉他、柔和钢琴、电贝司", .warm, "温馨、留白，给旁白留空间", .nylon, .piano, .bass, .major, .fingerpick)
        case .healing: make(.emotion, "Soft-Light Healing", 66, 54...78, 28, "钢琴、长音弦乐", .calm, "柔和慢拍，像慢慢舒展的呼吸", .piano, .strings, nil, .suspended, .lyrical)
        case .mystery: make(.emotion, "Whispering Mystery", 70, 55...85, 24, "低频合成层、孤立钟声、木块", .eerie, "安静的低频和少量不协和音", .bells, .pad, .upright, .dark, .drone)
        case .tense: make(.emotion, "Tension Pulse", 118, 96...140, 18, "短弦、合成贝司、低鼓", .tense, "短音重复、低频催促", .strings, .synth, .bass, .dark, .pulse)
        case .sadness: make(.emotion, "Rainy Melancholy", 60, 45...72, 30, "独奏钢琴、弱弦乐", .sad, "缓慢的小调，尾音逐渐消散", .piano, .strings, nil, .minor, .lyrical)
        case .drive: make(.emotion, "Adrenaline Drive", 140, 120...165, 20, "合成铜管、电吉他、鼓组", .energetic, "强拍推进，适合运动与高潮", .brass, .electricGuitar, .bass, .minor, .rock)
        case .comedy: make(.emotion, "Playful Comedy", 104, 82...130, 14, "马林巴、弹拨贝司、木块", .playful, "短促跳音和轻巧停顿", .marimba, .bells, .upright, .major, .broken)
        case .guofeng: make(.genre, "Mountain-and-Water Chinese Instrumental", 78, 60...100, 30, "合成筝、竹笛、低弦", .spacious, "五声音阶与疏落弹拨", .pluckedZither, .flute, .upright, .pentatonic, .fingerpick)
        case .neon: make(.genre, "Neon Electronic", 124, 112...145, 24, "合成器、电子贝司、四拍电子鼓", .energetic, "规整低鼓与明亮琶音", .synth, .pad, .bass, .minor, .electronic)
        case .rock: make(.genre, "Garage Rock", 136, 105...165, 24, "过载吉他、电贝司、架子鼓", .energetic, "电吉他强力和弦和反拍军鼓", .electricGuitar, .electricGuitar, .bass, .minor, .rock)
        case .jazz: make(.genre, "Late-Night Swing Jazz", 96, 72...136, 30, "电钢琴、立式贝司、刷鼓", .warm, "摇摆切分与七和弦", .electricPiano, .piano, .upright, .jazz, .shuffle)
        case .folk: make(.genre, "Fingerstyle Folk", 92, 70...116, 26, "木吉他、低音提琴", .warm, "清楚的指弹与自然的弦尾", .nylon, .nylon, .upright, .major, .fingerpick)
        case .epic: make(.genre, "Epic Orchestral", 102, 75...130, 32, "合成铜管、弦乐、低鼓", .energetic, "弦乐铺陈，铜管与低鼓进入高潮", .brass, .strings, .bass, .cinematic, .orchestral)
        case .lofi: make(.genre, "Laid-Back Lo-fi", 76, 58...90, 24, "电钢琴、柔和贝司、松弛鼓组", .calm, "速度偏慢，鼓点稍稍错开", .electricPiano, .pad, .upright, .jazz, .broken)
        case .ambient: make(.genre, "Cool Ambient", 68, 48...84, 30, "空气合成层、长音、稀疏钢琴", .spacious, "淡入和声与很少的旋律", .piano, .pad, .air, .suspended, .drone)
        case .children: make(.genre, "Playful Music Box", 90, 68...112, 18, "八音盒、马林巴", .playful, "明亮小旋律与三拍律动", .bells, .marimba, nil, .major, .waltz)
        case .festival: make(.genre, "Festive Gong and Drum", 115, 94...148, 18, "合成锣鼓、竹笛、弹拨筝", .festive, "锣鼓碰点，节日感明显", .flute, .pluckedZither, nil, .pentatonic, .festival)
        case .intro: make(.scene, "Opening Signature", 108, 80...145, 8, "钟声、短铜管、低鼓", .energetic, "开头提示、短促展开与收点", .bells, .brass, .bass, .cinematic, .opening)
        case .outro: make(.scene, "Closing Resolution", 75, 55...100, 12, "钢琴、柔软弦乐", .calm, "旋律渐疏，最后落在主和弦", .piano, .strings, nil, .major, .ending)
        case .narration: make(.scene, "Narration Underscore", 72, 55...95, 26, "静音感电钢琴、空气合成层", .focused, "低动态，给人声留空间", .electricPiano, .pad, nil, .suspended, .drone)
        case .transition: make(.scene, "Transition Sweep", 116, 92...150, 6, "合成扫音、钟声、短鼓", .focused, "短渐强后落点，适合转场", .bells, .sweep, nil, .suspended, .transition)
        case .ad: make(.scene, "Light Product Advert", 105, 88...125, 20, "马林巴、木吉他、轻鼓", .playful, "轻快而清楚，保留旁白空间", .marimba, .nylon, .bass, .major, .broken)
        case .bright: make(.scene, "Upbeat Short-Form Groove", 108, 90...132, 15, "明亮合成器、电贝司、轻快鼓组", .playful, "切分明确、适合短视频快剪", .synth, .electricPiano, .bass, .major, .electronic)
        }
    }

    private func make(_ category: MusicCategory, _ english: String, _ tempo: Int, _ range: ClosedRange<Int>,
                      _ length: Int, _ instruments: String, _ feel: MusicalColor, _ listening: String,
                      _ lead: MusicVoice, _ harmony: MusicVoice, _ bass: MusicVoice?, _ color: HarmonyColor,
                      _ groove: MusicGroove) -> StyleProfile {
        StyleProfile(category: category, english: english, tempo: tempo, tempoRange: range, length: length,
                     instruments: instruments, feel: feel, listening: listening,
                     lead: lead, harmony: harmony, bass: bass, color: color, groove: groove)
    }
}
