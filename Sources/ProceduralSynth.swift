import Foundation

struct MusicCues {
    let feel: MusicalColor
    let requestedInstrument: MusicVoice?
    let drums: Bool

    init(_ request: MusicRequest) {
        let words = request.prompt.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        func contains(_ variants: [String]) -> Bool { variants.contains { words.contains($0) } }
        let moods: [(MusicalColor, [String])] = [
            (.eerie, ["悬疑", "诡异", "mystery", "eerie"]),
            (.tense, ["紧张", "紧迫", "惊险", "tense", "suspense"]),
            (.sad, ["悲伤", "失落", "忧伤", "melancholy", "sad"]),
            (.energetic, ["热血", "激昂", "冲刺", "energetic", "triumphant"]),
            (.calm, ["治愈", "心安", "平静", "舒缓", "calm", "peaceful"]),
            (.playful, ["俏皮", "搞笑", "轻快", "playful", "upbeat"]),
            (.festive, ["喜庆", "festive"]),
            (.warm, ["温馨", "温暖", "怀念", "warm", "nostalgic"]),
        ]
        feel = moods.first { contains($0.1) }?.0 ?? request.style.profile.feel
        let palette: [(MusicVoice, [String])] = [
            (.electricPiano, ["电钢琴", "electric piano"]),
            (.piano, ["钢琴独奏", "钢琴为主", "主奏钢琴", "solo piano", "prominent piano"]),
            (.pluckedZither, ["古筝", "guzheng", "zither"]),
            (.flute, ["竹笛", "长笛", "bamboo flute", "solo flute"]),
            (.electricGuitar, ["电吉他", "electric guitar"]),
            (.nylon, ["木吉他", "指弹", "acoustic guitar", "fingerpicked guitar"]),
            (.strings, ["弦乐为主", "主奏弦乐", "lead strings"]),
            (.piano, ["钢琴", "piano"]),
        ]
        requestedInstrument = palette.first { contains($0.1) }?.0
        drums = !contains(["不要鼓", "无鼓伴奏", "不加鼓", "无鼓 ", "无鼓，", "无鼓、", "无鼓；", "无鼓。", "不带鼓", "no drums", "drumless", "no percussion"])
            && !words.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)).hasSuffix("无鼓")
    }
}

private struct SongRandom {
    private var state: UInt64

    init(_ request: MusicRequest) {
        let text = request.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let hash = text.utf8.reduce(14_695_981_039_346_656_037 as UInt64) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
        state = hash ^ (UInt64(truncatingIfNeeded: request.seed) &* 0x9E37_79B9_7F4A_7C15)
    }

    mutating func unit() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        return Double(soundHash(state) >> 11) / 9_007_199_254_740_992
    }

    mutating func index(_ count: Int) -> Int { min(count - 1, Int(unit() * Double(count))) }
}

@inline(__always) private func soundHash(_ seed: UInt64) -> UInt64 {
    var z = seed
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
}

private struct Rhythm {
    var meter: Double = 4
    let melody: [Double]
    let comp: [Double]
    let bass: [Double]
    var kick: [Double] = []
    var snare: [Double] = []
    var hats: [Double] = []
    var hits: [Double] = []
    var snareSound: MusicVoice = .snare
    var hitSound: MusicVoice = .wood
    var chordLength: Double = 1.1

