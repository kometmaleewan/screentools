import AppKit
import IOKit.pwr_mgt
import SwiftUI

// ไม่ให้เครื่องหลับระหว่างปล่อยให้งานรัน ตั้งเวลาเลิกได้ และบอกสถานะตอนนี้ของเครื่อง
@MainActor
final class KeepAwake: ObservableObject {
    @Published private(set) var until: Date?     // nil = ปิดอยู่, distantFuture = จนกว่าจะปิดเอง
    @Published private(set) var status = MacStatus()
    @Published private(set) var error = ""
    private var assertion: IOPMAssertionID = 0
    private var ticker: Timer?

    var active: Bool { until != nil }

    func start(hours: Double?) {
        stop(log: false)
        // กันเฉพาะเครื่องหลับ จอยังดับได้ตามปกติ ประหยัดไฟกว่า
        let made = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                                               IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                               "ScreenTools: ไม่ให้เครื่องหลับ" as CFString, &assertion)
        guard made == kIOReturnSuccess else { error = "สั่งไม่ให้หลับไม่สำเร็จ"; return }
        error = ""
        until = hours.map { Date().addingTimeInterval($0 * 3600) } ?? .distantFuture
        History.log("ไม่ให้เครื่องหลับ", hours.map { "\(Int($0)) ชั่วโมง" } ?? "จนกว่าจะปิด")
        ticker = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let until = self.until else { return }
                if until <= Date() { self.stop() } else { self.objectWillChange.send() }
            }
        }
        refresh()
    }

    func stop(log: Bool = true) {
        guard active else { return }
        IOPMAssertionRelease(assertion)
        assertion = 0
        until = nil
        ticker?.invalidate()
        if log { History.log("ให้เครื่องหลับได้ตามปกติ") }
        refresh()
    }

    var left: String {
        guard let until else { return "" }
        if until == .distantFuture { return "จนกว่าจะกดปิด" }
        let minutes = max(1, Int((until.timeIntervalSinceNow / 60).rounded(.up)))
        return minutes >= 60 ? "อีก \(minutes / 60) ชม. \(minutes % 60) นาที" : "อีก \(minutes) นาที"
    }

    func refresh() {
        Task.detached {
            let found = MacStatus.read()
            await MainActor.run { self.status = found }
        }
    }
}

// อ่านจากคำสั่ง pmset ของระบบ
struct MacStatus: Equatable {
    var idleMinutes: Int?          // เครื่องหลับเองเมื่อไม่ได้ใช้กี่นาที 0 = ไม่หลับเอง
    var holders: [String] = []     // แอปที่กันไม่ให้หลับอยู่
    var battery: Int?
    var plugged = true
    var free: Int64 = 0
    var total: Int64 = 0

    static func read() -> MacStatus {
        var status = MacStatus()
        status.parse(settings: run(["-g"]))
        status.parse(battery: run(["-g", "batt"]))
        let volume = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        status.free = volume?.volumeAvailableCapacityForImportantUsage ?? 0
        status.total = Int64(volume?.volumeTotalCapacity ?? 0)
        return status
    }

    private static func run(_ arguments: [String]) -> String {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    // บรรทัดแบบ " sleep                1 (sleep prevented by powerd, caffeinate)"
    mutating func parse(settings: String) {
        guard let line = settings.components(separatedBy: "\n").map({ $0.trimmingCharacters(in: .whitespaces) })
            .first(where: { $0.hasPrefix("sleep ") }) else { return }
        idleMinutes = line.split(separator: " ").dropFirst().first.flatMap { Int($0) }
        if let range = line.range(of: "prevented by ") {
            // powerd กันไว้เฉพาะตอนจอเปิด จึงไม่นับ
            holders = line[range.upperBound...].replacingOccurrences(of: ")", with: "")
                .components(separatedBy: ", ").map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && $0 != "powerd" }
                .reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
        }
    }

    mutating func parse(battery text: String) {
        plugged = !text.contains("Battery Power")
        if let range = text.range(of: "[0-9]+(?=%)", options: .regularExpression) { battery = Int(text[range]) }
    }

    // เครื่องจะหลับเองระหว่างที่ไม่มีคนใช้ไหม
    var staysAwake: Bool { idleMinutes == 0 || !holders.isEmpty }
}

struct AwakeCard: View {
    @ObservedObject var model: KeepAwake

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: model.active || model.status.staysAwake ? "sun.max.fill" : "moon.fill").foregroundStyle(theme)
                VStack(alignment: .leading, spacing: 2) {
                    Text(headline).fontWeight(.semibold)
                    Text(explain).font(.ui(10)).foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if model.active {
                    Button("ให้หลับได้ตามปกติ") { model.stop() }.buttonStyle(.main)
                } else {
                    Text("ไม่ให้หลับ").foregroundStyle(.secondary)
                    ForEach([1.0, 2, 4], id: \.self) { hours in Button("\(Int(hours)) ชม.") { model.start(hours: hours) } }
                    Button("จนกว่าจะปิด") { model.start(hours: nil) }
                }
            }
            if !model.error.isEmpty { Text(model.error).foregroundStyle(.red) }
            Divider().opacity(0.5)
            HStack(spacing: 14) {
                if let battery = model.status.battery {
                    Label("\(battery)%" + (model.status.plugged ? " เสียบปลั๊กอยู่" : " ไม่ได้เสียบปลั๊ก"),
                          systemImage: model.status.plugged ? "battery.100.bolt" : "battery.50")
                        .foregroundStyle(!model.status.plugged && battery < 30 ? .orange : .secondary)
                }
                if model.status.total > 0 {
                    Button {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.settings.Storage") { NSWorkspace.shared.open(url) }
                    } label: {
                        Label("ที่ว่าง \(size(model.status.free)) จาก \(size(model.status.total))", systemImage: "internaldrive")
                            .foregroundStyle(model.status.free < 15_000_000_000 ? .orange : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help("เปิดหน้าพื้นที่จัดเก็บของเครื่อง")
                }
            }
            .font(.ui(10))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }

    private func size(_ bytes: Int64) -> String { "\(bytes / 1_000_000_000) GB" }

    private var headline: String {
        if model.active { return "เครื่องจะไม่หลับ \(model.left)" }
        if model.status.idleMinutes == 0 { return "เครื่องตั้งไว้ไม่ให้หลับเอง" }
        if !model.status.holders.isEmpty { return "ตอนนี้เครื่องยังไม่หลับเอง" }
        guard let minutes = model.status.idleMinutes else { return "กำลังดูสถานะเครื่อง…" }
        return "ไม่ได้ใช้ \(minutes) นาที เครื่องจะหลับ"
    }

    private var explain: String {
        if model.active { return "จอดับได้ งานยังรันต่อ แต่ถ้าพับฝาหรือแบตหมด เครื่องจะหยุด" }
        if model.status.idleMinutes == 0 { return "จอดับได้ งานยังรันต่อ แต่ถ้าพับฝาหรือแบตหมด เครื่องจะหยุด" }
        if !model.status.holders.isEmpty { return "เพราะ \(model.status.holders.prefix(3).joined(separator: ", ")) ทำงานอยู่ พอเลิกแล้วเครื่องอาจหลับ" }
        return "ถ้าจะปล่อยให้งานรันต่อ เลือกเวลาด้านล่างนี้"
    }
}
