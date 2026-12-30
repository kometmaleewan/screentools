import AppKit
import SwiftUI

// ถอยหลังแล้วสั่งให้เครื่อง Mac พัก (sleep)
@MainActor
final class SleepTimer: ObservableObject {
    @Published var remaining = 0  // 0 = ไม่ได้ตั้งเวลา
    @Published var error = ""
    @AppStorage("sleepMinutes") var minutes = 30
    private var end = Date()
    private var ticker: Timer?
    private var warned = false
    var onWarning: () -> Void = {}
    var sleepNow: () throws -> Void = {
        _ = try Process.run(URL(fileURLWithPath: "/usr/bin/pmset"), arguments: ["sleepnow"])
    }

    init() {
        // ถ้าเครื่องพักไปก่อนด้วยเหตุอื่น ให้ยกเลิก ไม่งั้นพอปลุกเครื่องจะสั่งพักซ้ำทันที
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }
    }

    func start(_ minutes: Int) {
        History.log("ตั้งเวลาพักเครื่อง", "\(minutes) นาที")
        error = ""
        warned = minutes <= 1
        remaining = minutes * 60
        end = Date().addingTimeInterval(TimeInterval(remaining))
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func cancel() {
        History.log("ยกเลิกพักเครื่อง")
        stop()
    }

    private func stop() {
        ticker?.invalidate()
        remaining = 0
    }

    func tick() {
        guard remaining > 0 else { return }
        remaining = max(0, Int(end.timeIntervalSinceNow.rounded(.up)))
        if remaining == 0 {
            stop()
            History.log("พักเครื่อง")
            do { try sleepNow() } catch { self.error = "สั่งพักเครื่องไม่สำเร็จ: \(error.localizedDescription)" }
        } else if remaining <= 60 && !warned {
            warned = true
            NSSound(named: "Glass")?.play()
            speak("อีกหนึ่งนาทีเครื่องจะพัก", language: "th-TH", record: false)
            onWarning()
        }
    }
}

struct SleepView: View {
    @ObservedObject var timer: SleepTimer
    let awake: KeepAwake

    private var clock: String {
        let (h, m, s) = (timer.remaining / 3600, timer.remaining / 60 % 60, timer.remaining % 60)
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }

    var body: some View {
        AwakeCard(model: awake)
        VStack(spacing: 14) {
            if timer.remaining > 0 {
                Text("เครื่องจะพักในอีก").foregroundStyle(.secondary)
                Text(clock).font(.ui(64, weight: .light, design: .rounded).monospacedDigit())
                Button("ยกเลิก") { timer.cancel() }.buttonStyle(.main)
                Text("ปิดหน้าต่างได้ เวลายังเดินต่อ เหลือ 1 นาทีจะมีเสียงเตือน")
                    .font(.ui(10)).foregroundStyle(.secondary)
            } else {
                Text("ให้เครื่องพักในอีกกี่นาที").foregroundStyle(.secondary)
                HStack {
                    ForEach([15, 30, 45, 60], id: \.self) { value in
                        Button("\(value)") { timer.start(value) }
                    }
                }
                Stepper("กำหนดเอง \(timer.minutes) นาที", value: $timer.minutes, in: 1...240)
                Button("เริ่มนับถอยหลัง") { timer.start(timer.minutes) }.buttonStyle(.main)
            }
            if !timer.error.isEmpty { Text(timer.error).foregroundStyle(.red) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
