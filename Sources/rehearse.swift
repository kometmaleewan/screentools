import SwiftUI

// ซ้อมพูดตามบท: แบ่งบทเป็นช่วง ๆ จับเวลา และบอกว่าเร็วหรือช้ากว่าที่ตั้งใจ
struct Script {
    struct Part: Identifiable { let id: Int; let text: String; let weight: Double }  // weight = ความยาวที่ต้องพูด
    let parts: [Part]
    var weight: Double { parts.reduce(0) { $0 + $1.weight } }
    let thai: Bool

    // เว้นบรรทัดว่างหนึ่งบรรทัด = ขึ้นช่วงใหม่
    init(_ text: String) {
        let thai = hasThai(text)
        let pieces = text.replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .split(separator: "", omittingEmptySubsequences: true).map { $0.joined(separator: "\n") }
        parts = pieces.enumerated().map { Part(id: $0.offset, text: $0.element, weight: Script.weight($0.element)) }
        self.thai = thai
    }

    // ไทยนับตัวอักษรที่ออกเสียง (ไม่นับสระบนล่างและวรรณยุกต์) อังกฤษนับคำแล้วแปลงให้เทียบกันได้
    static func weight(_ text: String) -> Double {
        let marks = CharacterSet.nonBaseCharacters
        let thai = text.unicodeScalars.filter { (0x0E01...0x0E4E).contains($0.value) && !marks.contains($0) }.count
        let words = text.components(separatedBy: CharacterSet(charactersIn: "a"..."z").union(CharacterSet(charactersIn: "A"..."Z"))
            .union(.decimalDigits).union(CharacterSet(charactersIn: "'’")).inverted).filter { !$0.isEmpty }.count
        return Double(thai) + Double(words) * 5
    }
}

func clockText(_ seconds: Double) -> String {
    let value = Int(abs(seconds).rounded())
    return String(format: "%d:%02d", value / 60, value % 60)
}

@MainActor
final class Rehearsal: ObservableObject {
    struct Result { let total: Double; let target: Double; let parts: [(title: String, spent: Double, plan: Double)]; let complete: Bool }

    @Published var text = UserDefaults.standard.string(forKey: "rehearseScript") ?? "" {
        didSet { UserDefaults.standard.set(text, forKey: "rehearseScript") }
    }
    @AppStorage("rehearseMinutes") var minutes = 5
    @Published private(set) var running = false
    @Published private(set) var index = 0
    @Published private(set) var elapsed = 0.0
    @Published private(set) var result: Result?
    private(set) var script = Script("")
    private var started = Date(), marks: [Double] = []
    private var ticker: Timer?

    // น้ำหนักต่อวินาที ค่าเริ่มต้นเป็นจังหวะพูดหน้าห้องทั่วไป ซ้อมจบแล้วใช้จังหวะจริงของเรา
    private func paceKey(_ thai: Bool) -> String { thai ? "paceThai" : "paceEnglish" }
    func pace(_ script: Script) -> Double {
        let saved = UserDefaults.standard.double(forKey: paceKey(script.thai))
        return saved > 0 ? saved : (script.thai ? 9.5 : 9.5)
    }
    func measured(_ script: Script) -> Bool { UserDefaults.standard.double(forKey: paceKey(script.thai)) > 0 }
    func estimate(_ script: Script) -> Double { script.weight / pace(script) }

    var target: Double { Double(minutes) * 60 }
    // เวลาที่ควรพูดจบแต่ละช่วง ตามสัดส่วนความยาว
    func plan(_ part: Script.Part) -> Double { script.weight == 0 ? 0 : target * part.weight / script.weight }
    func planned(through index: Int) -> Double { script.parts.prefix(index + 1).reduce(0) { $0 + plan($1) } }

    func start() {
        script = Script(text)
        guard !script.parts.isEmpty else { return }
        index = 0
        marks = []
        elapsed = 0
        result = nil
        started = Date()
        running = true
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if let self, self.running { self.elapsed = Date().timeIntervalSince(self.started) } }
        }
    }

    func next() {
        guard running else { return }
        marks.append(Date().timeIntervalSince(started))
        if index + 1 < script.parts.count { index += 1 } else { finish(complete: true) }
    }

    func stop() {
        guard running else { return }
        marks.append(Date().timeIntervalSince(started))
        finish(complete: false)
    }

    private func finish(complete: Bool) {
        running = false
        ticker?.invalidate()
        let total = marks.last ?? 0
        var before = 0.0
        let parts = zip(script.parts, marks).map { part, mark -> (title: String, spent: Double, plan: Double) in
            defer { before = mark }
            return (String(part.text.prefix(28)), mark - before, plan(part))
        }
        result = Result(total: total, target: target, parts: parts, complete: complete)
        // พูดจบจริงเท่านั้นถึงใช้เป็นจังหวะของเรา กดข้ามเร็ว ๆ ไม่นับ
        let speed = script.weight / max(total, 1)
        if complete && total >= 20 && (3...22).contains(speed) { UserDefaults.standard.set(speed, forKey: paceKey(script.thai)) }
        if total >= 20 { History.log("ซ้อมพูด", String(script.parts[0].text.prefix(60)), "\(Int(total / 60)) นาที \(Int(total) % 60) วินาที จากที่ตั้งไว้ \(minutes) นาที") }
    }

    func close() { result = nil }
}