    init(_ groove: MusicGroove) {
        switch groove {
        case .fingerpick:
            self.init(melody: [0, 0.72, 1.5, 2.17, 2.74, 3.48], comp: [0, 2.68], bass: [0, 2], chordLength: 1.7)
        case .shuffle:
            self.init(melody: [0, 0.67, 1.0, 1.66, 2.67, 3.31], comp: [0.67, 2.66], bass: [0, 1, 2, 3],
                      kick: [0, 2], snare: [1, 3], hats: [0, 0.67, 1, 2, 2.67, 3], snareSound: .brush, chordLength: 1.2)
        case .rock:
            self.init(melody: [0, 0.5, 1.25, 1.8, 2, 2.7, 3.45], comp: [0, 0.5, 1, 1.5, 2.0, 2.5, 3.0, 3.5],
                      bass: [0, 0.75, 1.5, 2, 2.75, 3.5], kick: [0, 0.75, 2, 2.5], snare: [1, 3],
                      hats: [0, 0.5, 1, 1.5, 2, 2.5, 3, 3.5], chordLength: 0.43)
        case .electronic:
            self.init(melody: [0, 0.43, 0.76, 1.53, 2.14, 2.52, 3.05, 3.55], comp: [0, 1.5, 2.75],
                      bass: [0.5, 1.5, 2.5, 3.5], kick: [0, 1, 2, 3], snare: [1, 3], hats: [0.5, 1.5, 2.5, 3.5], chordLength: 1.18)
        case .broken:
            self.init(melody: [0.21, 0.96, 1.63, 2.54, 3.13], comp: [0.04, 2.52], bass: [0, 1.72, 2.75],
                      kick: [0, 1.81, 2.52], snare: [1.09, 3.08], hats: [0.66, 1.5, 2.2, 3.63], hits: [3.8], snareSound: .brush, chordLength: 1.68)
        case .lyrical:
            self.init(melody: [0, 1.14, 2.53, 3.32], comp: [0], bass: [0], chordLength: 4.15)
        case .drone:
            self.init(melody: [0.8, 2.75], comp: [0], bass: [0], hits: [2.5], chordLength: 4.3)
        case .pulse:
            self.init(melody: [0, 0.76, 1.52, 2, 2.78, 3.52], comp: [0, 0.76, 1.52, 2, 2.78, 3.52],
                      bass: [0, 1.0, 2.03, 3.02], kick: [0, 2, 3.53], snare: [2.76], hats: [1.5, 2.5, 3.51], chordLength: 0.40)
        case .orchestral:
            self.init(melody: [0, 1.32, 2.1, 2.8, 3.43], comp: [0, 2.06], bass: [0, 2.08], kick: [0, 2.65],
                      hits: [0], hitSound: .gong, chordLength: 2.3)
        case .festival:
            self.init(melody: [0, 0.5, 0.9, 1.47, 2, 2.5, 3.06, 3.45], comp: [0.5, 1.7, 2.42, 3.5], bass: [],
                      kick: [0, 0.75, 1.5, 2, 2.8, 3.58], hits: [0, 2, 3.48], hitSound: .gong, chordLength: 0.68)
        case .waltz:
            self.init(meter: 3, melody: [0, 0.66, 1.2, 1.86, 2.38], comp: [0, 1, 2], bass: [0], hits: [2],
                      chordLength: 0.68)
        case .opening:
            self.init(melody: [0.04, 0.55, 1.16, 2.18, 2.94], comp: [0, 1.58, 3], bass: [0, 2], kick: [0, 2],
                      hits: [0, 3.6], hitSound: .gong, chordLength: 1.42)
        case .ending:
            self.init(melody: [0, 1.26, 2.55], comp: [0], bass: [], chordLength: 4.1)
        case .transition:
            self.init(melody: [2.48], comp: [0], bass: [], kick: [3.14], hits: [3.17],
                      hitSound: .gong, chordLength: 3.72)
        }
    }

    private init(meter: Double = 4, melody: [Double], comp: [Double], bass: [Double], kick: [Double] = [],
                 snare: [Double] = [], hats: [Double] = [], hits: [Double] = [], snareSound: MusicVoice = .snare,
                 hitSound: MusicVoice = .wood, chordLength: Double) {
        self.meter = meter
        self.melody = melody
        self.comp = comp
        self.bass = bass
        self.kick = kick
        self.snare = snare
        self.hats = hats
        self.hits = hits
        self.snareSound = snareSound
        self.hitSound = hitSound
        self.chordLength = chordLength
    }
}

private struct VoiceSound {
    let table: [Double]
    let attack: Double
    let release: Double
    let decay: Double
    let noise: Double
    let dynamic: Double

