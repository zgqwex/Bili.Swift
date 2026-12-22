import AppKit
import QuartzCore

/// 弹幕渲染视图：CATextLayer + 定时驱动，位置是播放时刻的纯函数（seek/暂停天然同步）。
public final class DanmakuView: NSView {

    /// 播放时刻来源（秒），由外部提供（PlayerSession.currentSeconds）
    public var clock: () -> Double = { 0 }

    /// 弹幕密度字号缩放（0.5 ~ 2.0）
    public var fontScale: CGFloat = 1.0 {
        didSet { if fontScale != oldValue { rebuildLayout() } }
    }

    /// 整体透明度（0 ~ 1）
    public var opacity: CGFloat = 1.0 {
        didSet { layer?.opacity = Float(opacity) }
    }

    public var style = DanmakuStyle() {
        didSet { if style != oldValue { rebuildLayout() } }
    }

    public var isEnabled: Bool = true {
        didSet { isHidden = !isEnabled }
    }

    private var items: [DanmakuItem] = []
    private var currentLayout: DanmakuLayout?
    private var layoutSize: CGSize = .zero
    private var activeLayers: [Int64: CATextLayer] = [:]
    private var layerPool: [CATextLayer] = []
    private var timer: Timer?
    private let maxActiveLayers = 400

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        commonInit()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    private func commonInit() {
        wantsLayer = true
        layer = CALayer()
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.opacity = Float(opacity)
    }

    deinit {
        timer?.invalidate()
    }

    // MARK: - 数据

    public func load(items: [DanmakuItem]) {
        self.items = items
        rebuildLayout()
    }

    /// Update a short rolling timeline without clearing the layers already on screen.
    public func appendLive(_ batch: [DanmakuItem]) {
        guard !batch.isEmpty else { return }
        items.append(contentsOf: batch)
        if items.count > 180 { items.removeFirst(items.count - 180) }
        rebuildLayout(preserveLayers: true)
    }

    private func rebuildLayout(preserveLayers: Bool = false) {
        layoutSize = bounds.size
        guard !items.isEmpty, bounds.width > 0, bounds.height > 0 else {
            currentLayout = nil
            removeAllActive()
            return
        }
        currentLayout = DanmakuLayoutEngine.build(
            items: items,
            viewWidth: bounds.width,
            viewHeight: bounds.height,
            fontScale: fontScale, style: style
        )
        if !preserveLayers { removeAllActive() }
    }

    public override func layout() {
        super.layout()
        if items.isEmpty || layoutSize == bounds.size { return }
        // 尺寸变化后轨道数会变，重排
        rebuildLayout()
    }

    // MARK: - 驱动

    public func start() {
        stop()
        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
        removeAllActive()
    }

    /// Placements are sorted by timestamp. A seek can jump directly into the visible interval.
    private func firstIndex(in placements: [DanmakuPlacement], at seconds: Double) -> Int {
        var lo = 0, hi = placements.count
        while lo < hi {
            let mid = (hi + lo) / 2
            if Double(placements[mid].item.timeMs) < seconds * 1000 { lo = mid + 1 }
            else { hi = mid }
        }
        return lo
    }

