import AppKit
import AVFoundation
import SwiftUI

// ลิงก์ของปุ่มฝั่งขวา แก้ตรงนี้แล้วรัน build.sh ใหม่

// MARK: - AI (เรียกโปรแกรม AI ในเครื่อง ตัวที่เลือกไว้ใน engine.swift)

enum AI {
    static func findClaude() -> String? {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        var paths = ["\(home)/.local/bin/claude", "\(home)/.claude/local/claude",
                     "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
        let nvm = "\(home)/.nvm/versions/node"
        let versions = (try? fm.contentsOfDirectory(atPath: nvm)) ?? []
        paths += versions.sorted { $0.compare($1, options: .numeric) == .orderedDescending }
            .map { "\(nvm)/\($0)/bin/claude" }
        return paths.first { fm.isExecutableFile(atPath: $0) }
    }

    struct Failure: LocalizedError {
        let errorDescription: String?
    }

    // careful: ให้ AI คิดก่อนตอบ ใช้กับงานตรวจประโยค ซึ่งแม่นขึ้นมากโดยช้าลงเล็กน้อย
    static func ask(system: String, text: String, careful: Bool = false, engine: Engine = .current) async throws -> String {
        guard let program = engine.program else {
            throw Failure(errorDescription: "หา \(engine.name) ในเครื่องไม่เจอ เลือก AI ตัวอื่นได้ที่มุมขวาบน")
        }
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try run(program, engine, system, text, careful) })
            }
        }
    }

    private static func run(_ program: String, _ engine: Engine, _ system: String, _ text: String, _ careful: Bool) throws -> String {
        // โฟลเดอร์ว่างของแต่ละครั้ง AI จึงไม่เห็นไฟล์งานใด ๆ
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ScreenTools-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let call = try engine.call(system: system, text: text, careful: careful, folder: folder)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = call.arguments
        let bin = (program as NSString).deletingLastPathComponent
        process.environment = ProcessInfo.processInfo.environment
            .merging(["PATH": "\(bin):/usr/bin:/bin:/usr/sbin:/sbin"]) { $1 }
            .merging(call.environment) { $1 }
        process.currentDirectoryURL = folder

        // คำเตือนของโปรแกรมแยกลงไฟล์ จะได้ไม่ปนกับคำตอบ
        let log = folder.appendingPathComponent("log.txt")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = try FileHandle(forWritingTo: log)
        try process.run()
        let timeout = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 90, execute: timeout)
        try? input.fileHandleForWriting.write(contentsOf: Data(call.input.utf8))
        try? input.fileHandleForWriting.close()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        timeout.cancel()

        let raw = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        let reply = engine.answer(raw, program: program)
        if process.terminationStatus == 0 && !reply.isEmpty { return reply }
        let errors = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        throw Failure(errorDescription: reason(engine, raw + "\n" + errors))
    }

    private static func reason(_ engine: Engine, _ detail: String) -> String {
        let low = detail.lowercased(), other = "เลือก AI ตัวอื่นได้ที่มุมขวาบน"
        if ["authentication required", "not logged in", "log in", "login", "sign in", "unauthorized", "401"].contains(where: low.contains) {
            return "\(engine.name) ยังไม่ได้ล็อกอิน \(other)"
        }
        if ["quota", "rate limit", "usage limit", "limit reached", "429"].contains(where: low.contains) {
            var back = ""
            if let found = low.range(of: "resets in [0-9]+h", options: .regularExpression),
               let hours = Int(low[found].filter(\.isNumber)) {
                back = hours >= 48 ? " จะกลับมาในอีกราว \(Int((Double(hours) / 24).rounded())) วัน" : " จะกลับมาในอีกราว \(hours + 1) ชั่วโมง"
            }
            return "โควตา \(engine.name) หมดแล้ว\(back) \(other)"
        }
        let last = detail.split(separator: "\n").last.map { String($0.prefix(160)) } ?? ""
        return "\(engine.name) ไม่ตอบ \(other)" + (last.isEmpty ? "" : " (\(last))")
    }
}

