import AVFoundation
import Speech
import SwiftUI

// อัดเสียงจากไมค์แล้วให้ macOS แปลงเป็นข้อความ
final class Recorder {
    static var active = false  // ไมค์เปิดอยู่: ห้ามเล่นเสียงอ่าน ไม่งั้นไมค์จะเก็บเข้าไปด้วย
    private let engine = AVAudioEngine()
    private let recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    init(language: String = "en-US") {
        recognizer = SFSpeechRecognizer(locale: Locale(identifier: language))
    }

    static func authorize(_ done: @escaping (String?) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            guard status == .authorized else {
                return DispatchQueue.main.async {
                    done("ยังไม่ได้อนุญาตการรู้จำเสียง เปิดที่ การตั้งค่าระบบ > ความเป็นส่วนตัวและความปลอดภัย > การรู้จำคำพูด")
                }
            }
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                DispatchQueue.main.async {
                    done(granted ? nil : "ยังไม่ได้อนุญาตไมโครโฟน เปิดที่ การตั้งค่าระบบ > ความเป็นส่วนตัวและความปลอดภัย > ไมโครโฟน")
                }
            }
        }
    }

    // update: ข้อความที่ได้ยิน, จบแล้วหรือยัง, ข้อผิดพลาด
    func start(_ update: @escaping (String?, Bool, String?) -> Void) throws {
        cancel()
        guard let recognizer, recognizer.isAvailable else {
            throw AI.Failure(errorDescription: "ระบบรู้จำเสียงภาษาอังกฤษยังไม่พร้อมใช้")
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        // ปกติประมวลผลในเครื่อง ไม่ส่งเสียงออกไป เว้นแต่ผู้ใช้เปิดให้ภาษาอังกฤษใช้เซิร์ฟเวอร์ Apple
        let server = recognizer.locale.identifier.hasPrefix("en") && UserDefaults.standard.bool(forKey: "serverSpeech")
        if recognizer.supportsOnDeviceRecognition && !server { request.requiresOnDeviceRecognition = true }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { throw AI.Failure(errorDescription: "ไม่พบไมโครโฟน") }
        tapped = true
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
        engine.prepare()
        do { try engine.start() } catch { finish(); throw error }
        Self.active = true
        self.request = request
        // macOS บางรุ่นเริ่มข้อความใหม่หลังเว้นจังหวะพูด จึงต้องเก็บท่อนก่อนหน้าไว้ต่อกันเอง
        var kept = ""
        task = recognizer.recognitionTask(with: request) { result, error in
            var text = result?.bestTranscription.formattedString
            if let part = text, !kept.isEmpty, !part.lowercased().hasPrefix(kept.lowercased()) {
                text = part.isEmpty ? kept : kept + " " + part
            }
            if result?.speechRecognitionMetadata != nil, let text { kept = text }
            let final = result?.isFinal ?? false
            let message = error?.localizedDescription
            DispatchQueue.main.async { update(text, final, message) }
        }
    }

    // หยุดอัด แล้วรอผลสุดท้าย
    private var tapped = false
    func finish() {
        // เปลี่ยนหูฟังกลางคันเครื่องเสียงหยุดเองได้ จึงดูจากที่ติดตั้งไว้ ไม่ดูว่ายังทำงานอยู่ไหม
        guard tapped else { return }
        tapped = false
        Self.active = false
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
    }

    func cancel() {
        finish()
        task?.cancel()
        task = nil
        request = nil
    }
}

// เลือกชุดประโยคที่อยากฝึกได้ ปกติคละกันและมีประโยคที่เคยผิดของตัวเองปนอยู่
enum DrillSet: String, CaseIterable, Identifiable {
    case mix = "คละกัน", mine = "ประโยคของฉัน", life = "ชีวิตประจำวัน", study = "มหาวิทยาลัย", team = "ทีมและสตาร์ตอัป", work = "สัมภาษณ์ ประชุม พรีเซนต์"
    var id: String { rawValue }

    // drills เรียงเป็นกลุ่ม: 20 ข้อแรกทั่วไป แล้วกลุ่มละ 15
    func pool(mine: [Drill]) -> [Drill] {
        func group(_ start: Int, _ count: Int = 15) -> [Drill] { Array(drills.dropFirst(start).prefix(count)) }
        switch self {
        case .mix: return drills + mine + mine  // ของตัวเองออกบ่อยกว่า
        case .mine: return mine
        case .life: return group(0, 35)
        case .study: return group(35)
        case .team: return group(50)
        case .work: return group(65)
        }
    }
}

@MainActor
final class Listening: ObservableObject {
    @Published private(set) var sentence = drills[0]
    @Published var typed = ""
    @Published private(set) var checked: [(word: String, ok: Bool)] = []
    @Published private(set) var showing = false   // เปิดเฉลย

    @Published private(set) var target = drills[0]
    @Published private(set) var heard = ""
    @Published private(set) var spokenCheck: [(word: String, ok: Bool)] = []
    @Published private(set) var recording = false
    @Published private(set) var message = ""
    @Published var recalling = UserDefaults.standard.bool(forKey: "speakFromThai") {  // พูดจากภาษาไทย ไม่เห็นประโยคอังกฤษก่อน
        didSet { UserDefaults.standard.set(recalling, forKey: "speakFromThai"); peeked = false }
    }
    @Published private(set) var peeked = false
    @Published private(set) var round = 0

