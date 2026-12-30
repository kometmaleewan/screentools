import SwiftUI

// ทบทวนทีละข้อ: นึกเองก่อน ใช้คำใบ้ได้ แล้วค่อยดูเฉลย
@MainActor
final class Review: ObservableObject {
    enum Phase { case asking, checking, done }

    @Published private(set) var card: Card?
    @Published private(set) var phase = Phase.asking
    @Published private(set) var lesson: Lesson?
    @Published private(set) var recall: Recall?
    @Published private(set) var hint = 0      // 1 คำสำคัญ 2 โครงประโยค
    @Published private(set) var revealed = false
    @Published var typed = ""
    @Published var message = ""
    @Published private(set) var round = 0     // เปลี่ยนเมื่อขึ้นข้อใหม่ ให้เคอร์เซอร์มารอในช่อง

    var due: () -> [Card] = { [] }
    var save: (Card) -> Void = { _ in }

    var cloze: Cloze? { card.flatMap { $0.box >= 2 ? Cloze($0) : nil } }
    var isSentence: Bool { card?.recall == true }
    var needsTyping: Bool { isSentence || cloze != nil }
    // โครงประโยคและคำสำคัญ สร้างจากเฉลยเอง
    var ladder: Ladder? { card.flatMap { Ladder(english: $0.term, thai: $0.meaning, words: "") } }

    // ข้อที่ทำค้างอยู่ยังอยู่ที่เดิม ขึ้นข้อใหม่เมื่อยังไม่มีหรือถูกลบไปแล้ว
    func resume(_ cards: [Card]) {
        if let card, phase != .done, let same = cards.first(where: { $0.id == card.id }), same.due <= Date() { return }
        if phase == .done && card != nil { return }
        next()
    }

    func next() {
        let waiting = due()
        // ข้อเดิมที่เพิ่งพลาดไม่ถามซ้ำติดกัน ถ้ายังมีข้ออื่น
        card = waiting.first { $0.id != card?.id } ?? waiting.first
        phase = .asking
        lesson = nil
        recall = nil
        hint = 0
        revealed = false
        typed = ""
        message = ""
        round += 1
    }

    func showHint() { hint = min(hint + 1, 2) }
    func reveal() { revealed = true }

    func check() {
        guard let card, phase == .asking else { return }
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        message = ""
        if let cloze {
            let right = sameSentence(text, cloze.answer) || sameSentence(text, card.term)
            if !right && editDistance(text, cloze.answer) <= 1 { message = "เกือบถูกแล้ว สะกดผิดนิดเดียว" }
            return finish(right ? (hint > 0 ? .hinted : .good) : .forgot, typed: text, topics: right ? [] : ["spelling"].filter { _ in !message.isEmpty })
        }
        if ([card.term] + (card.also ?? [])).contains(where: { sameSentence(text, $0) }) {
            lesson = .right(text, meaning: "", better: sameSentence(text, card.term) ? nil : card.term)
            return finish(hint > 0 ? .hinted : .good, typed: text)
        }
        phase = .checking
        let current = round
        Task {
            do {
                var found = try await Teacher.check(text, thai: card.meaning)
                guard current == round else { return }
                if found.isRight && found.ok == true {
                    // ถูกแต่ใช้คำต่างจากเฉลย จำไว้ว่าคราวหน้าตอบแบบนี้ก็ถูก
                    self.card?.also = (card.also ?? []) + [text]
                }
                if found.isRight { found.better = card.term }
                lesson = found
                finish(found.isRight ? (hint > 0 ? .hinted : .good) : .forgot, typed: text, topics: found.topics)
            } catch {
                guard current == round else { return }
                // ต่อ AI ไม่ได้: ให้เทียบกับเฉลยแล้วบอกเอง
                phase = .asking
                revealed = true
                message = "ตรวจไม่ได้ตอนนี้ เทียบกับเฉลยแล้วบอกเองได้เลย"
            }
        }
    }

    // นึกไม่ออก หรือให้คะแนนตัวเองหลังเห็นเฉลย
    func rate(_ result: Recall) {
        guard phase == .asking else { return }
        revealed = true
        finish(result, typed: nil)
    }

    private func finish(_ result: Recall, typed text: String?, topics: [String] = []) {
        guard let card else { return }
        History.log("ทบทวนคำ", card.term, text, correct: result == .forgot ? 0 : 1, total: 1, context: card.short, topics: topics)
        recall = result
        phase = .done
        save(scheduled(card, result))
    }

    func close() { if phase == .done { card = nil; phase = .asking } }
}

struct ReviewView: View {
    @ObservedObject var store: Store
    @ObservedObject var model: Review
    @State private var showingAll = false

    init(store: Store) {
        self.store = store
        model = store.review
    }

