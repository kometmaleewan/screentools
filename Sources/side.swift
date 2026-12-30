import AppKit
import SwiftUI

// เครื่องมือฝั่งขวา: จดด่วน จับเวลาโฟกัส ซ้อมพูด คลิปบอร์ด AirDrop และการพักเครื่อง
enum SideTab: String, CaseIterable {
    case note = "จดด่วน"
    case timer = "จับเวลา"
    case rehearse = "ซ้อมพูด"
    case clipboard = "คลิปบอร์ด"
    case airdrop = "AirDrop"
    case sleep = "พักเครื่อง"

    var symbol: String {
        switch self {
        case .note: "square.and.pencil"
        case .timer: "timer"
        case .rehearse: "person.wave.2"
        case .clipboard: "list.clipboard"
        case .airdrop: "tray.and.arrow.down"
        case .sleep: "moon.zzz"
        }
    }
}

@MainActor
final class SideStore: ObservableObject {
    static let lengths = [15, 25, 50]
    static let breakSeconds = 5 * 60

    let clip = ClipStore()
    let shelf = ShelfStore()
    let sleeper = SleepTimer()
    let awake = KeepAwake()
    let rehearsal = Rehearsal()

    @Published var tab = SideTab.note { didSet {
        if tab == .clipboard { clip.load() }
        if tab == .sleep { awake.refresh() }
        if tab == .timer { countFocus() }
    } }
    @Published var draft = ""
    @Published var notes = ""
    @Published var noteError = ""

    @Published var resting = false
    @Published var remaining = 25 * 60
    @Published var running = false
    @Published var minutes = 25 { didSet { UserDefaults.standard.set(minutes, forKey: "focusMinutes"); reset(resting: false) } }
    @Published var task = UserDefaults.standard.string(forKey: "focusTask") ?? "" { didSet { UserDefaults.standard.set(task, forKey: "focusTask") } }
    @Published private(set) var today: [(task: String, minutes: Int)] = []  // โฟกัสวันนี้แยกตามงาน
    private var end = Date()
    private var started = 25 * 60  // เวลาเต็มของรอบนี้
    private var ticker: Timer?
    var onFinish: () -> Void = {}

    var noteURL: URL { VocabFile.folder.appendingPathComponent("notes.txt") }

    var length: Int { resting ? Self.breakSeconds : minutes * 60 }

    init() {
        let saved = UserDefaults.standard.integer(forKey: "focusMinutes")
        if Self.lengths.contains(saved) { minutes = saved }
        remaining = minutes * 60
        started = remaining
        reload()
        countFocus()
    }

    func countFocus() {
        today = History.rows("""
            SELECT coalesce(input,''), sum(cast(output AS INTEGER)) FROM events
            WHERE kind IN ('โฟกัสครบ','โฟกัสบางส่วน') AND output IS NOT NULL AND \(StudyDay.sql)='\(StudyDay.key())'
            GROUP BY coalesce(input,'') ORDER BY 2 DESC
            """).compactMap { row in Int(row[1]).map { (row[0].isEmpty ? "ไม่ได้ระบุงาน" : row[0], $0) } }
    }

    private func logFocus(_ kind: String, minutes: Int) {
        let name = task.trimmingCharacters(in: .whitespacesAndNewlines)
        History.log(kind, name.isEmpty ? nil : name, String(minutes))
        countFocus()
    }

    func reload() {
        notes = (try? String(contentsOf: noteURL, encoding: .utf8)) ?? ""
    }