// MARK: - อ่านออกเสียง

let synthesizer = AVSpeechSynthesizer()

// ถ้าดาวน์โหลดเสียงคุณภาพสูง (Premium/Enhanced) ไว้ ให้ใช้เสียงนั้นแทนเสียงพื้นฐาน
func bestVoice(_ language: String) -> AVSpeechSynthesisVoice? {
    if language == "en-US", let chosen = AVSpeechSynthesisVoice(identifier: systemEnglishVoice()),
       chosen.quality != .default {
        return chosen
    }
    let favorites = ["Ava", "Zoe", "Samantha", "Kanya"]
    func rank(_ voice: AVSpeechSynthesisVoice) -> (Int, Int) {
        (voice.quality.rawValue, -(favorites.firstIndex { voice.name.hasPrefix($0) } ?? favorites.count))
    }
    let best = AVSpeechSynthesisVoice.speechVoices()
        .filter { $0.language == language && $0.quality != .default }
        .max { rank($0) < rank($1) }
    return best ?? AVSpeechSynthesisVoice(language: language)
}

// ความเร็วเสียงที่เลือกไว้ (จำค่าไว้แม้ปิดเครื่อง)
func speechSpeed() -> Double {
    let saved = UserDefaults.standard.double(forKey: "speechSpeed")
    return saved > 0 ? saved : 1.0
}

// เสียงอังกฤษที่เลือกไว้ใน การตั้งค่าระบบ > เนื้อหาคำพูด
func systemEnglishVoice() -> String {
    let list = UserDefaults(suiteName: "com.apple.Accessibility")?
        .array(forKey: "SpokenContentDefaultVoiceSelectionsByLanguage") ?? []
    guard let index = list.firstIndex(where: { $0 as? String == "en" }), index + 1 < list.count else { return "" }
    return (list[index + 1] as? [String: Any])?["voiceId"] as? String ?? ""
}

// เสียง Siri เปิดให้แอปเรียกตรง ๆ ไม่ได้ ต้องสั่งผ่านคำสั่ง say ซึ่งพูดด้วยเสียงของระบบ
var sayProcess: Process?

func isSiriVoice(_ id: String) -> Bool { id.contains("gryphon") || id.contains("siri") }

func sayWithSystemVoice(_ text: String) -> Bool {
    let process = Process(), input = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/say")
    // ความเร็วปกติใช้ตามที่ตั้งไว้ในระบบ
    process.arguments = speechSpeed() == 1.0 ? [] : ["-r", String(Int(180 * speechSpeed()))]
    process.standardInput = input
    do { try process.run() } catch { return false }
    input.fileHandleForWriting.write(Data(text.utf8))
    try? input.fileHandleForWriting.close()
    sayProcess = process
    return true
}

func stopSpeaking() {
    synthesizer.stopSpeaking(at: .immediate)
    if sayProcess?.isRunning == true { sayProcess?.terminate() }
    sayProcess = nil
}

func speak(_ text: String, language: String, record: Bool = true) {
    guard !Recorder.active else { return }
    if record { History.log("ฟังเสียงอ่าน", text) }
    stopSpeaking()
    if language == "en-US" && isSiriVoice(systemEnglishVoice()) && sayWithSystemVoice(text) { return }
    let utterance = AVSpeechUtterance(string: text)
    utterance.voice = bestVoice(language)
    utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(speechSpeed())
    synthesizer.speak(utterance)
}

// MARK: - สถานะของหน้าต่างเครื่องมือ

enum Tab: String, CaseIterable {
    case translate = "แปลภาษา"
    case practice = "แต่งประโยค"
    case vocab = "ทบทวน"
    case dictation = "ฟัง"
    case speaking = "พูด"
    case chat = "คุย"
    case report = "สรุป"

    var symbol: String {
        switch self {
        case .translate: "character.bubble"
        case .practice: "pencil.line"
        case .vocab: "star"
        case .dictation: "ear"
        case .speaking: "mic"
        case .chat: "bubble.left.and.bubble.right"
        case .report: "chart.bar"
        }
    }
}