struct RehearseView: View {
    @ObservedObject var model: Rehearsal

    var body: some View {
        if model.running { talking } else if let result = model.result { summary(result) } else { editor }
    }

    @ViewBuilder private var editor: some View {
        let script = Script(model.text)
        Text("วางบทที่จะพูด เว้นหนึ่งบรรทัดเพื่อแบ่งช่วง").foregroundStyle(.secondary)
        InputBox(text: $model.text, minHeight: 190, maxHeight: 240, placeholder: "เช่น บทพิตช์ บทพรีเซนต์ หรือบทแนะนำตัว")
        HStack {
            Stepper("เวลาที่มี \(model.minutes) นาที", value: $model.minutes, in: 1...30).fixedSize()
            Spacer()
            Text("\(script.parts.count) ช่วง").foregroundStyle(.secondary)
        }
        if script.weight > 0 {
            let guess = model.estimate(script), gap = guess - model.target
            VStack(alignment: .leading, spacing: 3) {
                Text("น่าจะใช้ประมาณ \(clockText(guess)) นาที").fontWeight(.semibold)
                Text((abs(gap) <= model.target * 0.1 ? "พอดีกับเวลาที่มี" : gap > 0 ? "เกินไปราว \(clockText(gap)) ควรตัดบท" : "เหลือเวลาราว \(clockText(gap))")
                     + (model.measured(script) ? " คิดจากจังหวะพูดของคุณครั้งก่อน" : " คิดจากจังหวะพูดทั่วไป ซ้อมหนึ่งรอบแล้วจะแม่นขึ้น"))
                    .font(.ui(10)).foregroundStyle(gap > model.target * 0.1 ? .orange : .secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        Button { model.start() } label: { Label("เริ่มซ้อม", systemImage: "play.fill").frame(maxWidth: .infinity) }
            .buttonStyle(.main).controlSize(.large)
            .disabled(script.parts.isEmpty)
        Spacer(minLength: 0)
    }

    @ViewBuilder private var talking: some View {
        let part = model.script.parts[model.index]
        let due = model.planned(through: model.index), late = model.elapsed - due
        HStack(alignment: .firstTextBaseline) {
            Text(clockText(model.elapsed)).font(.ui(34, weight: .light, design: .rounded).monospacedDigit())
            Text("จาก \(model.minutes):00").foregroundStyle(.secondary)
            Spacer()
            Text(late > 3 ? "ช้าไป \(clockText(late))" : "ช่วงนี้จบที่ \(clockText(due))")
                .foregroundStyle(late > 3 ? .orange : .secondary)
        }
        ProgressView(value: min(model.elapsed / model.target, 1)).tint(model.elapsed > model.target ? .orange : theme)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(part.text).font(.ui(21, weight: .medium)).lineSpacing(7)
                if model.index + 1 < model.script.parts.count {
                    Text(model.script.parts[model.index + 1].text).font(.ui(14)).foregroundStyle(.tertiary).lineLimit(3)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
        }
        .id(model.index)
        .frame(maxHeight: .infinity)
        .glassCard()
        HStack {
            Button(model.index + 1 < model.script.parts.count ? "ช่วงต่อไป (\(model.index + 1) จาก \(model.script.parts.count))" : "พูดจบแล้ว") { model.next() }
                .buttonStyle(.main).keyboardShortcut(.return, modifiers: [])
            Spacer()
            Button("หยุด") { model.stop() }
        }
    }

    @ViewBuilder private func summary(_ result: Rehearsal.Result) -> some View {
        let gap = result.total - result.target
        VStack(alignment: .leading, spacing: 4) {
            Text("ใช้เวลา \(clockText(result.total)) นาที").font(.ui(22, weight: .semibold))
            Text(!result.complete ? "หยุดก่อนจบบท" : abs(gap) <= 10 ? "พอดีเวลา" : gap > 0 ? "เกินไป \(clockText(gap)) ลองตัดช่วงที่ยาวกว่าแผน" : "เหลือเวลา \(clockText(gap))")
                .foregroundStyle(result.complete && gap > 10 ? .orange : .secondary)
        }
        ScrollView {
            VStack(spacing: 8) {
                ForEach(Array(result.parts.enumerated()), id: \.offset) { index, part in
                    HStack {
                        Text("\(index + 1)").foregroundStyle(.secondary).frame(width: 18)
                        Text(part.title).lineLimit(1)
                        Spacer()
                        Text(clockText(part.spent)).monospacedDigit()
                        Text("แผน \(clockText(part.plan))").font(.ui(10)).monospacedDigit()
                            .foregroundStyle(part.spent > part.plan * 1.15 + 3 ? .orange : .secondary)
                    }
                }
            }
            .padding(12)
        }
        .frame(maxHeight: .infinity)
        .glassCard()
        HStack {
            Button("ซ้อมอีกรอบ") { model.start() }.buttonStyle(.main)
            Button("แก้บท") { model.close() }
        }
    }
}