    init(_ voice: MusicVoice) {
        let partials: [(Double, Double)]
        let shape: (Double, Double, Double, Double, Double)
        switch voice {
        case .nylon: partials = [(1, 1), (2, 0.38), (3, 0.44), (4, 0.18), (5, 0.15), (8, 0.05)]
            shape = (0.007, 0.14, 4.6, 0.01, 0.26)
        case .piano: partials = [(1, 1), (2, 0.37), (3, 0.19), (4, 0.13), (6, 0.03)]
            shape = (0.008, 0.27, 3.5, 0.019, 0.26)
        case .electricPiano: partials = [(1, 1), (2, 0.14), (3, 0.27), (5, 0.14), (7, 0.05)]
            shape = (0.011, 0.26, 2.6, 0, 0.22)
        case .pluckedZither: partials = [(1, 1), (2, 0.67), (3, 0.28), (5, 0.28), (7, 0.16), (9, 0.07)]
            shape = (0.003, 0.20, 6.6, 0.012, 0.31)
        case .flute: partials = [(1, 1), (2, 0.17), (3, 0.06), (5, 0.09)]
            shape = (0.078, 0.17, 0.8, 0.013, 0.19)
        case .strings: partials = [(1, 1), (2, 0.51), (3, 0.31), (4, 0.19), (5, 0.13), (6, 0.12), (8, 0.07)]
            shape = (0.10, 0.25, 0.23, 0.005, 0.19)
        case .brass: partials = [(1, 1), (2, 0.76), (3, 0.41), (4, 0.26), (5, 0.16), (8, 0.05)]
            shape = (0.072, 0.18, 0.54, 0.006, 0.23)
        case .pad: partials = [(1, 1), (2, 0.20), (3, 0.06), (4, 0.06)]
            shape = (0.29, 0.58, 0.18, 0, 0.15)
        case .synth: partials = [(1, 1), (2, 0.34), (3, 0.51), (5, 0.26), (7, 0.11), (9, 0.07)]
            shape = (0.012, 0.13, 1.14, 0, 0.23)
        case .electricGuitar: partials = [(1, 1), (2, 0.10), (3, 0.73), (4, 0.09), (5, 0.41), (7, 0.31), (9, 0.23)]
            shape = (0.012, 0.13, 1.02, 0.012, 0.26)
        case .bass: partials = [(1, 1), (2, 0.36), (3, 0.21), (4, 0.06)]
            shape = (0.012, 0.11, 1.30, 0, 0.22)
        case .upright: partials = [(1, 1), (2, 0.58), (3, 0.24), (5, 0.06)]
            shape = (0.012, 0.14, 3.5, 0.004, 0.22)
        case .bells: partials = [(1, 1), (2, 0.24), (3, 0.56), (5, 0.31), (8, 0.17)]
            shape = (0.003, 0.39, 5.7, 0, 0.19)
        case .marimba: partials = [(1, 1), (2, 0.12), (4, 0.34), (9, 0.04)]
            shape = (0.004, 0.095, 6.9, 0, 0.29)
        case .air: partials = [(1, 1), (2, 0.13)]
            shape = (0.55, 0.55, 0.25, 0.032, 0.09)
        case .sweep: partials = [(1, 1), (2, 0.31)]
            shape = (0.54, 0.49, 0.2, 0.60, 0.14)
        case .kick: partials = [(1, 1), (2, 0.12)]
            shape = (0.004, 0.07, 17, 0.012, 0.40)
        case .snare: partials = [(1, 1), (3, 0.33)]
            shape = (0.003, 0.085, 14, 0.71, 0.28)
        case .hat: partials = [(1, 1), (3, 0.82), (8, 0.32)]
            shape = (0.002, 0.047, 30, 0.89, 0.16)
        case .brush: partials = [(1, 1), (4, 0.31)]
            shape = (0.014, 0.11, 12, 0.74, 0.13)
        case .wood: partials = [(1, 1), (2, 0.39), (4, 0.18)]
            shape = (0.002, 0.07, 17, 0.062, 0.18)
        case .gong: partials = [(1, 1), (2, 0.36), (3, 0.64), (5, 0.45), (7, 0.31)]
            shape = (0.006, 0.35, 5.4, 0.064, 0.24)
        }
        let amplitude = partials.reduce(0) { $0 + $1.1 }
        table = (0...2048).map { sample in
            let phase = Double(sample) * 2 * .pi / 2048
            return partials.reduce(0) { $0 + sin(phase * $1.0) * $1.1 } / (0.60 * amplitude + 0.40)
        }
        (attack, release, decay, noise, dynamic) = shape
    }
}

private struct VoiceNote {
    let start: Int
    let end: Int
    let voice: MusicVoice
    let cyclesPerFrame: Double
    let left: Double
    let right: Double
    let salt: UInt64

    init(voice: MusicVoice, at: Double, length: Double, midi: Int, strength: Double, pan: Double, salt: UInt64) {
        let rate = Double(AudioRenderer.rate)
        start = Int(at * rate)
        end = start + max(64, Int(length * rate))
        self.voice = voice
        cyclesPerFrame = 440 * pow(2, Double(midi - 69) / 12) / rate
        left = strength * sqrt((1 - pan) / 2)
        right = strength * sqrt((1 + pan) / 2)
        self.salt = salt
    }
}

struct ProceduralSynth {
    private let score: [VoiceNote]
    private let voices: [MusicVoice: VoiceSound]
    private let frames: Int
    private let fadeIn: Double
    private let fadeOut: Double
    private var left = [Double](repeating: 0, count: AudioRenderer.framesPerBlock)
    private var right = [Double](repeating: 0, count: AudioRenderer.framesPerBlock)
    private var live: [VoiceNote] = []
    private var cursor = 0