@MainActor
final class Store: ObservableObject {
    @Published var tab = Tab.translate { didSet {
        if tab != .speaking { listening.stop() }
        if tab != .chat { chat.stop() }
        if tab == .vocab { review.resume(cards) } else { review.close() }
        // เตรียมโจทย์ของวันไว้ก่อน พอเปิดหน้าแต่งประโยคจะได้ไม่ต้องรอ
        if tab != .translate { practiceModel.refreshIfNeeded() }
        if tab == .chat && chat.isVisible() { chat.startIfNeeded() }
    } }
    let translator = Translator()
    let practiceModel = Practice()
    let review = Review()
    let listening = Listening()
    let chat = Chat()
    let daily = Daily()

    @Published private(set) var cards = VocabFile.load()
    @Published var saveError = ""

    static let autoPerDay = 5  // เก็บประโยคที่ผิดให้เองวันละไม่เกินนี้ จะได้ทบทวนไหว

    init() {
        daily.dueCount = { [unowned self] in dueCards.count }
        review.due = { [unowned self] in dueCards }
        review.save = { [unowned self] card in
            _ = update(cards.map { $0.id == card.id ? card : $0 })
            daily.reload()
        }
        practiceModel.savedWords = { [unowned self] in words }
        practiceModel.onMistake = { [unowned self] in keepMistake(thai: $0, english: $1, also: $2) }
        chat.onMistake = { [unowned self] in _ = keepMistake(thai: $0, english: $1, also: []) }
        chat.keep = { [unowned self] in saveRecall(thai: $0, english: $1) }
        chat.helper.save = { [unowned self] in saveRecall(thai: $0, english: $1) }
        listening.mine = { [unowned self] in
            cards.filter { $0.recall == true && (4...14).contains(normalizedWords($0.term).count) }
                .map { Drill(en: $0.term, th: $0.meaning) }
        }
        listening.begin()
        daily.reload()
    }

    var words: [String] { cards.filter { $0.recall != true }.map(\.term) }
    var dueCards: [Card] { cards.filter { $0.due <= Date() }.sorted { $0.due < $1.due } }

    private func has(_ english: String) -> Bool { cards.contains { sameSentence($0.term, english) } }

    // กดเก็บเองจากหน้าแปล
    func keep(_ card: Card) -> String {
        guard !has(card.term) else { return "มีในสมุดแล้ว" }
        var card = card
        card.added = Date()
        guard update(cards + [card]) else { return saveError }
        History.log("เก็บคำ", card.term, card.meaning)
        return "เก็บแล้ว อยู่ในแท็บทบทวน"
    }

    // ประโยคที่อยากพูดให้ได้: ถามใหม่ตั้งแต่พรุ่งนี้
    func saveRecall(thai: String, english: String) {
        guard !thai.isEmpty, !has(english) else { return }
        _ = update(cards + [Card(term: english, meaning: thai, due: StudyDay.start(plus: 1), recall: true, added: Date())])
    }

    // ประโยคที่เพิ่งผิด เก็บให้เอง คืนค่าว่ามีอยู่ในสมุดแล้วหรือเพิ่งเก็บ
    func keepMistake(thai: String, english: String, also: [String]) -> Bool {
        guard !thai.isEmpty, (3...18).contains(normalizedWords(english).count) else { return false }
        if let index = cards.firstIndex(where: { sameSentence($0.term, english) }) {
            // มีอยู่แล้วแต่ยังพลาด: ดึงมาถามพรุ่งนี้
            var known = cards
            known[index].due = min(known[index].due, StudyDay.start(plus: 1))
            return update(known)
        }
        let today = StudyDay.start()
        guard cards.filter({ $0.auto == true && ($0.added ?? .distantPast) >= today }).count < Self.autoPerDay else { return false }
        return update(cards + [Card(term: english, meaning: thai, due: StudyDay.start(plus: 1), recall: true,
                                    also: also.isEmpty ? nil : also, added: Date(), auto: true)])
    }

