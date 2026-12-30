import Foundation

// บทสนทนาหนึ่งรอบ เก็บลงไฟล์ทุกครั้งที่เปลี่ยน ปิดแอปแล้วกลับมาคุยต่อได้
struct ChatLine: Identifiable, Codable {
    var id = UUID()
    let mine: Bool
    var text: String
    var thai = ""
    var lesson: Lesson?
    // ช่องที่เพิ่มทีหลัง ไฟล์เก่าไม่มี จึงต้องเป็นค่าว่างได้
    var starters: [String]?  // คำขึ้นต้นประโยคที่ใช้ตอบบรรทัดนี้ได้
    var spoken: Bool?        // พูดผ่านไมค์ คำผิดอาจมาจากเครื่องฟังผิด
}

struct Conversation: Codable {
    var id = UUID()        // บันทึกไดอารี่ที่บทสนทนานี้เขียนลงไป
    var startedAt = Date()
    var lines: [ChatLine] = []
    var draft = ""
    var savedAnswers = 0   // จำนวนคำตอบที่อยู่ในไดอารี่แล้ว
    var areas: [String] = []
    var scene: String?        // กำลังซ้อมบทบาทไหน (ไม่มี = คุยกับ Mint)
    var summary: SceneSummary?

    var answers: Int { lines.filter(\.mine).count }
    var role: Scene? { scene.flatMap { id in scenes.first { $0.id == id } } }
    var partner: String { role?.partner ?? "Mint" }
    // บทบาทสมมติเป็นเรื่องแต่ง ห้ามลงไดอารี่
    var unsaved: Bool { scene == nil && answers > savedAnswers }
    var transcript: String { recent(lines.count) }
    func recent(_ count: Int) -> String {
        lines.suffix(count).map { "\($0.mine ? "User" : partner): \($0.text)" }.joined(separator: "\n")
    }
}

// ผลการซ้อมบทบาท
struct SceneSummary: Codable {
    struct Line: Codable { let en: String; let th: String }
    var good = ""
    var next = ""
    var say: [Line] = []
    var kept: Bool?

    init?(_ reply: String) {
        for row in reply.components(separatedBy: "\n") {
            let value = row.trimmingCharacters(in: .whitespaces)
            if value.hasPrefix("GOOD:") { good = String(value.dropFirst(5)).trimmingCharacters(in: .whitespaces) }
            if value.hasPrefix("NEXT:") { next = String(value.dropFirst(5)).trimmingCharacters(in: .whitespaces) }
            if value.hasPrefix("SAY:") {
                let parts = value.dropFirst(4).components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
                if parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty { say.append(Line(en: parts[0], th: parts[1])) }
            }
        }
        guard !good.isEmpty, !next.isEmpty else { return nil }
        say = Array(say.prefix(3))
    }
}

// ด้านของวันที่ Mint ชวนเล่า
let diaryAreas: [(key: String, name: String)] = [
    ("mood", "อารมณ์"), ("work", "งาน"), ("study", "เรียน"), ("people", "ผู้คน"), ("friends", "เพื่อน"),
    ("family", "ครอบครัว"), ("love", "ความรัก"), ("health", "สุขภาพ"), ("good", "เรื่องดี ๆ"), ("tomorrow", "พรุ่งนี้"),
]

struct PartnerReply {
    var english = "", thai = "", areas: [String] = [], save = false, starters: [String] = [], over = false

    init(_ answer: String) {
        for row in answer.components(separatedBy: "\n") {
            let value = row.trimmingCharacters(in: .whitespaces)
            func after(_ tag: String) -> String? {
                value.hasPrefix(tag) ? String(value.dropFirst(tag.count)).trimmingCharacters(in: .whitespaces) : nil
            }
            if let text = after("EN:") { english = text }
            if let text = after("TH:") { thai = text }
            if let text = after("AREAS:") {
                let found = text.lowercased().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                areas = diaryAreas.map(\.key).filter(found.contains)
            }
            if let text = after("SAVE:") { save = text.lowercased().hasPrefix("yes") }
            if let text = after("OVER:") { over = text.lowercased().hasPrefix("yes") }
            if let text = after("START:") {
                starters = text.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty && $0.count <= 40 && !hasThai($0) }.prefix(3).map { $0 }
            }
        }
        if english.isEmpty { english = answer }
    }
}

enum ChatFile {
    struct State: Codable {
        var current = Conversation()
        var pending: [Conversation] = []  // จบแล้วแต่ยังจดลงไดอารี่ไม่สำเร็จ
        var stash: Conversation?          // เรื่องที่คุยกับ Mint ค้างไว้ ระหว่างไปซ้อมบทบาท
    }

    static var url: URL { VocabFile.folder.appendingPathComponent("chat.json") }

    static func load() -> State {
        guard let data = try? Data(contentsOf: url) else { return State() }
        if let state = try? JSONDecoder().decode(State.self, from: data) { return state }
        // ไฟล์เสีย: เก็บสำเนาไว้ก่อน จะได้ไม่ถูกเขียนทับหาย
        let backup = VocabFile.folder.appendingPathComponent("chat-broken-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: url, to: backup)
        return State()
    }

    static func save(_ state: State) throws {
        try FileManager.default.createDirectory(at: VocabFile.folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(state).write(to: url, options: .atomic)
    }
}