    private func tick() {
        guard isEnabled, let currentLayout, bounds.width > 0 else { return }
        let t = clock()
        let w = bounds.width
        let h = bounds.height
        let speed = w * style.speed / CGFloat(DanmakuLayoutEngine.baseTravelSeconds)

        // 可见区间：[t - maxTravel, t]
        var wanted: [DanmakuPlacement] = []

        if !currentLayout.moving.isEmpty {
            let lo = t - currentLayout.maxTravelSeconds
            var idx = firstIndex(in: currentLayout.moving, at: lo)
            while idx < currentLayout.moving.endIndex {
                let p = currentLayout.moving[idx]
                let t0 = Double(p.item.timeMs) / 1000
                if t0 > t { break }
                let travel = Double((w + p.textWidth) / speed)
                if t <= t0 + travel {
                    wanted.append(p)
                }
                idx += 1
            }
        }

        let start = firstIndex(in: currentLayout.fixed, at: t - DanmakuLayoutEngine.fixedHoldSeconds)
        for p in currentLayout.fixed[start...] {
            let t0 = Double(p.item.timeMs) / 1000
            if t0 > t { break }
            if t >= t0 + DanmakuLayoutEngine.fixedHoldSeconds { continue }
            wanted.append(p)
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        // 移除消失的
        let wantedIds = Set(wanted.map(\.id))
        for (id, layer) in activeLayers where !wantedIds.contains(id) {
            layer.removeFromSuperlayer()
            activeLayers[id] = nil
            if layerPool.count < maxActiveLayers {
                layerPool.append(layer)
            }
        }

        // 新增/更新位置
        for p in wanted {
            if activeLayers[p.id] == nil {
                // 超出上限时丢弃，优先保已有
                if activeLayers.count >= maxActiveLayers { continue }
                let textLayer = makeLayer(for: p)
                activeLayers[p.id] = textLayer
                layer?.addSublayer(textLayer)
            }
            guard let textLayer = activeLayers[p.id] else { continue }

            let t0 = Double(p.item.timeMs) / 1000
            let y: CGFloat
            let x: CGFloat
            switch p.item.mode {
            case .scroll:
                let center = w + p.textWidth / 2 - CGFloat(t - t0) * speed
                x = center
                y = h - (CGFloat(p.row) + 0.5) * currentLayout.rowHeight
            case .reverse:
                let center = -p.textWidth / 2 + CGFloat(t - t0) * speed
                x = center
                y = h - (CGFloat(p.row) + 0.5) * currentLayout.rowHeight
            case .top:
                x = w / 2
                y = h - (CGFloat(p.row) + 0.5) * currentLayout.rowHeight
            case .bottom:
                x = w / 2
                y = (CGFloat(p.row) + 0.5) * currentLayout.rowHeight
            case .none:
                continue
            }
            textLayer.position = CGPoint(x: x, y: y)
        }

        CATransaction.commit()
    }

    private func removeAllActive() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (_, layer) in activeLayers {
            layer.removeFromSuperlayer()
        }
        CATransaction.commit()
        activeLayers.removeAll()
    }

    // MARK: - 图层

    private func makeLayer(for p: DanmakuPlacement) -> CATextLayer {
        let textLayer = layerPool.popLast() ?? CATextLayer()
        let textColor = NSColor(
            red: CGFloat((p.item.color >> 16) & 0xFF) / 255,
            green: CGFloat((p.item.color >> 8) & 0xFF) / 255,
            blue: CGFloat(p.item.color & 0xFF) / 255,
            alpha: 1
        )
        var attrs: [NSAttributedString.Key: Any] = [
            .font: style.font(p.fontSize),
            .foregroundColor: textColor,
        ]
        if style.outline {
            attrs[.strokeWidth] = -2
            attrs[.strokeColor] = isDarkColor(p.item.color) ? NSColor.white : NSColor.black
        }
        textLayer.string = NSAttributedString(string: p.item.text, attributes: attrs)
        textLayer.alignmentMode = .center
        textLayer.isWrapped = false
        textLayer.truncationMode = .end
        textLayer.contentsScale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        textLayer.shadowColor = (isDarkColor(p.item.color) ? NSColor.white : NSColor.black).cgColor
        textLayer.shadowOpacity = 0.98
        textLayer.shadowOffset = CGSize(width: 0, height: -0.75)
        textLayer.shadowRadius = 1.3 * fontScale
        textLayer.shouldRasterize = true
        textLayer.rasterizationScale = textLayer.contentsScale
        textLayer.frame = CGRect(x: 0, y: 0, width: p.textWidth, height: p.fontSize * 1.4)
        textLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        return textLayer
    }

    private func isDarkColor(_ rgb: UInt32) -> Bool {
        let r = CGFloat((rgb >> 16) & 0xFF) / 255
        let g = CGFloat((rgb >> 8) & 0xFF) / 255
        let b = CGFloat(rgb & 0xFF) / 255
        return (0.299 * r + 0.587 * g + 0.114 * b) < 0.22
    }
}