    func unused(_ deck: Deck) -> [Card] { deck.cards.filter { !has($0.term) } }

    func addFrom(_ deck: Deck) {
        let new = unused(deck).prefix(Deck.batch).map { item -> Card in
            var card = item
            card.id = UUID()
            card.added = Date()
            card.due = Date()
            return card
        }
        guard !new.isEmpty, update(cards + new) else { return }
        History.log("เติมข้อใหม่", deck.name)
        review.resume(cards)
    }

    func delete(_ card: Card) {
        History.log("ลบคำ", card.term)
        _ = update(cards.filter { $0.id != card.id })
    }

    func open(_ tab: Tab) {
        self.tab = tab
        daily.reload()
    }

    func train(_ topic: String) {
        practiceModel.train(topic)  // ตั้งเรื่องก่อนเปิดแท็บ ไม่งั้นแท็บจะขอโจทย์เรื่องเดิม
        tab = .practice
    }

    private func update(_ new: [Card]) -> Bool {
        do {
            try VocabFile.save(new)
            cards = new
            saveError = ""
            return true
        } catch {
            saveError = "บันทึกสมุดไม่สำเร็จ: \(error.localizedDescription)"
            return false
        }
    }
}

// MARK: - หน้าจอ

// ช่องพิมพ์ที่สูงตามเนื้อหา เกิน maxHeight แล้วค่อยเลื่อนในช่อง
struct InputBox: View {
    @Binding var text: String
    var minHeight: CGFloat = 52
    var maxHeight: CGFloat = 220
    var placeholder = ""
    var focusKey: Int? = nil  // ใส่ค่าแล้วเคอร์เซอร์จะมารอในช่องนี้ และกลับมาอีกเมื่อค่าเปลี่ยน
    @FocusState private var focused: Bool

    var body: some View {
        // ข้อความล่องหนชุดเดียวกันเป็นตัวกำหนดความสูง แล้ววางช่องพิมพ์ทับ
        Text(text + " ")
            .font(.ui(14))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 5)  // ระยะขอบในตัวของ TextEditor
            .padding(.vertical, 8)
            .hidden()
            .frame(minHeight: minHeight, maxHeight: maxHeight, alignment: .top)
            .fixedSize(horizontal: false, vertical: true)
            .overlay {
                TextEditor(text: $text)
                    .focused($focused)
                    .onAppear { grabFocus() }
                    .onChange(of: focusKey) { grabFocus() }
                    .font(.ui(14))
                    .scrollContentBackground(.hidden)
                    .padding(.vertical, 8)
            }
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(placeholder).font(.ui(14)).foregroundStyle(.tertiary).lineLimit(1)
                        .padding(.horizontal, 5).padding(.vertical, 8)
                        .allowsHitTesting(false)
                }
            }
            .padding(.horizontal, 8)
            .glassCard()
    }

    private func grabFocus() {
        guard focusKey != nil else { return }
        // รอให้ช่องขึ้นจอก่อน
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { focused = true }
    }
}

struct OutputBox: View {
    let text: String
    let loading: Bool