    @Published var group = DrillSet(rawValue: UserDefaults.standard.string(forKey: "drillSet") ?? "") ?? .mix {
        didSet {
            UserDefaults.standard.set(group.rawValue, forKey: "drillSet")
            nextSentence(play: false)
            nextTarget()
        }
    }
    var mine: () -> [Drill] = { [] }  // ประโยคที่เคยผิด จากสมุดทบทวน

    let sprint = Sprint()
    @Published var timed = UserDefaults.standard.bool(forKey: "speakTimed") {  // โหมดจับเวลาในแท็บพูด
        didSet { UserDefaults.standard.set(timed, forKey: "speakTimed"); stop() }
    }

    private let recorder = Recorder()
    private var session = 0  // กันผลจากรอบเก่ามาทับรอบใหม่

    init() {
        sentence = pick("ฟัง", not: nil)
        target = pick("พูด", not: sentence)
    }

    // ไม่เอาประโยคที่เพิ่งทำไป
    private func pick(_ kind: String, not current: Drill?) -> Drill {
        let own = mine()
        var pool = group.pool(mine: own)
        if pool.isEmpty { pool = drills }
        let recent = History.rows("SELECT output FROM events WHERE kind='\(kind)' ORDER BY id DESC LIMIT \(min(40, pool.count / 2))").map { $0[0] }
        let fresh = pool.filter { $0 != current && !recent.contains($0.en) }
        return fresh.randomElement() ?? pool.filter { $0 != current }.randomElement() ?? pool[0]
    }

    // สมุดพร้อมแล้ว เลือกข้อแรกใหม่จากชุดที่ผู้ใช้ตั้งไว้
    func begin() {
        sentence = pick("ฟัง", not: nil)
        target = pick("พูด", not: sentence)
    }
    var note: String { group == .mine && mine().isEmpty ? "ยังไม่มีประโยคของคุณ ระหว่างนี้ใช้ประโยคทั่วไปก่อน" : "" }

    func nextSentence(play: Bool = true) {
        sentence = pick("ฟัง", not: sentence)
        typed = ""
        checked = []
        showing = false
        round += 1
        if play { speak(sentence.en, language: "en-US", record: false) }
    }

    var perfect: Bool { !checked.isEmpty && checked.allSatisfy(\.ok) }

    func check() {
        guard checked.isEmpty, !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        checked = compare(expected: sentence.en, actual: typed)
        showing = perfect
        History.log("ฟัง", typed, sentence.en, correct: checked.filter(\.ok).count, total: checked.count,
                    missed: checked.filter { !$0.ok }.map(\.word))
    }

    // แก้คำตอบแล้วตรวจใหม่ได้ โดยยังไม่เห็นเฉลย
    func edited() { if !checked.isEmpty && !showing { checked = [] } }
    func reveal() { showing = true }

    func nextTarget() {
        stop()
        target = pick("พูด", not: target)
        heard = ""
        spokenCheck = []
        message = ""
        peeked = false
    }

    func peek() { peeked = true }

    func toggleRecording() {
        if recording { return finish() }
        stopSpeaking()
        session += 1
        let current = session
        heard = ""
        spokenCheck = []
        message = ""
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
                DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
                    MainActor.assumeIsolated { if self.session == current { self.finish() } }
                }
            }
        }
    }

    private func receive(_ current: Int, _ text: String?, _ final: Bool, _ error: String?) {
        guard session == current else { return }
        if let text, !text.isEmpty { heard = text }
        if final || error != nil {
            recorder.cancel()
            recording = false
            if !heard.isEmpty {
                spokenCheck = compare(expected: target.en, actual: heard)
                History.log("พูด", heard, target.en, correct: spokenCheck.filter(\.ok).count, total: spokenCheck.count,
                            missed: spokenCheck.filter { !$0.ok }.map(\.word))
            } else {
                message = "ไม่ได้ยินเสียง ลองพูดใหม่" + (error.map { " (\($0))" } ?? "")
            }
        }
    }

    private func finish() {
        recording = false
        recorder.finish()
    }

    private func fail(_ problem: String) {
        recorder.cancel()
        recording = false
        message = problem
    }

    func stop() {
        sprint.stop()
        session += 1
        recording = false
        recorder.cancel()
    }
}

// คำเขียว = ตรง คำแดงขีดเส้นใต้ = ไม่ตรง
struct WordResult: View {
    let words: [(word: String, ok: Bool)]
    var hideMissed = false  // ยังไม่เฉลย: คำที่พลาดเห็นเป็นช่องว่าง