    var body: some View {
        Group {
            if showingAll { all } else if let card = model.card { question(card) } else { empty }
        }
        .onAppear { model.resume(store.cards) }
        // ข้อที่นึกไม่ออกกลับมาถามเองเมื่อครบเวลา
        .onReceive(Timer.publish(every: 20, on: .main, in: .common).autoconnect()) { _ in
            if model.card == nil { model.resume(store.cards) }
        }
        if !store.saveError.isEmpty { Text(store.saveError).foregroundStyle(.red) }
        HStack {
            Button(showingAll ? "กลับไปทบทวน" : "ดูทั้งหมด \(store.cards.count) ข้อ") {
                showingAll.toggle()
                if !showingAll { model.resume(store.cards) }
            }
            .disabled(store.cards.isEmpty && !showingAll)
            Spacer()
            addMenu
        }
    }

    // MARK: ถามทีละข้อ

    private func question(_ card: Card) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(model.isSentence ? "พูดเป็นภาษาอังกฤษว่าอะไร" : model.cloze != nil ? "เติมคำในช่องว่าง" : "คำนี้แปลว่าอะไร")
                    Spacer()
                    Text("เหลือ \(max(store.dueCards.count, model.phase == .done ? 0 : 1)) ข้อ")
                }
                .foregroundStyle(.secondary)
                prompt(card)
                if model.needsTyping { typing(card) } else { flipping(card) }
            }
        }
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder private func prompt(_ card: Card) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.isSentence {
                Text(card.meaning).font(.ui(20, weight: .semibold)).lineSpacing(4)
            } else if let cloze = model.cloze {
                Text(cloze.sentence).font(.ui(18, weight: .semibold)).lineSpacing(4)
                Text(card.short).foregroundStyle(.secondary)
            } else {
                HStack(alignment: .top) {
                    Text(card.term).font(.ui(22, weight: .semibold))
                    Spacer()
                    SpeakButton { speak(card.term, language: "en-US") }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .glassCard(theme.opacity(0.10), radius: 16)
    }

    @ViewBuilder private func typing(_ card: Card) -> some View {
        InputBox(text: $model.typed, minHeight: 40, maxHeight: 120,
                 placeholder: model.isSentence ? "นึกเองก่อน พิมพ์แล้วกด Return" : "พิมพ์คำที่หายไป", focusKey: model.round)
            .disabled(model.phase != .asking || model.revealed)
        if model.hint > 0, model.phase == .asking, !model.revealed { clues(card) }
        if model.phase == .checking { ProgressView("ครูกำลังตรวจ…").controlSize(.small) }
        if !model.message.isEmpty { Text(model.message).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
        if model.phase == .done || model.revealed { result(card) }
        HStack {
            if model.phase == .done {
                Button("ข้อต่อไป") { model.next() }.buttonStyle(.main).keyboardShortcut(.return, modifiers: [])
            } else if model.revealed {
                Button("ของฉันถูก") { model.rate(model.hint > 0 ? .hinted : .good) }.buttonStyle(.main)
                Button("ยังไม่ถูก") { model.rate(.forgot) }
            } else {
                Button("ตรวจ") { model.check() }.buttonStyle(.main).keyboardShortcut(.return, modifiers: [])
                    .disabled(model.phase == .checking || model.typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if model.hint < 2 { Button("คำใบ้", systemImage: "lightbulb") { model.showHint() }.disabled(model.phase == .checking) }
                Spacer()
                Button("นึกไม่ออก") { model.rate(.forgot) }.disabled(model.phase == .checking)
            }
        }
    }

    @ViewBuilder private func clues(_ card: Card) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let cloze = model.cloze {
                Text("ขึ้นต้นด้วย \(String(cloze.answer.prefix(model.hint == 1 ? 1 : 3))) · \(cloze.answer.count) ตัวอักษร")
            } else if let ladder = model.ladder {
                if model.hint == 1 {
                    Text("คำสำคัญ: \(ladder.words.joined(separator: ", "))")
                } else {
                    Text(ladder.frame).font(.ui(15))
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(Color.yellow.opacity(0.10))
    }

    @ViewBuilder private func result(_ card: Card) -> some View {
        if model.isSentence, let lesson = model.lesson {
            LessonView(lesson: lesson, original: model.typed)
        } else {
            if let recall = model.recall, model.needsTyping, !model.typed.isEmpty {
                Label(recall == .forgot ? "ยังไม่ถูก" : "ถูกต้อง", systemImage: recall == .forgot ? "xmark.circle" : "checkmark.circle.fill")
                    .foregroundStyle(recall == .forgot ? .orange : .green)
            }
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("เฉลย").font(.ui(10)).foregroundStyle(.secondary)
                    Text(model.cloze?.answer ?? card.term).font(.ui(17, weight: .semibold)).textSelection(.enabled)
                    if model.isSentence, let other = card.also?.first { Text("หรือ \(other)").foregroundStyle(.secondary).textSelection(.enabled) }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer()
                SpeakButton { speak(model.cloze == nil ? card.term : Cloze(card).map { $0.sentence.replacingOccurrences(of: "______", with: $0.answer) } ?? card.term,
                                    language: "en-US") }
            }
        }
        if let recall = model.recall { Text(comeback(recall)).font(.ui(10)).foregroundStyle(.secondary) }
    }

    private func comeback(_ recall: Recall) -> String {
        guard let card = model.card else { return "" }
        switch recall {
        case .good: return "จะถามอีกครั้งในอีก \(reviewDays[min(card.box + 1, reviewDays.count - 1)]) วัน"
        case .hinted: return "ใช้คำใบ้ช่วย จะถามอีกครั้งพรุ่งนี้"
        case .forgot: return "ไม่เป็นไร จะกลับมาถามใหม่อีกที"
        }
    }

    @ViewBuilder private func flipping(_ card: Card) -> some View {
        if model.revealed {
            Text(card.meaning).font(.ui(14)).lineSpacing(3).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(12).frame(maxWidth: .infinity, alignment: .leading).glassCard()
        }
        HStack {
            if model.phase == .done {
                Button("ข้อต่อไป") { model.next() }.buttonStyle(.main).keyboardShortcut(.return, modifiers: [])
            } else if model.revealed {
                Button("จำได้") { model.rate(model.hint > 0 ? .hinted : .good); model.next() }.buttonStyle(.main).keyboardShortcut(.return, modifiers: [])
                Button("ยังจำไม่ได้") { model.rate(.forgot); model.next() }
            } else {
                Button("ดูคำแปล") { model.reveal() }.buttonStyle(.main).keyboardShortcut(.return, modifiers: [])
            }
        }
    }

    // MARK: ไม่มีข้อที่ถึงรอบ

    private var empty: some View {
        VStack(spacing: 10) {
            Image(systemName: store.cards.isEmpty ? "tray" : "checkmark.seal").font(.ui(34, weight: .light)).foregroundStyle(theme)
            Text(store.cards.isEmpty ? "ยังไม่มีอะไรให้ทบทวน" : "ทบทวนครบแล้วสำหรับตอนนี้").font(.ui(16, weight: .semibold))
            Text(store.cards.isEmpty ? "ประโยคที่คุณเขียนหรือพูดผิดจะมารอที่นี่เอง หรือกดเติมข้อใหม่ด้านล่าง" : upcoming)
                .foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var upcoming: String {
        guard let first = store.cards.map(\.due).min() else { return "" }
        if first < StudyDay.start(plus: 1) { return "มีข้อที่จะถามใหม่ในอีกไม่กี่นาที" }
        let day = StudyDay.key(first), count = store.cards.filter { StudyDay.key($0.due) == day }.count
        return day == StudyDay.key(StudyDay.start(plus: 1)) ? "พรุ่งนี้มี \(count) ข้อ"
            : "รอบถัดไป \(first.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "th_TH")))) มี \(count) ข้อ"
    }

    private var addMenu: some View {
        Menu {
            ForEach(Deck.all) { deck in
                let left = store.unused(deck)
                Button("\(deck.name) (เหลือ \(left.count))") { store.addFrom(deck) }.disabled(left.isEmpty)
            }
        } label: {
            Label("เติม \(Deck.batch) ข้อใหม่", systemImage: "plus")
        }
        .menuStyle(.button)
        .fixedSize()
        .help("เพิ่มประโยคหรือคำใหม่เข้ามาในสมุดทบทวน")
    }

    // MARK: ทั้งหมดในสมุด

    private var all: some View {
        List(store.cards.reversed()) { card in
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(card.term).lineLimit(2)
                    Text(card.short).font(.ui(10)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                HStack(spacing: 2) {
                    ForEach(1..<reviewDays.count, id: \.self) { step in
                        Circle().fill(step <= card.box ? AnyShapeStyle(theme) : AnyShapeStyle(Color.primary.opacity(0.12))).frame(width: 5, height: 5)
                    }
                }
                .padding(.top, 6)
                .help("จำได้ติดกัน \(card.box) รอบ")
                Button { store.delete(card) } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                    .help("ลบข้อนี้")
            }
            .listRowSeparatorTint(.primary.opacity(0.08))
        }
        .glassList()
        .frame(maxHeight: .infinity)
    }
}

// ชุดประโยคและคำที่เติมเข้าสมุดได้ครั้งละไม่กี่ข้อ
struct Deck: Identifiable {
    static let batch = 5
    let id: String
    let name: String
    let cards: [Card]

    static let all: [Deck] = [
        Deck(id: "work", name: "ประโยคสัมภาษณ์ ประชุม พรีเซนต์", cards: sentences(from: 65)),
        Deck(id: "team", name: "ประโยคคุยงานกับทีม", cards: sentences(from: 50)),
        Deck(id: "study", name: "ประโยคในมหาวิทยาลัย", cards: sentences(from: 35)),
    ]

    // drills เรียงเป็นกลุ่มละ 15: 20 ข้อเดิม แล้วชีวิตประจำวัน มหาวิทยาลัย ทีม และสัมภาษณ์/ประชุม/พรีเซนต์
    private static func sentences(from start: Int) -> [Card] {
        drills.dropFirst(start).prefix(15).map { Card(term: $0.en, meaning: $0.th, recall: true) }
    }
}
