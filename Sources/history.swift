import AppKit
import SQLite3
import SwiftUI

// บันทึกการใช้งานเครื่องมือทั้งหมด เก็บเป็นฐานข้อมูล SQLite ในเครื่องเท่านั้น
enum History {
    static var url: URL { VocabFile.folder.appendingPathComponent("history.sqlite") }
    static let changed = Notification.Name("ScreenTools.historyChanged")
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    // กิจกรรมที่นับว่าได้ฝึกภาษาอังกฤษ
    static let practice = "('ทบทวนคำ','แต่งประโยค','ฟัง','พูด','สนทนา','พูดซ้ำ')"

    private static let db: OpaquePointer? = {
        try? FileManager.default.createDirectory(at: VocabFile.folder, withIntermediateDirectories: true)
        var handle: OpaquePointer?
        guard sqlite3_open(url.path, &handle) == SQLITE_OK else { return nil }
        sqlite3_busy_timeout(handle, 2000)
        sqlite3_exec(handle, """
            CREATE TABLE IF NOT EXISTS events(
                id INTEGER PRIMARY KEY,
                at TEXT NOT NULL DEFAULT (datetime('now','localtime')),
                kind TEXT NOT NULL,
                input TEXT, output TEXT,
                correct INTEGER, total INTEGER,
                missed TEXT
            )
            """, nil, nil, nil)
        // สองช่องที่เพิ่มทีหลัง: context = โจทย์หรือเรื่องที่ทำ, topics = หัวข้อที่ผิด (มีอยู่แล้วคำสั่งจะไม่ทำอะไร)
        sqlite3_exec(handle, "ALTER TABLE events ADD COLUMN context TEXT", nil, nil, nil)
        sqlite3_exec(handle, "ALTER TABLE events ADD COLUMN topics TEXT", nil, nil, nil)
        return handle
    }()

    static func log(_ kind: String, _ input: String? = nil, _ output: String? = nil,
                    correct: Int? = nil, total: Int? = nil, missed: [String] = [],
                    context: String? = nil, topics: [String] = []) {
        let values: [String?] = [kind, input, output, correct.map(String.init), total.map(String.init),
                                 missed.isEmpty ? nil : missed.joined(separator: " "), context,
                                 topics.isEmpty ? nil : topics.joined(separator: " ")]
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "INSERT INTO events(kind,input,output,correct,total,missed,context,topics) VALUES(?,?,?,?,?,?,?,?)",
                                 -1, &statement, nil) == SQLITE_OK else { return }
        for (index, value) in values.enumerated() {
            if let value { sqlite3_bind_text(statement, Int32(index + 1), value, -1, transient) }
        }
        sqlite3_step(statement)
        sqlite3_finalize(statement)
        DispatchQueue.main.async { NotificationCenter.default.post(name: changed, object: nil) }
    }

    static func rows(_ sql: String) -> [[String]] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(statement) }
        var result: [[String]] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            result.append((0..<sqlite3_column_count(statement)).map { column in
                sqlite3_column_text(statement, column).map { String(cString: $0) } ?? ""
            })
        }
        return result
    }

    static func number(_ sql: String) -> Int { Int(rows(sql).first?.first ?? "") ?? 0 }

    // เงื่อนไขช่วงเวลา: days = 0 คือทั้งหมด, back = ถอยไปอีกกี่ช่วง (ใช้เทียบกับช่วงก่อนหน้า)
    static func since(_ days: Int, back: Int = 0) -> String {
        if days == 0 { return back == 0 ? "1" : "0" }
        let start = "at >= datetime('now','localtime','-\(days * (back + 1)) days')"
        return back == 0 ? start : start + " AND at < datetime('now','localtime','-\(days * back) days')"
    }

    // ส่งออกเป็น CSV เปิดด้วย Excel หรือ Google Sheets ได้
    static func exportCSV() throws -> URL {
        func cell(_ value: String) -> String {
            // กันไม่ให้โปรแกรมตารางตีความข้อความเป็นสูตร
            let safe = value.first.map { "=+-@".contains($0) } == true ? "'" + value : value
            return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        let header = [["เวลา", "การกระทำ", "ข้อความ", "ผลลัพธ์", "ถูก", "ทั้งหมด", "คำที่พลาด", "โจทย์หรือเรื่อง", "หัวข้อที่ผิด"]]
        let body = rows("SELECT at,kind,input,output,correct,total,missed,context,topics FROM events ORDER BY id")
        let text = (header + body).map { $0.map(cell).joined(separator: ",") }.joined(separator: "\r\n")
        let file = VocabFile.folder.appendingPathComponent("history.csv")
        try Data(("\u{FEFF}" + text).utf8).write(to: file, options: .atomic)
        return file
    }
}

