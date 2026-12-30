import AppKit
import SwiftUI

// โหมดจับเวลาในแท็บพูด: อ่านประโยคออกเสียง คำเปลี่ยนสีตามที่เครื่องได้ยิน จบแล้วได้เวลาและสถิติดีสุด

private let easyTwisters = [
    "Red lorry, yellow lorry.",
    "She sells seashells by the seashore.",
    "Three free throws.",
    "A big black bug bit a big black bear.",
    "I saw a kitten eating chicken in the kitchen.",
    "Fresh fried fish, fish fresh fried.",
    "Four fine fresh fish for you.",
    "We surely shall see the sun shine soon.",
    "A proper cup of coffee in a proper coffee cup.",
    "Which wristwatches are Swiss wristwatches?",
]

private let hardTwisters = [
    "Peter Piper picked a peck of pickled peppers.",
    "How much wood would a woodchuck chuck if a woodchuck could chuck wood?",
    "I scream, you scream, we all scream for ice cream.",
    "Betty Botter bought some butter, but she said the butter's bitter.",
    "The thirty-three thieves thought that they thrilled the throne throughout Thursday.",
    "Six slippery snails slid slowly seaward.",
    "If two witches would watch two watches, which witch would watch which watch?",
    "Whether the weather is warm, whether the weather is hot, we have to put up with the weather, whether we like it or not.",
    "Can you can a can as a canner can can a can?",
    "Fred fed Ted bread, and Ted fed Fred bread.",
]

enum SprintSet: String, CaseIterable, Identifiable {
    case easy = "ลิ้นพันง่าย", hard = "ลิ้นพันยาก", normal = "ประโยคทั่วไป", own = "ข้อความของฉัน"
    var id: String { rawValue }
}

// ตัดข้อความที่วางเป็นประโยค ประโยคยาวเกินอ่านรวดเดียวจะแบ่งเป็นท่อน
func sprintLines(_ text: String, limit: Int = 30) -> [String] {
    var lines: [String] = []
    let joined = text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
    joined.enumerateSubstrings(in: joined.startIndex..., options: .bySentences) { sentence, _, _, _ in
        let words = (sentence ?? "").split(separator: " ").map(String.init)
        for start in stride(from: 0, to: words.count, by: limit) {
            let part = words[start..<min(start + limit, words.count)].joined(separator: " ")
            // ข้ามท่อนที่ไม่มีคำอังกฤษ เครื่องฟังไม่ได้
            if part.range(of: "[A-Za-z]", options: .regularExpression) != nil { lines.append(part) }
        }
    }
    return lines
}

// พูดถึงคำที่เท่าไรแล้ว: เอาช่วงต้นที่สั้นที่สุดที่ตรงกับที่ได้ยินมากที่สุด คืนผลของช่วงนั้น
func sprintProgress(expected: String, heard: String) -> [Bool] {
    let words = normalizedWords(expected)
    guard !words.isEmpty, !normalizedWords(heard).isEmpty else { return [] }
    var best: [Bool] = [], score = 0
    for length in 1...words.count {
        let result = compare(expected: words.prefix(length).joined(separator: " "), actual: heard).map(\.ok)
        let hits = result.filter { $0 }.count
        if hits > score { score = hits; best = result }
    }
    return best
}

@MainActor
final class Sprint: ObservableObject {
    @Published private(set) var sentence = easyTwisters[0]
    @Published private(set) var states: [Bool] = []   // คำที่ผ่านไปแล้ว ตรงไหม
    @Published private(set) var recording = false
    @Published private(set) var startedAt: Date?
    @Published private(set) var seconds: Double?      // เวลาของรอบที่จบแล้ว
    @Published private(set) var done = false
    @Published private(set) var best: Double?
    @Published private(set) var heard = ""
    @Published private(set) var message = ""
    @Published private(set) var set = SprintSet(rawValue: UserDefaults.standard.string(forKey: "sprintSet") ?? "") ?? .easy

    private var own = UserDefaults.standard.stringArray(forKey: "sprintOwn") ?? []
    private var index = UserDefaults.standard.integer(forKey: "sprintIndex")
    private let recorder = Recorder()
    private var session = 0
    private var lastHeard: Date?

