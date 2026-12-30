import AppKit
import SwiftUI

// ดูและแก้สิ่งที่อยู่ในคลิปบอร์ด เนื้อหาไม่ถูกบันทึกลงประวัติ
@MainActor
final class ClipStore: ObservableObject {
    @Published var text = ""
    @Published var image: NSImage?
    @Published var files: [URL] = []
    @Published var message = ""
    @Published var secret = false
    private(set) var original = ""
    private var seen = -1
    let board: NSPasteboard
    var isVisible: () -> Bool = { false }

    init(board: NSPasteboard = .general) { self.board = board }

    var dirty: Bool { text != original }

    func load() {
        seen = board.changeCount
        text = ""
        image = nil
        files = []
        message = ""
        let hidden = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"]
        secret = board.types?.contains { hidden.contains($0.rawValue) } == true
        if secret {
            message = "เป็นข้อมูลลับ จึงไม่แสดง"
        } else if let urls = board.readObjects(forClasses: [NSURL.self],
                                               options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            files = urls
        } else if let string = board.string(forType: .string) {
            text = string
        } else if let picture = NSImage(pasteboard: board) {
            image = picture
        } else {
            message = "คลิปบอร์ดว่าง หรือเป็นข้อมูลที่แสดงไม่ได้"
        }
        original = text
    }

    // มีการก๊อปใหม่: โหลดใหม่ แต่ไม่ทับข้อความที่กำลังแก้ค้างอยู่
    func poll() {
        guard isVisible(), board.changeCount != seen else { return }
        if dirty {
            message = "คลิปบอร์ดเปลี่ยนแล้ว กด \"โหลดใหม่\" หรือ \"บันทึก\""
        } else {
            load()
        }
    }

    func write() {
        board.clearContents()
        board.setString(text, forType: .string)
        seen = board.changeCount
        original = text
        message = "บันทึกกลับแล้ว วาง (⌘V) ได้เลย"
        History.log("แก้คลิปบอร์ด")
    }

    func clear() {
        board.clearContents()
        load()
        History.log("ล้างคลิปบอร์ด")
    }
}

// ถาดพักไฟล์ก่อนส่ง AirDrop เก็บแค่ตำแหน่งไฟล์ ไม่คัดลอกหรือลบตัวไฟล์
@MainActor
final class ShelfStore: ObservableObject {
    @Published private(set) var files: [URL] = []
    @Published var message = ""
    private let key = "shelf"
    var onSend: () -> Void = {}

    init() {
        files = (UserDefaults.standard.stringArray(forKey: key) ?? [])
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func add(_ urls: [URL]) {
        var new: [URL] = []
        for url in urls.map(\.standardizedFileURL) where url.isFileURL && !files.contains(url) && !new.contains(url) {
            new.append(url)
        }
        guard !new.isEmpty else { return }
        set(files + new)
        History.log("เตรียม AirDrop", new.map(\.lastPathComponent).joined(separator: ", "))
    }

    func remove(_ url: URL) { set(files.filter { $0 != url }) }
    func clear() { set([]) }

    private func set(_ new: [URL]) {
        files = new
        message = ""
        UserDefaults.standard.set(new.map(\.path), forKey: key)
    }

    func send() {
        set(files.filter { FileManager.default.fileExists(atPath: $0.path) })
        guard !files.isEmpty else { return }
        guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: files) else {
            message = "ใช้ AirDrop ไม่ได้ตอนนี้ ตรวจว่าเปิด Wi-Fi และบลูทูธแล้ว"
            return
        }
        History.log("ส่ง AirDrop", files.map(\.lastPathComponent).joined(separator: ", "))
        onSend()
        NSApp.activate(ignoringOtherApps: true)
        service.perform(withItems: files)
    }
}

struct ClipView: View {
    @ObservedObject var store: ClipStore
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Group {
            if let image = store.image {
                Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !store.files.isEmpty {
                List(store.files, id: \.self) { Text($0.lastPathComponent).lineLimit(1) }.glassList()
            } else if !store.secret {
                TextEditor(text: $store.text)
                    .font(.ui(13))
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .glassCard()
            } else {
                Spacer()
            }
        }
        .onReceive(timer) { _ in store.poll() }
        if !store.message.isEmpty {
            Text(store.message).font(.ui(10)).foregroundStyle(.secondary)
        }
        if !store.text.isEmpty {
            Text("\(store.text.count) ตัวอักษร · บันทึกแล้วจะเหลือเป็นข้อความธรรมดา")
                .font(.ui(10)).foregroundStyle(.secondary)
        }
        HStack {
            Button("บันทึก ⌘↩") { store.write() }
                .keyboardShortcut(.return, modifiers: .command)
                .buttonStyle(.main)
                .disabled(!store.dirty)
            Button("จัดบรรทัด") { store.text = cleanCopiedText(store.text) }.disabled(store.text.isEmpty)
            Spacer()
            Button("โหลดใหม่") { store.load() }
            Button { store.clear() } label: { Image(systemName: "trash") }.help("ล้างคลิปบอร์ด")
        }
    }
}

struct ShelfView: View {
    @ObservedObject var store: ShelfStore
    @State private var targeted = false

    var body: some View {
        ZStack {
            if store.files.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "tray.and.arrow.down").font(.ui(34, weight: .light))
                    Text("ลากไฟล์หรือโฟลเดอร์มาวางที่นี่")
                }
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(store.files, id: \.self) { url in
                    HStack {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                            .resizable().frame(width: 20, height: 20)
                        Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button { store.remove(url) } label: { Image(systemName: "xmark.circle") }
                            .buttonStyle(.borderless)
                            .help("เอาออกจากถาด (ไม่ลบไฟล์)")
                    }
                    .onDrag { NSItemProvider(object: url as NSURL) }
                }
                .scrollContentBackground(.hidden)
            }
        }
        .glassCard(targeted ? theme.opacity(0.22) : nil)
        .dropDestination(for: URL.self) { urls, _ in
            store.add(urls)
            return true
        } isTargeted: { targeted = $0 }
        if !store.message.isEmpty { Text(store.message).font(.ui(10)).foregroundStyle(.red) }
        HStack {
            Button("ส่งผ่าน AirDrop") { store.send() }
                .buttonStyle(.main)
                .disabled(store.files.isEmpty)
            Spacer()
            Button("ล้างถาด") { store.clear() }.disabled(store.files.isEmpty)
        }
    }
}