    var body: some View {
        ScrollView {
            if loading {
                ProgressView("AI กำลังคิด…").padding(.top, 40).frame(maxWidth: .infinity)
            } else {
                Text(text)
                    .font(.ui(14))
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(10)
        .frame(maxHeight: .infinity)
        .glassCard()
    }
}

struct SpeedPicker: View {
    @AppStorage("speechSpeed") private var speed = 1.0

    var body: some View {
        Picker("ความเร็วเสียง", selection: $speed) {
            Text("ช้ามาก").tag(0.6)
            Text("ช้า").tag(0.8)
            Text("ปกติ").tag(1.0)
            Text("เร็ว").tag(1.15)
        }
    }
}

// ความเร็วเสียงแบบแถบ ส่วน SpeedPicker ใช้ในเมนู ⚙️
struct SpeedBar: View {
    @AppStorage("speechSpeed") private var speed = 1.0

    var body: some View {
        HStack(spacing: 10) {
            Label("ความเร็วเสียง", systemImage: "gauge.with.needle").font(.ui(10)).foregroundStyle(.secondary)
            GlassPicker($speed, [(0.6, "ช้ามาก"), (0.8, "ช้า"), (1.0, "ปกติ"), (1.15, "เร็ว")])
        }
    }
}

struct ToolView: View {
    @ObservedObject var store: Store

    // ความสูงที่แต่ละหน้าต้องใช้ หน้าที่มีรายการเลื่อนในตัวใช้น้อยกว่า
    private var needed: CGFloat {
        switch store.tab {
        case .report: 200
        case .translate: 300
        case .chat: 380
        default: 460
        }
    }

    @ViewBuilder private var page: some View {
        switch store.tab {
        case .translate: TranslateView(model: store.translator) { store.keep($0) }
        case .practice: PracticeView(model: store.practiceModel)
        case .vocab: ReviewView(store: store)
        case .dictation: DictationView(model: store.listening)
        case .speaking: SpeakingView(model: store.listening)
        case .chat: ChatView(model: store.chat)
        case .report: ReportView { store.train($0) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            GlassPicker($store.tab, icons: Tab.allCases.map { ($0, $0.rawValue, $0.symbol) })
            if store.tab != .report { DayStrip(daily: store.daily, tab: store.tab) { store.open($0) } }

            // หน้าต่างเล็กกว่าเนื้อหา: เลื่อนดูได้ ไม่ถูกตัด
            GeometryReader { space in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) { page }
                        .frame(width: space.size.width, height: max(space.size.height, needed * Look.scale), alignment: .top)
                }
                .scrollBounceBehavior(.basedOnSize)
            }

            // หน้าคุยมีอยู่ในปุ่มตั้งค่าแล้ว
            if ![.chat, .report].contains(store.tab) { SpeedBar() }
        }
        .padding([.horizontal, .bottom], 16)
        .padding(.top, 4)
        .frame(minWidth: 380 * Look.scale, maxWidth: .infinity, minHeight: 420 * Look.scale, maxHeight: .infinity, alignment: .top)
        .glassWindow()
    }
}

// ปุ่มไอคอนเล็ก ๆ จาง ๆ ชัดขึ้นเมื่อเอาเมาส์ไปชี้
let buttonSize: CGFloat = 22

struct BarButton: View {
    let title: String
    let symbol: String
    var onDropFiles: (([URL]) -> Void)? = nil
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.6), radius: 1)
                .frame(width: buttonSize, height: buttonSize)
                .background(Color.white.opacity(hovering ? 0.18 : 0))
                .clipShape(Circle())
                .opacity(hovering ? 1 : 0.3)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(title)
        .accessibilityLabel(title)
        .dropDestination(for: URL.self) { urls, _ in
            onDropFiles?(urls)
            return onDropFiles != nil
        } isTargeted: { hovering = $0 && onDropFiles != nil }
    }
}

struct Bar<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 2) { content }
            .contextMenu {
                Button("ปิดเครื่องมือบนหน้าจอ") { NSApp.terminate(nil) }
            }
    }
}

// MARK: - แอป

// ให้คลิกเดียวติด แม้กำลังใช้แอปอื่นอยู่
final class ClickView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

extension UserDefaults {
    @objc dynamic var uiScale: Double { double(forKey: Look.scaleKey) }  // ชื่อต้องตรงกับ Look.scaleKey
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let store = Store()
    let side = SideStore()
    let diagram = DiagramWindow()
    var sidePanel: NSPanel!
    var bars: [NSPanel] = []
    var toolPanel: NSPanel!
    private var scaleWatch: NSKeyValueObservation?