    var body: some View {
        let correct = words.filter(\.ok).count
        VStack(alignment: .leading, spacing: 6) {
            Text(correct == words.count ? "ตรงทุกคำ" : "ตรง \(correct) จาก \(words.count) คำ").foregroundStyle(.secondary)
            words.reduce(Text("")) { line, item in
                line + Text(item.ok || !hideMissed ? item.word : "___").foregroundColor(item.ok ? .green : .red).underline(!item.ok && !hideMissed) + Text(" ")
            }
            .font(.ui(15, weight: .medium))
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct DrillPicker: View {
    @ObservedObject var model: Listening

    var body: some View {
        Menu {
            Picker("ชุดประโยค", selection: $model.group) {
                ForEach(DrillSet.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.inline)
        } label: { Label(model.group.rawValue, systemImage: "square.stack") }
        .menuStyle(.button)
        .fixedSize()
        .disabled(model.recording)
        .help("เลือกชุดประโยค")
    }
}

private struct DrillAnswer: View {
    let drill: Drill

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text(drill.en).font(.ui(16, weight: .semibold)).textSelection(.enabled)
                Text(drill.th).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer()
            SpeakButton { speak(drill.en, language: "en-US") }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }
}

struct DictationView: View {
    @ObservedObject var model: Listening

    var body: some View {
        HStack {
            Text("ฟังแล้วพิมพ์ตามที่ได้ยิน").foregroundStyle(.secondary)
            Spacer()
            DrillPicker(model: model)
        }
        if !model.note.isEmpty { Text(model.note).font(.ui(10)).foregroundStyle(.secondary) }
        Button { speak(model.sentence.en, language: "en-US") } label: {
            Label("ฟังประโยค", systemImage: "play.fill").frame(maxWidth: .infinity)
        }
        .controlSize(.large)
        .buttonStyle(GlassButton(color: model.typed.isEmpty ? theme : nil))
        InputBox(text: $model.typed, placeholder: "พิมพ์แล้วกด Return", focusKey: model.round)
            .onChange(of: model.typed) { model.edited() }
        HStack {
            if model.showing {
                Button("ประโยคต่อไป") { model.nextSentence() }.buttonStyle(.main).keyboardShortcut(.return, modifiers: [])
            } else {
                Button("ตรวจ") { model.check() }.buttonStyle(.main).keyboardShortcut(.return, modifiers: [])
                    .disabled(model.typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if !model.checked.isEmpty { Button("ดูเฉลย") { model.reveal() } }
                Spacer()
                Button("ข้าม") { model.nextSentence() }
            }
        }
        if !model.checked.isEmpty {
            WordResult(words: model.checked, hideMissed: !model.showing)
            if !model.showing {
                Text("ฟังซ้ำแล้วแก้คำที่หายไปได้เลย").font(.ui(10)).foregroundStyle(.secondary)
            }
        }
        if model.showing { DrillAnswer(drill: model.sentence) }
        Spacer(minLength: 0)
    }
}

struct SpeakingView: View {
    @ObservedObject var model: Listening

    private var visible: Bool { !model.recalling || model.peeked || !model.spokenCheck.isEmpty }

    private var mode: Binding<Int> {
        Binding(get: { model.timed ? 2 : model.recalling ? 1 : 0 }) { value in
            if value < 2 { model.recalling = value == 1 }
            model.timed = value == 2
        }
    }

    var body: some View {
        GlassPicker(mode, [(0, "อ่านออกเสียง"), (1, "พูดจากภาษาไทย"), (2, "จับเวลา")])
            .disabled(model.recording)
        if model.timed { SprintView(model: model.sprint) } else { practice }
    }

    @ViewBuilder private var practice: some View {
        VStack(alignment: .leading, spacing: 8) {
            if visible {
                HStack(alignment: .top) {
                    Text(model.target.en).font(.ui(20, weight: .semibold))
                    Spacer()
                    SpeakButton(title: "ฟังตัวอย่าง") { speak(model.target.en, language: "en-US") }.disabled(model.recording)
                }
                Text(model.target.th).foregroundStyle(.secondary)
            } else {
                Text(model.target.th).font(.ui(20, weight: .semibold))
                Text("นึกเป็นภาษาอังกฤษ แล้วพูดออกมาเลย").foregroundStyle(.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .glassCard(theme.opacity(0.10), radius: 16)
        Button { model.toggleRecording() } label: {
            Label(model.recording ? "หยุด" : model.spokenCheck.isEmpty ? "เริ่มพูด" : "พูดอีกครั้ง",
                  systemImage: model.recording ? "stop.fill" : "mic.fill")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(model.recording ? .stop : .main)
        .controlSize(.large)
        HStack {
            DrillPicker(model: model)
            Spacer()
            if !visible { Button("ดูเฉลย") { model.peek() }.disabled(model.recording) }
            Button("ประโยคต่อไป") { model.nextTarget() }
        }
        if !model.message.isEmpty {
            Text(model.message).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        if !model.heard.isEmpty {
            Text("เครื่องได้ยินว่า: \(model.heard)")
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        if !model.spokenCheck.isEmpty {
            WordResult(words: model.spokenCheck)
            if model.recalling && !model.spokenCheck.allSatisfy(\.ok) {
                Text("เทียบกับเฉลยเท่านั้น พูดแบบอื่นที่ความหมายเดียวกันก็ใช้ได้").font(.ui(10)).foregroundStyle(.secondary)
            }
        }
        Spacer(minLength: 0)
    }
}
