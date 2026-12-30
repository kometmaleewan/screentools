import Foundation

// สมุดทบทวน: คำศัพท์และประโยคที่เคยผิด เก็บเป็นไฟล์ในเครื่องเท่านั้น
struct Card: Codable, Identifiable {
    var id = UUID()
    var term: String     // ภาษาอังกฤษ
    var meaning: String  // ภาษาไทย
    var box = 0          // จำได้ติดกันกี่รอบ
    var due = Date()
    var recall: Bool? = nil     // เป็นประโยค: ถามจากภาษาไทย ให้นึกภาษาอังกฤษ
    // ช่องที่เพิ่มทีหลัง ไฟล์เก่าไม่มี จึงต้องเป็นค่าว่างได้
    var also: [String]? = nil   // คำตอบแบบอื่นที่ถูกเหมือนกัน
    var added: Date? = nil
    var auto: Bool? = nil       // แอปเก็บให้เองจากประโยคที่ผิด
}

enum Recall { case good, hinted, forgot }

// นึกได้เอง: รอบถัดไปห่างขึ้น / ใช้คำใบ้: เจอกันพรุ่งนี้ / นึกไม่ออก: กลับมาถามใหม่ใน 10 นาที
let reviewDays = [0, 1, 3, 7, 14, 30]

func scheduled(_ card: Card, _ recall: Recall, now: Date = Date()) -> Card {
    var next = card
    switch recall {
    case .good:
        next.box = min(card.box + 1, reviewDays.count - 1)
        next.due = StudyDay.start(now, plus: reviewDays[next.box])
    case .hinted:
        next.box = min(card.box, 1)
        next.due = StudyDay.start(now, plus: 1)
    case .forgot:
        next.box = 0
        next.due = now.addingTimeInterval(600)
    }
    return next
}

// ช่องว่างให้เติมคำ สร้างจากประโยคตัวอย่างในคำแปล ใช้เมื่อเริ่มจำคำได้แล้ว
struct Cloze {
    let sentence: String
    let answer: String

    init?(_ card: Card) {
        guard card.recall != true,
              let line = card.meaning.components(separatedBy: "\n").first(where: { $0.hasPrefix("ตัวอย่าง:") }) else { return nil }
        let example = line.dropFirst("ตัวอย่าง:".count).components(separatedBy: "แปลว่า")[0].trimmingCharacters(in: .whitespaces)
        let exact = "\\b" + NSRegularExpression.escapedPattern(for: card.term) + "\\b"
        // คำในประโยคอาจผันรูป เช่น nominate เป็น nominated จึงหาจากต้นคำ
        let stem = card.term.contains(" ") || card.term.count < 4 ? nil
            : "\\b" + NSRegularExpression.escapedPattern(for: String(card.term.prefix(max(4, card.term.count - 2)))) + "[A-Za-z]*\\b"
        guard let range = [exact, stem].compactMap({ $0 }).lazy
            .compactMap({ example.range(of: $0, options: [.regularExpression, .caseInsensitive]) }).first else { return nil }
        answer = String(example[range])
        sentence = example.replacingCharacters(in: range, with: "______")
    }
}

extension Card {
    // ความหมายสั้น ๆ บรรทัดเดียว
    var short: String {
        let lines = meaning.components(separatedBy: "\n")
        let line = lines.first { $0.hasPrefix("ความหมาย:") }?.dropFirst("ความหมาย:".count) ?? lines[0][...]
        return line.trimmingCharacters(in: .whitespaces)
    }
}

enum VocabFile {
    static let folder = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("ScreenTools")
    static var url: URL { folder.appendingPathComponent("vocab.json") }

    static func load() -> [Card] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        if let cards = try? JSONDecoder().decode([Card].self, from: data) { return cards }
        // ไฟล์เสีย: เก็บสำเนาไว้ก่อน จะได้ไม่ถูกเขียนทับหาย
        let backup = folder.appendingPathComponent("vocab-broken-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: url, to: backup)
        return []
    }

    static func save(_ cards: [Card]) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(cards).write(to: url, options: .atomic)
    }
}