    func applicationWillTerminate(_ notification: Notification) { store.chat.stop() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        makeMenu()

        toolPanel = makeToolPanel()
        sidePanel = makePanel("เครื่องมือ", NSSize(width: 440, height: 528), SideView(store: side))
        store.chat.isVisible = { [unowned self] in toolPanel.isVisible && store.tab == .chat }
        side.onFinish = { [unowned self] in presentSide(.timer) }
        side.sleeper.onWarning = { [unowned self] in presentSide(.sleep) }
        side.clip.isVisible = { [unowned self] in sidePanel.isVisible && side.tab == .clipboard }
        side.shelf.onSend = { [unowned self] in sidePanel.orderOut(nil) }

        bars = [
            makeBar(width: buttonSize * 8 + 14, Bar {
                BarButton(title: "แปลข้อความที่ก๊อปไว้", symbol: "doc.on.clipboard") { [unowned self] in
                    store.translator.translateClipboard()
                    present(.translate)
                }
                BarButton(title: "แปลภาษา", symbol: "character.bubble") { [unowned self] in show(.translate) }
                BarButton(title: "แต่งประโยค", symbol: "pencil.line") { [unowned self] in show(.practice) }
                BarButton(title: "ทบทวน", symbol: "star") { [unowned self] in show(.vocab) }
                BarButton(title: "ฟังแล้วพิมพ์ตาม", symbol: "ear") { [unowned self] in show(.dictation) }
                BarButton(title: "ฝึกพูด", symbol: "mic") { [unowned self] in show(.speaking) }
                BarButton(title: "คุยกับเพื่อน AI", symbol: "bubble.left.and.bubble.right") { [unowned self] in show(.chat) }
                BarButton(title: "สรุปการใช้งาน", symbol: "chart.bar") { [unowned self] in show(.report) }
            }),
            makeBar(width: buttonSize * 6 + 12, Bar {
                BarButton(title: "คลิปบอร์ด", symbol: "list.clipboard") { [unowned self] in showSide(.clipboard) }
                BarButton(title: "ถาด AirDrop", symbol: "tray.and.arrow.down", onDropFiles: { [unowned self] urls in
                    side.shelf.add(urls)
                    presentSide(.airdrop)
                }) { [unowned self] in showSide(.airdrop) }
                BarButton(title: "จดด่วน", symbol: "square.and.pencil") { [unowned self] in showSide(.note) }
                BarButton(title: "จับเวลาโฟกัส", symbol: "timer") { [unowned self] in showSide(.timer) }
                BarButton(title: "ตั้งเวลาพักเครื่อง", symbol: "moon.zzz") { [unowned self] in showSide(.sleep) }
                BarButton(title: "วาดไดอะแกรม", symbol: "scribble.variable") { [unowned self] in diagram.toggle() }
            }),
        ]
        placeBars()
        HotKey.action = { [unowned self] in
            MainActor.assumeIsolated {
                store.translator.translateClipboard()
                present(.translate)
            }
        }
        if !HotKey.register() { store.translator.notice = "ตั้งคีย์ลัด ⌘⌥⌃Z ไม่สำเร็จ อาจมีแอปอื่นใช้อยู่" }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.placeBars() }
        }
    }

    func makePanel<V: View>(_ title: String, _ size: NSSize, _ view: V) -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            // ไม่ใช้ nonactivatingPanel: แอปต้องขึ้นมาอยู่หน้าจริง โปรแกรมพิมพ์ด้วยเสียง (เช่นของ Claude) ถึงจะพิมพ์ลงช่องของเราได้
                            styleMask: [.titled, .closable, .fullSizeContentView],
                            backing: .buffered, defer: false)
        panel.title = title
        // แถบชื่อใสกลืนไปกับกระจก
        panel.titlebarAppearsTransparent = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self
        panel.contentView = ClickView(rootView: Themed { view })
        return panel
    }

    // หน้าต่างฝึกลากขอบขยายได้ และจำขนาดกับตำแหน่งไว้
    func makeToolPanel() -> NSPanel {
        let screen = NSScreen.screens.first?.visibleFrame.size ?? NSSize(width: 1440, height: 800)
        let size = NSSize(width: 600, height: max(620, min(800, screen.height - 90)))
        let panel = makePanel("ฝึกภาษาอังกฤษ", size, ToolView(store: store))
        panel.styleMask.insert(.resizable)
        (panel.contentView as? NSHostingView<Themed<ToolView>>)?.sizingOptions = [.minSize]  // เนื้อหากำหนดแค่ขนาดเล็กสุด
        panel.setContentSize(size)
        panel.addTitlebarAccessoryViewController(engineCorner())
        panel.setFrameAutosaveName("toolPanel")
        // ตัวอักษรใหญ่ขึ้นแล้วหน้าต่างเล็กเกินไป: ขยายให้พอดี
        scaleWatch = UserDefaults.standard.observe(\.uiScale) { [weak panel] _, _ in
            DispatchQueue.main.async {
                guard let panel, let now = panel.contentView?.frame.size else { return }
                let width = max(now.width, 380 * Look.scale), height = max(now.height, 420 * Look.scale)
                if width > now.width || height > now.height { panel.setContentSize(NSSize(width: width, height: height)) }
            }
        }
        return panel
    }

    // ปิดหน้าต่างฝึกแล้วต้องปิดไมค์ด้วย
    func windowWillClose(_ notification: Notification) {
        if notification.object as? NSPanel === toolPanel {
            store.listening.stop()
            store.chat.stop()
        }
    }

    func showSide(_ tab: SideTab) {
        if sidePanel.isVisible && side.tab == tab {
            sidePanel.orderOut(nil)
        } else {
            presentSide(tab)
        }
    }

    func presentSide(_ tab: SideTab) {
        History.log("เปิดเครื่องมือ", tab.rawValue)
        side.tab = tab
        side.reload()
        if !sidePanel.isVisible, let frame = NSScreen.screens.first?.frame {
            sidePanel.setFrameOrigin(NSPoint(x: frame.maxX - sidePanel.frame.width - 8, y: frame.minY + 70))
        }
        sidePanel.orderFrontRegardless()
        sidePanel.makeKey()
        NSApp.activate(ignoringOtherApps: true)
    }

    func makeBar<V: View>(width: CGFloat, _ view: V) -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: buttonSize),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = false  // ให้คลิกติดแม้ตรงส่วนที่ใส
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.contentView = ClickView(rootView: view)
        panel.orderFrontRegardless()
        return panel
    }

    // มุมซ้ายล่างและขวาล่างของจอหลัก ข้าง Dock
    func placeBars() {
        guard let frame = NSScreen.screens.first?.frame, bars.count == 2 else { return }
        bars[0].setFrameOrigin(NSPoint(x: frame.minX + 4, y: frame.minY + 4))
        bars[1].setFrameOrigin(NSPoint(x: frame.maxX - bars[1].frame.width - 4, y: frame.minY + 4))
    }

    // กดปุ่มเดิมซ้ำ = ปิด
    func show(_ tab: Tab) {
        if toolPanel.isVisible && store.tab == tab {
            store.listening.stop()
            store.chat.stop()
            toolPanel.orderOut(nil)
            return
        }
        store.translator.notice = ""
        present(tab)
    }

    func present(_ tab: Tab) {
        History.log("เปิดเครื่องมือ", tab.rawValue)
        store.open(tab)
        // ยังไม่เคยย้ายหน้าต่าง: วางมุมซ้ายล่าง
        if !toolPanel.isVisible, UserDefaults.standard.string(forKey: "NSWindow Frame toolPanel") == nil,
           let frame = NSScreen.screens.first?.frame {
            toolPanel.setFrameOrigin(NSPoint(x: frame.minX + 8, y: frame.minY + 70))
        }
        toolPanel.orderFrontRegardless()
        if tab == .chat { store.chat.startIfNeeded() }  // ต้องรอให้หน้าต่างขึ้นก่อน ไม่งั้น Mint จะไม่ออกเสียง
        toolPanel.makeKey()
        NSApp.activate(ignoringOtherApps: true)
    }

    // ต้องมีเมนูแก้ไข ไม่งั้น ⌘C ⌘V ⌘A ใช้ในช่องพิมพ์ไม่ได้
    func makeMenu() {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let item = NSMenuItem()
        item.submenu = edit
        let menu = NSMenu()
        menu.addItem(item)
        NSApp.mainMenu = menu
    }
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
