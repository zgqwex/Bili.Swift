import SwiftUI

extension Color {
    static func danmakuInk(_ rgb: Int) -> Color {
        Color(.sRGB, red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255,
              blue: Double(rgb & 255) / 255, opacity: 1)
    }
}

struct DanmakuFormatPanel: View {
    @Binding var mode: Int
    @Binding var size: Int
    @Binding var color: Int
    let draft: String
    @Environment(\.dismiss) private var dismiss
    @State private var hex = ""

    private static let palette = [
        0xFE0302, 0xFF7204, 0xFFAA02, 0xFFD302, 0xFFFF00, 0xA0EE00, 0x00CD00,
        0x019899, 0x4266BE, 0x89D5FF, 0xCC0273, 0x222222, 0x9B9B9B, 0xFFFFFF
    ]

    private var darkInk: Bool {
        let r = Double(color >> 16 & 255), g = Double(color >> 8 & 255), b = Double(color & 255)
        return 0.299 * r + 0.587 * g + 0.114 * b < 124
    }

    private var parsed: Int? {
        let digits = hex.hasPrefix("#") ? hex.dropFirst() : hex[...]
        guard digits.count == 6, digits.allSatisfy(\.isHexDigit) else { return nil }
        return Int(digits, radix: 16)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("弹幕样式").font(Theme.title(14))
                Spacer()
                Button("完成") { dismiss() }.foregroundStyle(.cyan).disabled(parsed == nil)
            }
            Text(draft.isEmpty ? "弹幕预览" : draft).lineLimit(1)
                .font(.system(size: size == 18 ? 13 : 18, weight: .medium))
                .foregroundStyle(Color.danmakuInk(color))
                .shadow(color: darkInk ? .white : .black, radius: 1)
                .padding(.horizontal, 8).frame(maxWidth: .infinity).frame(height: 36)
                .background(Color(white: darkInk ? 0.92 : 0.08), in: RoundedRectangle(cornerRadius: 8))
            HStack(spacing: 6) {
                Text("字号").foregroundStyle(.white.opacity(0.78))
                option("小", value: 18, selection: $size)
                option("标准", value: 25, selection: $size)
            }
            HStack(spacing: 6) {
                Text("位置").foregroundStyle(.white.opacity(0.78))
                option("滚动", value: 1, selection: $mode, icon: "arrow.left")
                option("顶部", value: 5, selection: $mode, icon: "arrow.up.to.line")
                option("底部", value: 4, selection: $mode, icon: "arrow.down.to.line")
            }
            HStack {
                Text("颜色").foregroundStyle(.white.opacity(0.78))
                Spacer()
                if parsed == nil { Text("请输入 6 位色值").font(.caption).foregroundStyle(.orange) }
                TextField("#FFFFFF", text: $hex)
                    .font(.system(.body, design: .monospaced)).frame(width: 80)
                    .accessibilityLabel("十六进制颜色")
                    .onChange(of: hex) { if let parsed { color = parsed } }
                    .onSubmit { if parsed != nil { dismiss() } }
                swatch(color)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 8) {
                ForEach(Self.palette, id: \.self) { rgb in
                    Button {
                        color = rgb
                        hex = String(format: "#%06X", rgb)
                    } label: {
                        swatch(rgb)
                            .overlay {
                                if color == rgb {
                                    RoundedRectangle(cornerRadius: 7).inset(by: -2).stroke(.cyan, lineWidth: 2)
                                }
                            }
                    }
                    .accessibilityLabel(String(format: "颜色 #%06X", rgb))
                    .accessibilityAddTraits(color == rgb ? .isSelected : [])
                }
            }
        }
        .onAppear { hex = String(format: "#%06X", color) }
        .buttonStyle(.plain).font(Theme.body(12)).foregroundStyle(.white)
        .frame(width: 244).padding(16).background(Color(white: 0.12))
        .environment(\.colorScheme, .dark)
    }

    private func swatch(_ value: Int) -> some View {
        RoundedRectangle(cornerRadius: 5).fill(Color.danmakuInk(value))
            .frame(width: 26, height: 22)
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.white.opacity(0.32)))
    }

    private func option(_ title: String, value: Int, selection: Binding<Int>, icon: String? = nil) -> some View {
        let active = selection.wrappedValue == value
        return Button { selection.wrappedValue = value } label: {
            HStack(spacing: 4) {
                if let icon { Image(systemName: icon).font(.caption) }
                Text(title)
            }
            .foregroundStyle(active ? Color.black : .white)
            .frame(maxWidth: .infinity).frame(height: 28)
            .background(active ? Color.cyan : .white.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }.accessibilityAddTraits(active ? .isSelected : [])
    }
}
