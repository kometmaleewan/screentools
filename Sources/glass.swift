import AppKit
import SwiftUI

// หน้าตาแบบกระจกใสที่ทุกหน้าต่างใช้ร่วมกัน แก้สีหรือความใสที่ไฟล์นี้ที่เดียว

func adaptive(dark: NSColor, light: NSColor) -> Color {
    Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light })
}

// สีหลักของแอป ไม่ใช้สีเน้นของเครื่อง เพราะบางสี (เช่นเหลือง) อ่านตัวหนังสือสีขาวไม่ออก
var theme: Color { Look.accent.color }
private let onTheme = adaptive(dark: NSColor(srgbRed: 0.03, green: 0.13, blue: 0.23, alpha: 1), light: .white)
private let edgeTop = adaptive(dark: NSColor(white: 1, alpha: 0.26), light: NSColor(white: 1, alpha: 0.9))
private let edgeBottom = adaptive(dark: NSColor(white: 1, alpha: 0.07), light: NSColor(white: 0, alpha: 0.10))
private let fill = adaptive(dark: NSColor(white: 1, alpha: 0.075), light: NSColor(white: 1, alpha: 0.50))
// ชั้นบาง ๆ ทับกระจก ให้อ่านออกแม้ข้างหลังรก
private let veil = adaptive(dark: NSColor(srgbRed: 0.05, green: 0.07, blue: 0.11, alpha: 1),
                            light: NSColor(srgbRed: 0.95, green: 0.97, blue: 1, alpha: 1))

private struct Blur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active  // ไม่ให้หม่นลงตอนไปใช้แอปอื่น
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

// พื้นกระจก ปรับจากทึบถึงใสได้ ค่ากลางคือหน้าตาเดิม ใสสุดยังเหลือชั้นบาง ๆ ให้อ่านตัวหนังสือออก
private struct GlassBack: View {
    @AppStorage(Look.clearKey) private var clear = Look.normalClear
    @AppStorage(Look.accentKey) private var accent = Accent.sky.rawValue
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let middle = scheme == .dark ? 0.55 : 0.45
        let more = max(0, clear - 0.5) * 2, less = max(0, 0.5 - clear) * 2
        ZStack {
            Blur().opacity(1 - 0.75 * more)
            veil.opacity(middle + (1 - middle) * less - (middle - 0.3) * more)
            RadialGradient(colors: [theme.opacity(0.16), .clear], center: .topLeading, startRadius: 0, endRadius: 520)
        }
    }
}

private var edge: LinearGradient {
    LinearGradient(colors: [edgeTop, edgeBottom], startPoint: .top, endPoint: .bottom)
}

extension View {
    // พื้นหลังของทั้งหน้าต่าง รวมใต้แถบชื่อ
    func glassWindow() -> some View {
        background { GlassBack().ignoresSafeArea() }
        .tint(theme)
        .buttonStyle(GlassButton())
    }

    // แผ่นกระจกที่วางเนื้อหา
    func glassCard(_ tint: Color? = nil, radius: CGFloat = 12) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(tint ?? fill, in: shape)
            .clipShape(shape)
            .overlay(shape.strokeBorder(edge, lineWidth: 0.75).allowsHitTesting(false))
    }

    // แถวล่างสุดของรายการไม่ให้ขาดหายห้วน ๆ
    func glassList() -> some View {
        scrollContentBackground(.hidden).glassCard()
    }
}

// ปุ่มทั่วไป
struct GlassButton: ButtonStyle {
    var color: Color?  // ใส่สีเมื่อเป็นปุ่มหลักของหน้านั้น
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, color: color) }

    private struct Face: View {
        let configuration: Configuration
        let color: Color?
        @Environment(\.isEnabled) private var enabled
        @Environment(\.controlSize) private var size
        @State private var hovering = false

        var body: some View {
            let shape = Capsule()
            configuration.label
                .font(.ui(13, weight: color == nil ? .regular : .semibold))
                .lineLimit(1)
                .foregroundStyle(color == nil ? Color.primary : color == .red ? .white : onTheme)
                .padding(.horizontal, 13)
                .frame(minHeight: size == .large ? 34 : 28)
                .background((color ?? .primary).opacity(color == nil ? (hovering ? 0.17 : 0.09) : (hovering ? 1 : 0.88)), in: shape)
                .overlay(shape.strokeBorder(edge, lineWidth: 0.75))
                .contentShape(shape)
                .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
                .onHover { hovering = $0 }
                .animation(.easeOut(duration: 0.12), value: hovering)
        }
    }
}

extension ButtonStyle where Self == GlassButton {
    static var main: GlassButton { GlassButton(color: theme) }
    static var stop: GlassButton { GlassButton(color: .red) }
}

struct SpeakButton: View {
    var title = "ฟังเสียง"
    let action: () -> Void
    var body: some View {
        Button(action: action) { Image(systemName: "speaker.wave.2.fill").font(.ui(11)) }
            .help(title)
            .accessibilityLabel(title)
    }
}

// ตัวเลือกแบบเม็ดแก้ว: ตัวที่เลือกอยู่สว่างขึ้นและเลื่อนตามกัน
struct GlassPicker<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(value: Value, title: String, symbol: String?)]
    @Namespace private var space
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ selection: Binding<Value>, _ options: [(Value, String)]) {
        _selection = selection
        self.options = options.map { ($0.0, $0.1, nil) }
    }

    init(_ selection: Binding<Value>, icons options: [(Value, String, String)]) {
        _selection = selection
        self.options = options.map { ($0.0, $0.1, $0.2) }
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { option in
                let on = option.value == selection
                Button { selection = option.value } label: {
                    VStack(spacing: 4) {
                        if let symbol = option.symbol {
                            Image(systemName: symbol).font(.ui(14, weight: .medium)).frame(height: 16)
                        }
                        Text(option.title).font(.ui(11.5, weight: on ? .semibold : .regular))
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(on ? AnyShapeStyle(theme) : AnyShapeStyle(.secondary))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, option.symbol == nil ? 5 : 7)
                    .background {
                        if on {
                            let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
                            shape.fill(theme.opacity(0.17))
                                .overlay(shape.strokeBorder(edge, lineWidth: 0.75))
                                .matchedGeometryEffect(id: "on", in: space)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .glassCard()
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: selection)
    }
}

// วงนับเวลา
struct TimeRing: View {
    let text: String
    let caption: String
    let progress: Double

    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.09), lineWidth: 7)
            Circle().trim(from: 0, to: progress)
                .stroke(theme, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text(caption).foregroundStyle(.secondary)
                Text(text).font(.ui(50, weight: .light, design: .rounded).monospacedDigit())
            }
        }
        .frame(width: 204, height: 204)
    }
}