    init(_ request: MusicRequest) {
        let score = Self.arrange(request)
        self.score = score
        voices = Dictionary(uniqueKeysWithValues: Set(score.map(\.voice)).map { ($0, VoiceSound($0)) })
        frames = request.seconds * AudioRenderer.rate
        fadeIn = Double(AudioRenderer.rate) * (request.loop ? 0.10 : 0.16)
        fadeOut = Double(AudioRenderer.rate) * (request.loop ? 0.12 : min(1.3, Double(request.seconds) / 4))
    }

    private static func arrange(_ request: MusicRequest) -> [VoiceNote] {
        let profile = request.style.profile
        let cues = MusicCues(request)
        let groove = Rhythm(profile.groove)
        let lead = cues.requestedInstrument ?? profile.lead
        let beat = 60 / Double(request.bpm)
        let length = Double(request.seconds)
        let bars = Int(ceil(length / (beat * groove.meter)))
        let harmony: HarmonyColor
        if cues.feel == .sad && profile.color == .major { harmony = .minor }
        else if cues.feel == .eerie && profile.color == .major { harmony = .dark }
        else { harmony = profile.color }
        let scale = harmony.scale
        var random = SongRandom(request)
        let progression = harmony.progressions[random.index(harmony.progressions.count)]
        let root = 48 + random.index(12)
        let contour = (0..<5).map { _ in random.index(scale.count) }
        var notes: [VoiceNote] = []

        func pitch(_ degree: Int) -> Int {
            scale[degree % scale.count] + 12 * (degree / scale.count)
        }

        func append(_ voice: MusicVoice, _ time: Double, _ duration: Double, _ note: Int, _ gain: Double, _ pan: Double) {
            guard time < length else { return }
            let human = 0.88 + 0.23 * random.unit()
            let salt = random.unit()
            notes.append(VoiceNote(voice: voice, at: time, length: min(length - time + 0.04, duration), midi: note,
                                   strength: gain * human, pan: pan, salt: UInt64(salt * 4_294_967_296)))
        }

        for bar in 0..<bars {
            let start = Double(bar) * groove.meter * beat
            let ending = !request.loop && bar == bars - 1 && bars > 1
            let degree = ending ? 0 : progression[bar % progression.count]
            let fundamental = root + pitch(degree)
            let section = Double(bar) / Double(max(1, bars - 1))
            let middle = section > 0.24 && section < 0.88
            let contourShift = (bar + random.index(contour.count)) % contour.count
            let accent = cues.feel.energy * (ending ? 0.75 : middle ? 1.04 : 0.89)
            let background = request.style == .narration ? 0.71 : 1
            let percussiveIntensity = background * accent * (cues.feel == .calm || cues.feel == .sad ? 0.61 : 0.95)
            let melodyLevel = profile.groove == .drone ? 0.38 : 0.62
            let strength = accent * background
            let octave = lead == .bells || lead == .marimba || lead == .electricGuitar ? 12 : 16
            let delay = profile.groove == .shuffle || profile.groove == .broken ? 0.034 : 0.014

            for (index, step) in groove.melody.enumerated() {
                if ending && step > 2.2 { continue }
                if index > 0 && random.unit() < (middle ? 0.11 : 0.26) { continue }
                let motif = contour[(index + contourShift) % contour.count]
                let onBeat = index == 0 || ending
                let note: Int
                if profile.groove == .rock {
                    note = fundamental + [0, 7, 0, 10, 12, 7][(index + contourShift) % 6]
                } else {
                    note = root + pitch(degree + (onBeat ? index % 2 * 2 : motif)) + octave
                }
                let gap = index + 1 < groove.melody.count ? groove.melody[index + 1] - step : groove.meter - step
                let linger = profile.groove == .drone || profile.groove == .lyrical ? 1.2 : 0.75
                append(lead, start + step * beat + (onBeat ? 0 : random.unit() * delay),
                       beat * max(0.22, min(1.6, gap * linger)) + (lead == .bells ? 0.29 : 0.11),
                       note, melodyLevel * strength * (onBeat ? 1.1 : 0.89),
                       Double(index % 3 - 1) * 0.19)
            }

            for (index, step) in groove.comp.enumerated() {
                let isSweep = profile.harmony == .sweep
                let offsets = profile.groove == .rock ? [0, 7, 12] : harmony == .jazz ?
                    [pitch(degree + 2) - pitch(degree), pitch(degree + 4) - pitch(degree), pitch(degree + 6) - pitch(degree)] :
                    [0, pitch(degree + 2) - pitch(degree), pitch(degree + 4) - pitch(degree)]
                for (voiceIndex, offset) in offsets.prefix(isSweep ? 1 : 3).enumerated() {
                    let pitchRegister = profile.groove == .rock ? 0 : 12
                    let tone = fundamental + offset + pitchRegister + (index % 2 == 1 && voiceIndex == 0 && profile.groove != .rock ? 12 : 0)
                    let offsetTime = profile.groove == .fingerpick || profile.groove == .rock ? Double(voiceIndex) * 0.013 : 0
                    let level = profile.groove == .rock ? 0.41 : (profile.groove == .drone ? 0.37 : 0.30)
                    append(profile.harmony, start + step * beat + offsetTime, groove.chordLength * beat,
                           tone, level * strength, Double(voiceIndex - 1) * 0.42)
                }
            }
            if let bass = profile.bass {
                for (index, step) in groove.bass.enumerated() {
                    let offset: Int
                    if profile.groove == .shuffle && index > 0 { offset = pitch(degree + index * 2) - pitch(degree) }
                    else { offset = index.isMultiple(of: 2) || profile.groove == .rock ? 0 : 7 }
                    append(bass, start + step * beat, beat * (profile.groove == .drone ? 3.4 : 0.79),
                           fundamental - 12 + offset, 0.63 * strength, 0)
                }
            }
            if cues.drums {
                for step in groove.kick { append(.kick, start + step * beat, 0.28, 34, 0.69 * percussiveIntensity, 0) }
                for step in groove.snare { append(groove.snareSound, start + step * beat, 0.21, 57, 0.58 * percussiveIntensity, 0.07) }
                for step in groove.hats { append(.hat, start + step * beat, 0.12, 81, 0.25 * percussiveIntensity, -0.27) }
                for step in groove.hits where profile.groove != .drone || bar % 2 == 1 {
                    append(groove.hitSound, start + step * beat, groove.hitSound == .gong ? 1.0 : 0.15,
                           groove.hitSound == .gong ? 44 : 83, 0.62 * percussiveIntensity, 0.30)
                }
            }
        }
        return notes.sorted { $0.start < $1.start }
    }