    init() { load() }

    var lines: [String] {
        switch set {
        case .easy: easyTwisters
        case .hard: hardTwisters
        case .normal: drills.map(\.en)
        case .own: own
        }
    }
    var position: String { lines.isEmpty ? "" : "\(index + 1)/\(lines.count)" }
    var total: Int { normalizedWords(sentence).count }
    var correct: Int { states.filter { $0 }.count }

    private func load() {
        let all = lines
        if !all.indices.contains(index) { index = 0 }
        sentence = all.isEmpty ? "" : all[index]
        reset()
    }

    private func reset() {
        states = []
        heard = ""
        message = ""
        startedAt = nil
        seconds = nil
        done = false
        best = record()
    }

    func choose(_ new: SprintSet) {
        stop()
        set = new
        index = 0
        UserDefaults.standard.set(new.rawValue, forKey: "sprintSet")
        UserDefaults.standard.set(0, forKey: "sprintIndex")
        load()
    }

    func paste() {
        let found = sprintLines(NSPasteboard.general.string(forType: .string) ?? "")
        guard !found.isEmpty else {
            message = "ยังไม่พบข้อความภาษาอังกฤษที่ก๊อปไว้"
            return
        }
        own = found
        UserDefaults.standard.set(found, forKey: "sprintOwn")
        choose(.own)
    }

    func move(_ step: Int) {
        guard !lines.isEmpty else { return }
        stop()
        index = (index + step + lines.count) % lines.count
        UserDefaults.standard.set(index, forKey: "sprintIndex")
        load()
    }

    // เวลาดีที่สุดของประโยคนี้ นับเฉพาะรอบที่ตรงอย่างน้อย 9 ใน 10 คำ
    private func record() -> Double? {
        let text = sentence.replacingOccurrences(of: "'", with: "''")
        let value = History.rows("SELECT MIN(CAST(context AS REAL)) FROM events WHERE kind='พูด' AND output='\(text)' AND context IS NOT NULL AND correct * 10 >= total * 9")
        return value.first.flatMap { Double($0[0]) }
    }

    func toggle() {
        if recording { return finish() }
        guard !sentence.isEmpty else { return }
        stopSpeaking()
        stop()
        reset()
        let current = session
        recording = true
        Recorder.authorize { [weak self] problem in
            MainActor.assumeIsolated {
                guard let self, self.session == current, self.recording else { return }
                if let problem { return self.fail(problem) }
                do {
                    try self.recorder.start { text, final, error in
                        MainActor.assumeIsolated { self.receive(current, text, final, error) }
                    }
                } catch {
                    return self.fail(error.localizedDescription)
                }
                self.startedAt = Date()
                DispatchQueue.main.asyncAfter(deadline: .now() + 60) {
                    MainActor.assumeIsolated { if self.session == current { self.finish() } }
                }
            }
        }
    }

    func receive(_ current: Int, _ text: String?, _ final: Bool, _ error: String?) {
        guard session == current, !done else { return }
        if let text, !text.isEmpty, text != heard {
            heard = text
            if recording { lastHeard = Date() }
            states = sprintProgress(expected: sentence, heard: text)
            // ถึงคำสุดท้ายแล้ว หยุดจับเวลาเอง
            if recording && states.count == total && states.last == true { finish() }
        }
        if final || error != nil { conclude(error) }
    }

    // หยุดนาฬิกา: นับถึงตอนที่ได้ยินคำล่าสุด ไม่นับความเงียบก่อนกดหยุด
    private func finish() {
        guard recording else { return }
        recording = false
        if let startedAt, let lastHeard { seconds = max(0.1, lastHeard.timeIntervalSince(startedAt)) }
        recorder.finish()
        let current = session
        // บางครั้งผลสุดท้ายไม่มา
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            MainActor.assumeIsolated { if self.session == current { self.conclude(nil) } }
        }
    }

    private func conclude(_ error: String?) {
        guard !done else { return }
        if recording { finish() }
        recorder.cancel()
        guard !heard.isEmpty, let seconds else {
            startedAt = nil
            message = "ไม่ได้ยินเสียง ลองพูดใหม่" + (error.map { " (\($0))" } ?? "")
            return
        }
        done = true
        let result = compare(expected: sentence, actual: heard)
        states = result.map(\.ok)
        History.log("พูด", heard, sentence, correct: correct, total: result.count,
                    missed: result.filter { !$0.ok }.map(\.word), context: String(format: "%.1f", seconds))
        best = record()
    }

    private func fail(_ problem: String) {
        recorder.cancel()
        recording = false
        message = problem
    }

    func stop() {
        session += 1
        recording = false
        lastHeard = nil
        recorder.cancel()
        if !done { startedAt = nil; seconds = nil; states = [] }
    }
}

