import SwiftUI

extension Color {
    /// 跟随外观的动态颜色（浅色/深色双档）
    static func dynamic(light: UInt32, dark: UInt32, alpha: CGFloat = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: alpha
            )
        })
    }
}

/// Fluent 设计语言（亮/暗自适应，对齐 Bili.Copilot）
enum Theme {
    // 背景层次
    static let windowBackground = Color.dynamic(light: 0xF4F5F7, dark: 0x232325)
    static let cardBackground = Color.dynamic(light: 0xFFFFFF, dark: 0x303033)
    static let cardHover = Color.dynamic(light: 0xFAFAFD, dark: 0x303038)
    static let controlBackground = Color.dynamic(light: 0xE2E2EA, dark: 0x2A2A30)

    // 文字
    static let textPrimary = Color.dynamic(light: 0x1B1B1F, dark: 0xFFFFFF)
    static let textSecondary = Color.dynamic(light: 0x585865, dark: 0xB9B9C1)
    static let textTertiary = Color.dynamic(light: 0x696974, dark: 0xA9A9B0)

    // 强调
    static let accentPink = Color(red: 0.984, green: 0.447, blue: 0.6)       // #FB7299
    static let accentBlue = Color.dynamic(light: 0x0077AC, dark: 0x54C8FF)
    static let border = Color.dynamic(light: 0x000000, dark: 0xFFFFFF, alpha: 0.1)

    // 圆角
    static let radiusSmall: CGFloat = 6
    static let radiusMedium: CGFloat = 8
    static let radiusLarge: CGFloat = 12

    // 字体
    static func title(_ size: CGFloat = 15) -> Font { .system(size: size, weight: .semibold) }
    static func body(_ size: CGFloat = 13) -> Font { .system(size: size, weight: .regular) }
    static func caption(_ size: CGFloat = 11) -> Font { .system(size: size, weight: .regular) }
}

/// 外观模式
enum ThemeMode: String, CaseIterable, Identifiable {
    case system = "跟随系统"
    case light = "浅色"
    case dark = "深色"

    var id: String { rawValue }

    // Clear the app override for System. Windows, sheets and SwiftUI all
    // inherit the same live appearance, including subsequent macOS changes.
    var appearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

/// Navigation and toolbar chrome share one fallback. Video covers always stay opaque.
struct Chrome: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @AppStorage("BiliSwift.classicAppearance") private var classic = false
    var radius: CGFloat
    var selected: Bool
    var interactive: Bool

    @ViewBuilder func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if reduceTransparency {
            content.background(Theme.cardBackground, in: shape)
                .overlay(shape.strokeBorder(selected ? Theme.accentBlue : Theme.border, lineWidth: 1))
        } else {
            #if compiler(>=6.2)
            if #available(macOS 26, *), !classic {
                let glass = Glass.regular.tint(selected ? Theme.accentBlue.opacity(0.18) : nil)
                content.glassEffect(interactive ? glass.interactive() : glass, in: shape)
            } else {
                material(content, shape: shape)
            }
            #else
            material(content, shape: shape)
            #endif
        }
    }

    private func material(_ content: Content, shape: RoundedRectangle) -> some View {
        content.background(.regularMaterial, in: shape)
            .background(selected ? Theme.accentBlue.opacity(0.16) : Theme.cardBackground.opacity(0.65), in: shape)
            .overlay(shape.strokeBorder(Theme.border, lineWidth: 0.7))
    }
}

extension View {
    func chrome(_ radius: CGFloat = 16, selected: Bool = false, interactive: Bool = false) -> some View {
        modifier(Chrome(radius: radius, selected: selected, interactive: interactive))
    }
}