    mutating func render(into output: UnsafeMutableBufferPointer<Int16>, start: Int, count: Int) {
        let limit = start + count
        for index in 0..<count { left[index] = 0; right[index] = 0 }
        live.removeAll { $0.end <= start }
        while cursor < score.count && score[cursor].start < limit {
            live.append(score[cursor])
            cursor += 1
        }
        let rate = Double(AudioRenderer.rate)
        for note in live {
            guard let sound = voices[note.voice] else { continue }
            let panningL = note.left * sound.dynamic
            let panningR = note.right * sound.dynamic
            let duration = Double(note.end - note.start)
            let attack = max(1, min(duration * 0.44, sound.attack * rate))
            let release = max(1, min(duration * 0.61, sound.release * rate))
            let step = note.cyclesPerFrame * 2048
            let tone = sound.table
            let slope = sound.decay / rate
            for frame in max(start, note.start)..<min(limit, note.end) {
                let n = frame - note.start
                let age = Double(n)
                let ramp = min(1, age / attack, (duration - age) / release)
                let soften = 1 + age * slope
                var phase = age * step
                if note.voice == .kick {
                    phase += 2260 * min(1, (age / rate) * 15 / (1 + (age / rate) * 15))
                } else if note.voice == .sweep {
                    phase += 2048 * (age / rate) * (age / rate) * 41
                }
                let floorPhase = Int(phase)
                let cell = floorPhase & 2047
                let oscillator = tone[cell] + (tone[cell + 1] - tone[cell]) * (phase - Double(floorPhase))
                let noise: Double
                if sound.noise > 0 {
                    let entropy = soundHash(UInt64(n) &+ note.salt)
                    noise = (Double(entropy >> 48) / 32768 - 1) * sound.noise
                } else { noise = 0 }
                let swept = note.voice == .sweep ? min(1, age / max(1, duration * 0.62)) : 1
                let sample = (oscillator * (1 - sound.noise) + noise) * ramp * swept / (soften * soften)
                left[frame - start] += sample * panningL
                right[frame - start] += sample * panningR
            }
        }
        for index in 0..<count {
            let frame = start + index
            let gain = min(1, Double(frame) / fadeIn, Double(frames - 1 - frame) / fadeOut) * 1.19
            output[2 * index] = Self.pcm(left[index] * gain)
            output[2 * index + 1] = Self.pcm(right[index] * gain)
        }
    }

    @inline(__always) private static func pcm(_ value: Double) -> Int16 {
        let soft = value / (1 + 0.50 * abs(value))
        return Int16(min(0.98, max(-0.98, soft)) * 32767)
    }
}
