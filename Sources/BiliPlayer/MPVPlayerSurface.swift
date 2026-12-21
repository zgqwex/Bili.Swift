import SwiftUI

/// 把 NSView 嵌进 SwiftUI 层级。
public struct MPVPlayerSurface: NSViewRepresentable {
    public let session: PlayerSession

    public init(session: PlayerSession) {
        self.session = session
    }

    public func makeNSView(context: Context) -> NSView {
        session.videoView
    }

    public func updateNSView(_ nsView: NSView, context: Context) {}
}