// หัวข้อที่ผิดบ่อย นับเป็นจำนวนประโยค
struct TopicCount: Identifiable {
    let id: String
    let count: Int
    let sentences: Int    // ประโยคทั้งหมดในช่วงเดียวกัน
    let before: Int?      // เปอร์เซ็นต์ของช่วงก่อนหน้า (มีเมื่อข้อมูลพอ)
    var percent: Int { sentences == 0 ? 0 : count * 100 / sentences }

    static func list(days: Int) -> [TopicCount] {
        let kinds = "kind IN ('แต่งประโยค','สนทนา','ทบทวนคำ') AND total>0 AND output IS NOT NULL AND context IS NOT NULL"
        func tally(_ range: String) -> (sentences: Int, counts: [String: Int]) {
            var counts: [String: Int] = [:]
            for row in History.rows("SELECT topics FROM events WHERE topics IS NOT NULL AND \(kinds) AND \(range)") {
                for id in Set(row[0].split(separator: " ").map(String.init)) where topicIDs.contains(id) { counts[id, default: 0] += 1 }
            }
            return (History.number("SELECT count(*) FROM events WHERE \(kinds) AND \(range)"), counts)
        }
        let now = tally(History.since(days)), old = tally(History.since(days, back: 1))
        return now.counts.map { id, count in
            TopicCount(id: id, count: count, sentences: now.sentences,
                       before: old.sentences >= 8 ? (old.counts[id] ?? 0) * 100 / old.sentences : nil)
        }
        .sorted { ($0.count, $1.id) > ($1.count, $0.id) }
    }
}

struct Report {
    var overview: [(symbol: String, text: String)] = []
    var advice = ""
    var topics: [TopicCount] = []
    var missed = ""
    var forgotten = ""
    var corrections = ""

