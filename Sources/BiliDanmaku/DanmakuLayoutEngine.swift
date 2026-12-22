import AppKit

/// 弹幕在视图坐标系里的排布结果
public struct DanmakuPlacement: Identifiable {
    public var id: Int64 { item.id }
    public let item: DanmakuItem
    /// 轨道行号（0 为最上）
    public let row: Int
    /// 渲染宽度（点）
    public let textWidth: CGFloat
    /// 渲染字号（点，已含用户缩放）
    public let fontSize: CGFloat

    public init(item: DanmakuItem, row: Int, textWidth: CGFloat, fontSize: CGFloat) {
        self.item = item
        self.row = row
        self.textWidth = textWidth
        self.fontSize = fontSize
    }
}

public struct DanmakuLayout {
    /// 滚动/逆向，按出现时刻升序
    public let moving: [DanmakuPlacement]
    /// 顶部/底部，按出现时刻升序
    public let fixed: [DanmakuPlacement]
    public let rowHeight: CGFloat
    public let movingRows: Int
    public let fixedRows: Int
    /// 最长滚动弹幕的过屏时长（秒），渲染时回看窗口用
    public let maxTravelSeconds: Double

    public init(moving: [DanmakuPlacement], fixed: [DanmakuPlacement],
                rowHeight: CGFloat, movingRows: Int, fixedRows: Int, maxTravelSeconds: Double) {
        self.moving = moving
        self.fixed = fixed
        self.rowHeight = rowHeight
        self.movingRows = movingRows
        self.fixedRows = fixedRows
        self.maxTravelSeconds = maxTravelSeconds
    }
}

public struct DanmakuStyle: Equatable, Sendable {
    public var scrolling, top, bottom, bold, outline: Bool
    public var fontName: String
    public var speed: CGFloat
    public init(scrolling: Bool = true, top: Bool = true, bottom: Bool = true, bold: Bool = true,
                outline: Bool = false, fontName: String = "", speed: CGFloat = 1) {
        self.scrolling = scrolling
        self.top = top
        self.bottom = bottom
        self.bold = bold
        self.outline = outline
        self.fontName = fontName
        self.speed = min(2, max(0.5, speed))
    }

    func font(_ size: CGFloat) -> NSFont {
        if !fontName.isEmpty, let font = NSFont(name: fontName, size: size) {
            if bold, let heavy = NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(.bold), size: size) { return heavy }
            return font
        }
        return .systemFont(ofSize: size, weight: bold ? .semibold : .regular)
    }
}

/// 轨道分配：滚动弹幕同轨不追尾（前一条尾部完全进入屏幕后才放下一条），
/// 顶/底弹幕各占独立轨道池、驻留 4 秒。
public enum DanmakuLayoutEngine {

    /// 滚动弹幕穿过整屏的基准时长（秒）
    static let baseTravelSeconds: Double = 9
    /// 顶部/底部驻留时长（秒）
    static let fixedHoldSeconds: Double = 4

    public static func build(
        items: [DanmakuItem],
        viewWidth: CGFloat,
        viewHeight: CGFloat,
        fontScale: CGFloat,
        style: DanmakuStyle = .init()
    ) -> DanmakuLayout {
        let width = max(1, viewWidth)
        let height = max(1, viewHeight)
        let rowHeight = ceil(34 * fontScale)
        let movingRows = max(1, Int(height / rowHeight))
        let fixedRows = max(1, movingRows / 3)
        let speed = width * style.speed / CGFloat(baseTravelSeconds) // 常速：同速不追尾

        var widthCache: [String: CGFloat] = [:]
        func measure(_ text: String, _ size: CGFloat) -> CGFloat {
            let key = "\(size)|" + text
            if let w = widthCache[key] { return w }
            let w = ceil((text as NSString).size(withAttributes: [
                .font: style.font(size),
            ]).width) + 6
            widthCache[key] = w
            return w
        }

        func renderSize(_ item: DanmakuItem) -> CGFloat {
            switch item.fontSize {
            case ..<20: return 16 * fontScale
            case 20..<30: return 20 * fontScale
            default: return 25 * fontScale
            }
        }

        let sorted = items.sorted { $0.timeMs < $1.timeMs }
        var moving: [DanmakuPlacement] = []
        var fixed: [DanmakuPlacement] = []
        // Reserve fixed intervals first. Rows can carry scrolling text at
        // other times, but never through a fixed comment or oncoming text.
        var reserved = [[Double]](repeating: [], count: movingRows)
        for item in sorted where (style.top && item.mode == .top) || (style.bottom && item.mode == .bottom) {
            let start = Double(item.timeMs) / 1000
            for row in 0..<fixedRows {
                let track = item.mode == .top ? row : movingRows - 1 - row
                if let last = reserved[track].last, last + fixedHoldSeconds > start { continue }
                reserved[track].append(start)
                let size = renderSize(item)
                let textWidth = min(measure(item.text, size), max(1, width - 16))
                fixed.append(DanmakuPlacement(item: item, row: row, textWidth: textWidth, fontSize: size))
                break
            }
        }

        var nextFixed = [Int](repeating: 0, count: movingRows)
        var entryFree = [Double](repeating: -.infinity, count: movingRows)
        var exitFree = entryFree
        var direction = [DanmakuItem.Mode?](repeating: nil, count: movingRows)
        var maxTravel = baseTravelSeconds
        for item in sorted where style.scrolling && (item.mode == .scroll || item.mode == .reverse) {
            let start = Double(item.timeMs) / 1000
            let size = renderSize(item)
            let textWidth = measure(item.text, size)
            let travel = Double((width + textWidth) / speed)
            for row in 0..<movingRows {
                guard start >= entryFree[row], direction[row] == item.mode || start >= exitFree[row] else { continue }
                let slots = reserved[row]
                while nextFixed[row] < slots.count && slots[nextFixed[row]] + fixedHoldSeconds <= start {
                    nextFixed[row] += 1
                }
                if nextFixed[row] < slots.count && slots[nextFixed[row]] < start + travel { continue }

                direction[row] = item.mode
                entryFree[row] = start + Double(textWidth / speed) + 0.15
                exitFree[row] = start + travel
                moving.append(DanmakuPlacement(item: item, row: row, textWidth: textWidth, fontSize: size))
                maxTravel = max(maxTravel, travel)
                break
            }
        }

        return DanmakuLayout(
            moving: moving,
            fixed: fixed,
            rowHeight: rowHeight,
            movingRows: movingRows,
            fixedRows: fixedRows,
            maxTravelSeconds: maxTravel
        )
    }
}
