import SwiftUI

/// 弹幕覆盖层（叠加在播放画面上）。
/// 透明命中：除弹幕外不拦截鼠标事件。
public struct DanmakuSurface: NSViewRepresentable {
    public let view: DanmakuView

    public init(view: DanmakuView) {
        self.view = view
    }

    public func makeNSView(context: Context) -> PassthroughView {
        let host = PassthroughView()
        host.addSubview(view)
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            view.topAnchor.constraint(equalTo: host.topAnchor),
            view.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
        return host
    }

    public func updateNSView(_ nsView: PassthroughView, context: Context) {}
}

/// 让鼠标事件穿透到下层（播放器控制栏等）
public final class PassthroughView: NSView {
    public override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}