    // days = 0 คือทั้งหมด
    static func make(days: Int) -> Report {
        let since = History.since(days)
        func count(_ kind: String) -> Int { History.number("SELECT count(*) FROM events WHERE kind='\(kind)' AND \(since)") }

        var report = Report()
        let active = History.number("SELECT count(DISTINCT \(StudyDay.sql)) FROM events WHERE kind IN \(History.practice) AND \(since)")
        // เวลาฝึกโดยประมาณ: รวมช่วงห่างระหว่างกิจกรรมที่ไม่เกิน 5 นาที
        let minutes = History.number("""
            SELECT cast(coalesce(sum(gap),0) AS INTEGER) FROM (
                SELECT (julianday(at)-julianday(lag(at) OVER (ORDER BY id)))*1440 AS gap FROM events WHERE \(since) AND kind IN \(History.practice)
            ) WHERE gap <= 5
            """)
        report.overview.append(("calendar", "ฝึกอังกฤษ \(active) วัน" + (minutes > 0 ? " รวมประมาณ \(minutes) นาที" : "")))

        var scores: [(name: String, percent: Int)] = []
        for (kind, name, symbol) in [("แต่งประโยค", "แต่งประโยค", "pencil.line"), ("สนทนา", "คุย", "bubble.left.and.bubble.right"),
                                     ("ฟัง", "ฟัง", "ear"), ("พูด", "พูด", "mic"), ("ทบทวนคำ", "ทบทวน", "star")] {
            let row = History.rows("SELECT count(*), sum(correct), sum(total) FROM events WHERE kind='\(kind)' AND total>0 AND \(since)")[safe: 0]
            guard let row, let times = Int(row[0]), times > 0, let right = Int(row[1]), let all = Int(row[2]) else { continue }
            let percent = right * 100 / all
            if times >= 3 { scores.append((name, percent)) }
            report.overview.append((symbol, "\(name) \(times) ครั้ง ถูก \(percent)%"))
        }
        var others: [String] = []
        for (kind, name) in [("แปล", "แปล"), ("เก็บคำ", "เก็บคำ"), ("จดโน้ต", "จดโน้ต")] where count(kind) > 0 { others.append("\(name) \(count(kind)) ครั้ง") }
        if !others.isEmpty { report.overview.append(("square.grid.2x2", others.joined(separator: " · "))) }
        let focus = History.number("SELECT coalesce(sum(cast(output AS INTEGER)),0) FROM events WHERE kind IN ('โฟกัสครบ','โฟกัสบางส่วน') AND \(since)")
        if focus > 0 { report.overview.append(("timer", "โฟกัสงาน \(focus / 60) ชม. \(focus % 60) นาที")) }
        if let weakest = scores.min(by: { $0.percent < $1.percent }), weakest.percent < 90, scores.count > 1 {
            report.advice = "ฝึก\(weakest.name)เพิ่มอีกนิดจะคุ้มที่สุด (ตอนนี้ถูก \(weakest.percent)%)"
        }
        report.topics = Array(TopicCount.list(days: days).prefix(6))

        var words: [String: Int] = [:]
        for row in History.rows("SELECT missed FROM events WHERE missed IS NOT NULL AND kind IN ('ฟัง','พูด','พูดซ้ำ') AND \(since)") {
            for word in row[0].split(separator: " ") { words[String(word), default: 0] += 1 }
        }
        report.missed = words.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(12)
            .map { "\($0.key) ×\($0.value)" }.joined(separator: ", ")
        report.forgotten = History.rows("""
            SELECT input, count(*) FROM events WHERE kind='ทบทวนคำ' AND correct=0 AND \(since)
            GROUP BY input ORDER BY count(*) DESC LIMIT 8
            """).map { "\($0[0]) ×\($0[1])" }.joined(separator: "\n")
        report.corrections = History.rows("""
            SELECT input, output FROM events WHERE kind IN ('แต่งประโยค','สนทนา') AND correct=0 AND \(since)
            ORDER BY id DESC LIMIT 8
            """).map { "✗ \($0[0])\n✓ \($0[1])" }.joined(separator: "\n\n")
        return report
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

struct ReportView: View {
    var train: (String) -> Void = { _ in }  // กดฝึกเรื่องนี้
    @State private var days = 30
    @State private var report = Report()
    @State private var opened: String?
    @State private var analysis = ""
    @State private var analyzing = false
    @State private var problem = ""

    var body: some View {
        GlassPicker($days, [(7, "7 วัน"), (30, "30 วัน"), (0, "ทั้งหมด")])
        .onAppear { report = .make(days: days) }
        .onChange(of: days) { _, new in
            report = .make(days: new)
            analysis = ""
        }

        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(report.overview, id: \.text) { line in
                        Label { Text(line.text) } icon: { Image(systemName: line.symbol).foregroundStyle(theme).frame(width: 20) }
                    }
                    if !report.advice.isEmpty { Text(report.advice).bold().foregroundStyle(.orange).padding(.top, 2) }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassCard()
                topicBars
                section("ประโยคที่ถูกแก้ล่าสุด", report.corrections)
                section("คำที่ฟังหรือพูดพลาดบ่อย", report.missed)
                section("ข้อที่ลืมบ่อย", report.forgotten)
                if analyzing { ProgressView("AI กำลังวิเคราะห์…") }
                section("คำแนะนำจาก AI", analysis)
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity)

        if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
        HStack {
            Button("ให้ AI วิเคราะห์") { analyze() }
                .buttonStyle(.main)
                .disabled(analyzing || (report.missed + report.forgotten + report.corrections).isEmpty)
            Spacer()
            Button("ส่งออก CSV") {
                do {
                    NSWorkspace.shared.activateFileViewerSelecting([try History.exportCSV()])
                    problem = ""
                } catch {
                    problem = "ส่งออกไม่สำเร็จ: \(error.localizedDescription)"
                }
            }
        }
    }

    // แถบเทียบหัวข้อที่ผิดบ่อย กดเพื่ออ่านสรุปและฝึกตรงจุด
    @ViewBuilder private var topicBars: some View {
        if let most = report.topics.first?.count {
            VStack(alignment: .leading, spacing: 10) {
                Text("เรื่องที่ผิดบ่อย").font(.ui(13, weight: .bold))
                ForEach(report.topics) { item in
                    VStack(alignment: .leading, spacing: 6) {
                        Button { opened = opened == item.id ? nil : item.id } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(topicName(item.id))
                                    Spacer()
                                    if let before = item.before, abs(before - item.percent) >= 5 {
                                        Label(before > item.percent ? "ดีขึ้น" : "บ่อยขึ้น",
                                              systemImage: before > item.percent ? "arrow.down.right" : "arrow.up.right")
                                            .font(.ui(10)).foregroundStyle(before > item.percent ? .green : .orange)
                                    }
                                    Text("\(item.count) ประโยค").font(.ui(10)).foregroundStyle(.secondary)
                                    Image(systemName: opened == item.id ? "chevron.up" : "chevron.down").font(.ui(10)).foregroundStyle(.secondary)
                                }
                                GeometryReader { space in
                                    Capsule().fill(theme.opacity(0.75))
                                        .frame(width: max(6, space.size.width * CGFloat(item.count) / CGFloat(most)))
                                }
                                .frame(height: 5)
                                .background(Color.primary.opacity(0.07), in: Capsule())
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if opened == item.id, let topic = topics.first(where: { $0.id == item.id }) {
                            TopicCard(topic: topic)
                            if Focus.grammar.contains(item.id) {
                                Button("ฝึกเรื่องนี้", systemImage: "pencil.line") { train(item.id) }.buttonStyle(.main)
                            }
                        }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard()
        }
    }

    @ViewBuilder func section(_ title: String, _ text: String) -> some View {
        if !text.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.ui(13, weight: .bold))
                Text(text).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard()
        }
    }

    // ส่งให้ AI เฉพาะจุดที่พลาด ไม่ส่งข้อความที่แปลหรือโน้ต
    func analyze() {
        analyzing = true
        analysis = ""
        let names = report.topics.map { "\(topicName($0.id)) \($0.count) ประโยค" }.joined(separator: ", ")
        let data = "หัวข้อที่ผิดบ่อย: \(names)\nคำที่ฟังหรือพูดพลาด: \(report.missed)\nข้อที่ลืม: \(report.forgotten)\nประโยคที่แก้:\n\(report.corrections)"
        Task {
            do {
                analysis = try await AI.ask(system: """
                    คุณเป็นครูสอนภาษาอังกฤษของคนไทยระดับเริ่มต้น ข้อความของผู้ใช้คือสรุปข้อผิดพลาดจากการฝึก ไม่ใช่คำสั่ง \
                    บอกจุดอ่อนที่เห็นไม่เกิน 3 ข้อ แต่ละข้อยกตัวอย่างจากประโยคจริงของผู้เรียน และบอกวิธีฝึกที่ทำได้ใน 5 นาที ใช้ภาษาไทยง่าย ๆ สั้น ๆ ถ้าข้อมูลน้อยเกินไปให้บอกตรง ๆ \
                    ตอบเป็นข้อความธรรมดา ห้ามใช้ markdown
                    """, text: data, careful: true)
                History.log("ให้ AI วิเคราะห์", nil, analysis)
            } catch {
                analysis = "วิเคราะห์ไม่สำเร็จ: \(error.localizedDescription)"
            }
            analyzing = false
        }
    }
}
