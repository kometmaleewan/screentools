import SwiftUI

// เนื้อหาที่มากับแอป (ไม่ใช้ AI): บทเรียนสั้น ประโยคฝึกฟัง คำทักของ Mint และบทบาทสมมติ
// ตัวเนื้อหาอยู่ใน topics.swift, drills.swift, openers.swift, scenes.swift แก้หรือเพิ่มได้เลย

struct Topic: Identifiable {
    struct Pair { let wrong: String; let right: String; let thai: String }
    let id: String        // รหัสที่เก็บในประวัติ
    let name: String      // ชื่อไทยสั้น ๆ
    let rule: String      // กฎหลัก
    let points: [String]  // สูตรหรือข้อสังเกต
    let pairs: [Pair]     // ผิด → ถูก
}

struct Drill: Equatable { let en: String; let th: String }

// ประโยคเปิดของ Mint
struct Opener { let area: String; let en: String; let th: String; let starters: [String] }

// บทบาทสมมติในหน้าคุย
struct Scene: Identifiable {
    let id: String
    let name: String         // ชื่อไทยสั้น ๆ บนปุ่ม
    let symbol: String       // ชื่อ SF Symbol
    let goal: String         // ไทย 1 บรรทัด: ฝึกอะไร
    let partner: String      // ชื่อคู่สนทนา
    let opening: String      // ประโยคแรกของคู่สนทนา
    let openingThai: String
    let starters: [String]   // คำขึ้นต้นประโยค ให้ผู้เรียนเติมเอง
    let turns: Int           // ตอบกี่ครั้งถือว่าครบ
    let role: String         // คำสั่งให้ AI ที่สวมบท
    let coach: String        // สิ่งที่โค้ชดูตอนสรุปผล
}

let topicIDs = Set(topics.map(\.id))
func topicName(_ code: String) -> String { topics.first { $0.id == code }?.name ?? code }

// เรื่องที่เน้นประจำสัปดาห์: เลือกจากที่ผิดบ่อยที่สุดของตัวเอง
enum Focus {
    // เรื่องที่แต่งโจทย์ให้ฝึกตรงจุดได้ ส่วนการสะกดและเลือกคำ ฝึกผ่านการทบทวน
    static let grammar = ["past", "perfect", "present", "be", "future", "article", "plural", "preposition",
                          "subject", "verbform", "wordform", "passive", "connector", "order"]
    // ยังไม่มีประวัติ: เริ่มจากเรื่องที่คนไทยพลาดบ่อย
    private static let first = ["article", "be", "past", "preposition", "verbform", "plural"]

    static func current(now: Date = Date()) -> String {
        let saved = UserDefaults.standard.string(forKey: "focusTopic") ?? ""
        let since = UserDefaults.standard.object(forKey: "focusSince") as? Date ?? .distantPast
        if grammar.contains(saved) && now.timeIntervalSince(since) < 7 * 86400 && since <= now { return saved }
        let counts = TopicCount.list(days: 21)
        let worst = counts.first { grammar.contains($0.id) && $0.count >= 2 && ($0.id != saved || counts.count == 1) }?.id
        let next = worst ?? first.first { $0 != saved } ?? first[0]
        choose(next, now: now)
        return next
    }

    static func choose(_ id: String, now: Date = Date()) {
        UserDefaults.standard.set(id, forKey: "focusTopic")
        UserDefaults.standard.set(now, forKey: "focusSince")
    }
}

// บทเรียนย่อ อ่านจบใน 1 นาที
struct TopicCard: View {
    let topic: Topic

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(topic.rule).font(.ui(14, weight: .medium)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            ForEach(topic.points, id: \.self) { point in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Circle().fill(theme).frame(width: 5, height: 5).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 3 }
                    Text(point).fixedSize(horizontal: false, vertical: true)
                }
            }
            ForEach(topic.pairs, id: \.right) { pair in
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(pair.wrong).strikethrough().foregroundStyle(.secondary)
                        highlighted(pair.right, from: pair.wrong).fontWeight(.medium)
                        Text(pair.thai).font(.ui(10)).foregroundStyle(.secondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    SpeakButton { speak(pair.right, language: "en-US") }
                }
                .padding(8)
                .glassCard()
            }
        }
        .font(.ui(13))
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