struct SprintView: View {
    @ObservedObject var model: Sprint

    // คำบนจอคงเครื่องหมายวรรคตอนไว้ คำที่ยังไม่ถึงเป็นสีจาง
    private var colored: Text {
        var next = 0
        return model.sentence.split(separator: " ").reduce(Text("")) { line, token in
            let count = normalizedWords(String(token)).count
            let range = next..<(next + count)
            next += count
            let part: Text
            if count > 0 && range.upperBound <= model.states.count {
                let ok = model.states[range].allSatisfy { $0 }
                part = Text(token).foregroundColor(ok ? .green : .red).underline(!ok)
            } else {
                part = Text(token).foregroundColor(model.recording || model.done ? .secondary : .primary)
            }
            return line + part + Text(" ")
        }
    }

    private var summary: String {
        guard model.done, let seconds = model.seconds else { return "" }
        let speed = Int((Double(model.total) / seconds * 60).rounded())
        return "ตรง \(model.correct) จาก \(model.total) คำ · \(speed) คำต่อนาที"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                TimelineView(.periodic(from: .now, by: 0.1)) { clock in
                    let running = model.recording ? model.startedAt.map { clock.date.timeIntervalSince($0) } : nil
                    Text(String(format: "%.1f", max(0, running ?? model.seconds ?? 0)))
                        .font(.ui(34, weight: .light, design: .rounded).monospacedDigit())
                        .foregroundStyle(theme)
                }
                Text("วินาที").foregroundStyle(.secondary)
                Spacer()
                if let best = model.best { Text(String(format: "ดีสุด %.1f", best)).foregroundStyle(.secondary) }
                SpeakButton(title: "ฟังตัวอย่าง") { speak(model.sentence, language: "en-US") }
                    .disabled(model.recording || model.sentence.isEmpty)
            }
            if model.sentence.isEmpty {
                Text("ก๊อปบทพูดภาษาอังกฤษของคุณ แล้วกด วางข้อความ").foregroundStyle(.secondary)
            } else {
                colored.font(.ui(22, weight: .medium)).lineSpacing(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !summary.isEmpty { Text(summary).foregroundStyle(.secondary) }
        }
        .padding(18)
        .glassCard(theme.opacity(0.10), radius: 16)
        Button { model.toggle() } label: {
            Label(model.recording ? "หยุด" : model.done ? "อีกครั้ง" : "เริ่มจับเวลา",
                  systemImage: model.recording ? "stop.fill" : "mic.fill")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(model.recording ? .stop : .main)
        .controlSize(.large)
        .keyboardShortcut(.return, modifiers: [])
        .disabled(model.sentence.isEmpty)
        HStack {
            Menu {
                Picker("ชุดประโยค", selection: Binding(get: { model.set }, set: { model.choose($0) })) {
                    ForEach(SprintSet.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.inline)
                Button("วางข้อความที่ก๊อปไว้") { model.paste() }
            } label: { Label(model.set.rawValue, systemImage: "square.stack") }
            .menuStyle(.button)
            .fixedSize()
            if model.set == .own { Button("วางข้อความ") { model.paste() } }
            Spacer()
            Text(model.position).font(.ui(10).monospacedDigit()).foregroundStyle(.secondary)
            Button { model.move(-1) } label: { Image(systemName: "chevron.left") }.help("ประโยคก่อนหน้า")
            Button { model.move(1) } label: { Image(systemName: "chevron.right") }.help("ประโยคต่อไป")
        }
        if !model.message.isEmpty {
            Text(model.message).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        if model.done {
            Text("เครื่องได้ยินว่า: \(model.heard)").foregroundStyle(.secondary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 0)
    }
}
