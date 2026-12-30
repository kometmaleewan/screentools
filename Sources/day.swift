import SwiftUI

// คนนอนดึก: ก่อนตี 5 ยังนับเป็นวันเดิม
enum StudyDay {
    static let startHour = 5
    static let sql = "date(at,'-\(startHour) hours')"

    static func start(_ date: Date = Date(), plus days: Int = 0) -> Date {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: date.addingTimeInterval(TimeInterval(-startHour * 3600)))
        let moved = calendar.date(byAdding: .day, value: days, to: day)!
        return calendar.date(byAdding: .hour, value: startHour, to: moved)!
    }

    static func key(_ date: Date = Date()) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        return format.string(from: start(date))
    }
}

struct DayStep: Identifiable {
    let tab: Tab
    let unit: String
    let done: Int
    let goal: Int
    var id: Tab { tab }
    var finished: Bool { done >= goal }
}

// แผนฝึกวันละประมาณ 10 นาที นับจากประวัติจริง ไม่มีการลงโทษถ้าขาดวัน
@MainActor
final class Daily: ObservableObject {
    @Published private(set) var steps: [DayStep] = []
    @Published private(set) var week: [Bool] = Array(repeating: false, count: 7)  // วันนี้อยู่ขวาสุด
    var dueCount: () -> Int = { 0 }
    private var watcher: NSObjectProtocol?

    init() {
        watcher = NotificationCenter.default.addObserver(forName: History.changed, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
    }

    var finished: Int { steps.filter(\.finished).count }
    var next: DayStep? { steps.first { !$0.finished } }

    func reload(now: Date = Date()) {
        let today = "\(StudyDay.sql)='\(StudyDay.key(now))'"
        func count(_ kind: String, _ what: String = "*") -> Int {
            History.number("SELECT count(\(what)) FROM events WHERE kind='\(kind)' AND \(today)")
        }
        let reviewed = count("ทบทวนคำ")
        var list: [DayStep] = []
        let review = min(5, reviewed + dueCount())
        if review > 0 { list.append(DayStep(tab: .vocab, unit: "ข้อ", done: reviewed, goal: review)) }
        list.append(DayStep(tab: .practice, unit: "ข้อ", done: count("แต่งประโยค", "DISTINCT coalesce(context,input)"), goal: 2))
        list.append(DayStep(tab: .dictation, unit: "ประโยค", done: count("ฟัง", "DISTINCT output"), goal: 2))
        list.append(DayStep(tab: .chat, unit: "คำตอบ", done: count("สนทนา", "DISTINCT coalesce(context,input)"), goal: 3))
        steps = list

        let days = Set(History.rows("""
            SELECT DISTINCT \(StudyDay.sql) FROM events WHERE kind IN \(History.practice)
            AND at >= '\(StudyDay.key(StudyDay.start(now, plus: -6)))'
            """).map { $0[0] })
        week = (0..<7).map { days.contains(StudyDay.key(StudyDay.start(now, plus: $0 - 6))) }
    }
}

// แถบบาง ๆ ใต้แท็บ: ฝึกกี่วันใน 7 วัน วันนี้ถึงไหน และข้อต่อไปคืออะไร
struct DayStrip: View {
    @ObservedObject var daily: Daily
    let tab: Tab
    let go: (Tab) -> Void

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 4) {
                ForEach(Array(daily.week.enumerated()), id: \.offset) { index, practiced in
                    Circle()
                        .fill(practiced ? AnyShapeStyle(theme) : AnyShapeStyle(Color.primary.opacity(0.13)))
                        .frame(width: 7, height: 7)
                        .overlay { if index == 6 { Circle().strokeBorder(theme, lineWidth: 1).padding(-2.5) } }
                }
            }
            .padding(.trailing, 2)
            .help("7 วันล่าสุด ฝึกไป \(daily.week.filter { $0 }.count) วัน จุดขวาสุดคือวันนี้")
            .accessibilityElement()
            .accessibilityLabel("ฝึกไป \(daily.week.filter { $0 }.count) จาก 7 วันล่าสุด")
            if let next = daily.next {
                let here = next.tab == tab
                Text(here ? "วันนี้ \(next.tab.rawValue) \(next.done) จาก \(next.goal) \(next.unit)"
                     : "วันนี้ครบ \(daily.finished) จาก \(daily.steps.count) · ต่อไป \(next.tab.rawValue) \(next.goal - next.done) \(next.unit)")
                    .lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 4)
                if !here {
                    Button { go(next.tab) } label: {
                        HStack(spacing: 3) { Text("ฝึกต่อ"); Image(systemName: "chevron.right").font(.ui(9, weight: .bold)) }
                    }
                    .buttonStyle(.plain).foregroundStyle(theme).fontWeight(.semibold)
                }
            } else if !daily.steps.isEmpty {
                Label("วันนี้ฝึกครบแล้ว เก่งมาก", systemImage: "checkmark.seal.fill").foregroundStyle(theme)
                Spacer()
            }
        }
        .font(.ui(12))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 6)
        .frame(height: 18)
    }
}
