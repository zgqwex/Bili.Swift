import Foundation

/// B 站风格文本格式化。
public enum TextFormat {

    /// 计数：<1 万原样；>=1 万显示 `X.X万`；>=1 亿显示 `X.X亿`。
    /// 小数直接截断到 1 位（12345678 → "1234.5万"）。
    public static func count(_ value: Int64) -> String {
        let n = abs(value)
        if n >= 100_000_000 {
            return truncate1(Double(value) / 100_000_000) + "亿"
        }
        if n >= 10_000 {
            return truncate1(Double(value) / 10_000) + "万"
        }
        return String(value)
    }

    /// 时长文本：`mm:ss` 或 `h:mm:ss`。
    public static func durationText(seconds: Int, raw: String = "") -> String {
        // 接口偶发直接给 "12:34" 文本
        if raw.contains(":") { return raw }
        let s = max(0, seconds)
        let h = s / 3600
        let m = (s % 3600) / 60
        let sec = s % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, sec)
        }
        return String(format: "%d:%02d", m, sec)
    }

    /// unix 秒 → "yyyy-MM-dd"
    public static func dateText(_ unix: Int64) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(unix)))
    }

    /// 相对时间："8小时前" / "昨天 18:00" / "3天前" / "2024-01-01"
    public static func relativeTime(_ ts: Int64) -> String {
        guard ts > 0 else { return "" }
        let date = Date(timeIntervalSince1970: TimeInterval(ts))
        let now = Date()
        let seconds = now.timeIntervalSince(date)
        if seconds < 3600 { return "刚刚" }
        if seconds < 86400 { return "\(Int(seconds / 3600))小时前" }
        let cal = Calendar.current
        if cal.isDateInYesterday(date) {
            let fmt = DateFormatter()
            fmt.dateFormat = "HH:mm"
            return "昨天 \(fmt.string(from: date))"
        }
        if seconds < 7 * 86400 { return "\(Int(seconds / 86400))天前" }
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt.string(from: date)
    }

    private static func truncate1(_ value: Double) -> String {
        let t = (value * 10).rounded(.down) / 10
        var text = String(format: "%.1f", t)
        // -0.0 的场景统一为 0.0
        if text == "-0.0" { text = "0.0" }
        return text
    }
}
