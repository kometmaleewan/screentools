import AppKit
import SwiftUI

// หน้าตาที่ผู้ใช้ปรับเองได้: ขนาดตัวอักษร สี และความโปร่งใส

enum Look {
    static let scaleKey = "uiScale", accentKey = "uiAccent", clearKey = "uiClear"
    static let normalClear = 0.5  // ค่ากลาง = หน้าตาเดิมของแอป
    static let sizes: [(Double, String)] = [(0.9, "เล็ก"), (1.0, "ปกติ"), (1.15, "ใหญ่"), (1.3, "ใหญ่มาก")]

    static var scale: CGFloat {
        let saved = UserDefaults.standard.double(forKey: scaleKey)
        return saved > 0 ? min(max(saved, 0.8), 1.5) : 1
    }
    static var accent: Accent { Accent(rawValue: UserDefaults.standard.string(forKey: accentKey) ?? "") ?? .sky }
}

extension Font {
    // ใช้แทน .system(size:) ทุกที่ในหน้าต่าง ขนาดจะตามที่ตั้งไว้
    static func ui(_ size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        .system(size: size * Look.scale, weight: weight, design: design)
    }
}

// แต่ละสีมีสองโทน: อ่อนสำหรับโหมดมืด เข้มสำหรับโหมดสว่าง ตัวหนังสือบนปุ่มจึงอ่านออกเสมอ
enum Accent: String, CaseIterable, Identifiable {
    case sky, mint, lime, amber, coral, pink, violet, gray
    var id: String { rawValue }

    var name: String {
        switch self {
        case .sky: "ฟ้า"
        case .mint: "เขียวมินต์"
        case .lime: "เขียว"
        case .amber: "เหลืองทอง"
        case .coral: "ส้ม"
        case .pink: "ชมพู"
        case .violet: "ม่วง"
        case .gray: "เทา"
        }
    }

    private var tones: (dark: UInt32, light: UInt32) {
        switch self {
        case .sky: (0x94CCFF, 0x1A66C2)
        case .mint: (0x86E3CE, 0x0B7265)
        case .lime: (0xAEE08C, 0x3A7219)
        case .amber: (0xFFD479, 0x8A5A00)
        case .coral: (0xFFB08F, 0xB0431C)
        case .pink: (0xFFADD0, 0xB02A6B)
        case .violet: (0xC9B6FF, 0x6A44C4)
        case .gray: (0xD3D9E2, 0x4B5563)
        }
    }

    var color: Color {
        func make(_ hex: UInt32) -> NSColor {
            NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        return adaptive(dark: make(tones.dark), light: make(tones.light))
    }
}

// เปลี่ยนขนาดหรือสีแล้ววาดข้างในใหม่ทั้งหมด (ข้อมูลอยู่ใน Store จึงไม่หาย)
struct Themed<Content: View>: View {
    @AppStorage(Look.scaleKey) private var scale = 1.0
    @AppStorage(Look.accentKey) private var accent = Accent.sky.rawValue
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .font(.ui(13))
            .tint(theme)
            .id("\(scale) \(accent)")
    }
}

struct LookPanel: View {
    @AppStorage(Look.scaleKey) private var scale = 1.0
    @AppStorage(Look.accentKey) private var accent = Accent.sky.rawValue
    @AppStorage(Look.clearKey) private var clear = Look.normalClear

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("ขนาดตัวอักษร").font(.system(size: 13, weight: .semibold))
                GlassPicker($scale, Look.sizes)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("สี").font(.system(size: 13, weight: .semibold))
                HStack(spacing: 10) {
                    ForEach(Accent.allCases) { item in
                        Button { accent = item.rawValue } label: {
                            Circle().fill(item.color).frame(width: 22, height: 22)
                                .overlay { if item.rawValue == accent { Circle().strokeBorder(.primary, lineWidth: 2).padding(-4) } }
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help(item.name)
                        .accessibilityLabel(item.name)
                        .accessibilityAddTraits(item.rawValue == accent ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 4)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("ความโปร่งใส").font(.system(size: 13, weight: .semibold))
                HStack {
                    Text("ทึบ").foregroundStyle(.secondary)
                    Slider(value: $clear, in: 0...1).accessibilityLabel("ความโปร่งใส")
                    Text("ใส").foregroundStyle(.secondary)
                }
                .font(.system(size: 11))
            }
            Button("กลับเป็นค่าเดิม") {
                scale = 1
                accent = Accent.sky.rawValue
                clear = Look.normalClear
            }
            .disabled(scale == 1 && accent == Accent.sky.rawValue && clear == Look.normalClear)
        }
        .tint(theme)
        .padding(16)
        .frame(width: 300)
    }
}

struct LookButton: View {
    @State private var open = false

    var body: some View {
        Button { open.toggle() } label: {
            Image(systemName: "textformat.size").font(.system(size: 12)).foregroundStyle(.secondary)
                .frame(width: 26, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("ขนาดตัวอักษร สี และความโปร่งใส")
        .accessibilityLabel("ตั้งค่าหน้าตา")
        .popover(isPresented: $open, arrowEdge: .bottom) { LookPanel() }
    }
}