    // ต่อท้ายไฟล์เสมอ ไม่เขียนทับของเดิม
    func saveNote() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH:mm"
        let line = Data("[\(format.string(from: Date()))] \(text)\n".utf8)
        do {
            try FileManager.default.createDirectory(at: VocabFile.folder, withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: noteURL.path) {
                try line.write(to: noteURL)
            } else {
                let handle = try FileHandle(forWritingTo: noteURL)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: line)
            }
            History.log("จดโน้ต", text)
            draft = ""
            noteError = ""
            reload()
        } catch {
            noteError = "บันทึกไม่สำเร็จ: \(error.localizedDescription)"
        }
    }

    func start() {
        History.log("เริ่มจับเวลา", resting ? "พัก" : "โฟกัส")
        end = Date().addingTimeInterval(TimeInterval(remaining))
        running = true
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func pause() {
        History.log("หยุดจับเวลา", resting ? "พัก" : "โฟกัส")
        tick()
        running = false
        ticker?.invalidate()
    }

    func reset(resting: Bool) {
        ticker?.invalidate()
        if running { remaining = max(0, Int(end.timeIntervalSinceNow.rounded(.up))) }
        running = false
        // เลิกก่อนครบ แต่ทำไปแล้วเกิน 5 นาที ก็นับให้
        let done = (started - remaining) / 60
        if !self.resting && remaining > 0 && done >= 5 { logFocus("โฟกัสบางส่วน", minutes: done) }
        self.resting = resting
        remaining = length
        started = remaining
    }

    // นับจากเวลาสิ้นสุดจริง เครื่องหลับแล้วตื่นก็ยังตรง
    func tick() {
        guard running else { return }
        remaining = max(0, Int(end.timeIntervalSinceNow.rounded(.up)))
        if remaining > 0 { return }
        let wasResting = resting
        if wasResting { History.log("พักครบ") } else { logFocus("โฟกัสครบ", minutes: started / 60) }
        reset(resting: !wasResting)
        NSSound(named: "Glass")?.play()
        speak(wasResting ? "หมดเวลาพัก กลับมาโฟกัสกันต่อ" : "หมดเวลาโฟกัส พักห้านาที", language: "th-TH", record: false)
        onFinish()
    }
}

struct SideView: View {
    @ObservedObject var store: SideStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GlassPicker($store.tab, icons: SideTab.allCases.map { ($0, $0.rawValue, $0.symbol) })
            switch store.tab {
            case .note: note
            case .timer: timer
            case .rehearse: RehearseView(model: store.rehearsal)
            case .clipboard: ClipView(store: store.clip)
            case .airdrop: ShelfView(store: store.shelf)
            case .sleep: SleepView(timer: store.sleeper, awake: store.awake)
            }
        }
        .padding([.horizontal, .bottom], 16)
        .padding(.top, 4)
        .frame(width: 440 * Look.scale, height: 500 * Look.scale)
        .glassWindow()
    }

    @ViewBuilder var note: some View {
        InputBox(text: $store.draft)
        HStack {
            Button("บันทึก ⌘↩") { store.saveNote() }
                .keyboardShortcut(.return, modifiers: .command)
                .buttonStyle(.main)
            Spacer()
            Button("เปิดไฟล์") { NSWorkspace.shared.open(store.noteURL) }
                .disabled(store.notes.isEmpty)
        }
        if !store.noteError.isEmpty { Text(store.noteError).foregroundStyle(.red) }
        // ใหม่สุดอยู่บน
        OutputBox(text: store.notes.split(separator: "\n").suffix(30).reversed().joined(separator: "\n"),
                  loading: false)
    }

    private var fresh: Bool { !store.running && store.remaining == store.length }

    @ViewBuilder var timer: some View {
        VStack(spacing: 12) {
            if !store.resting {
                TextField("กำลังจะทำอะไร", text: $store.task)
                    .textFieldStyle(.plain).font(.ui(15, weight: .medium)).multilineTextAlignment(.center)
                    .padding(.vertical, 8).padding(.horizontal, 12).glassCard()
            }
            Spacer(minLength: 0)
            TimeRing(text: String(format: "%02d:%02d", store.remaining / 60, store.remaining % 60),
                     caption: store.resting ? "พัก" : "โฟกัส",
                     progress: Double(store.remaining) / Double(store.length))
            Spacer(minLength: 0)
            if fresh && !store.resting {
                GlassPicker($store.minutes, SideStore.lengths.map { ($0, "\($0) นาที") }).frame(width: 240)
            }
            HStack {
                Button(store.running ? "หยุดชั่วคราว" : fresh ? "เริ่ม" : "ทำต่อ") { store.running ? store.pause() : store.start() }
                    .buttonStyle(.main)
                if !fresh { Button("เลิกรอบนี้") { store.reset(resting: false) } }
                if store.resting || !store.running { Button(store.resting ? "ข้ามพัก" : "ไปพัก") { store.reset(resting: !store.resting) } }
            }
            Text(summary).font(.ui(10)).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var summary: String {
        let total = store.today.reduce(0) { $0 + $1.minutes }
        if total == 0 { return "ปิดหน้าต่างได้ เวลายังเดินต่อ ครบแล้วจะมีเสียงเตือน" }
        return "วันนี้โฟกัสแล้ว \(total) นาที: " + store.today.prefix(3).map { "\($0.task) \($0.minutes)" }.joined(separator: " · ")
    }
}
