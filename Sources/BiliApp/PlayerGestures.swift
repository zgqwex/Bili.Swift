import SwiftUI

/// Only consume vertical wheel events inside the video, never a sidebar or a popover.
struct PlayerGestures: NSViewRepresentable {
    let model: DetailModel
    @Binding var accelerating: Bool
    @Binding var heldForSpeed: Bool
    let disabled: Bool
    let controlsHeight: CGFloat

    func makeNSView(context: Context) -> Monitor {
        let monitor = Monitor()
        monitor.configure(self)
        return monitor
    }
    func updateNSView(_ nsView: Monitor, context: Context) { nsView.update(self) }
    static func dismantleNSView(_ view: Monitor, coordinator: ()) { view.stop() }

    final class Monitor: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { restore() }
        }
        private var token: Any?
        private var savedSpeed: Double?
        private var hold: Task<Void, Never>?
        private var owner: PlayerGestures?
        private var wheel = 0.0
        private var lastEvent = 0.0
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func configure(_ owner: PlayerGestures) {
            self.owner = owner
            token = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .leftMouseDown, .leftMouseUp, .leftMouseDragged]) { [weak self] event in
                self?.handle(event) == true ? nil : event
            }
        }

        func update(_ owner: PlayerGestures) {
            self.owner = owner
            if owner.disabled { restore() }
        }

        func stop() {
            if let token { NSEvent.removeMonitor(token) }
            token = nil
            restore()
            owner = nil
        }

        private func restore() {
            hold?.cancel()
            hold = nil
            if let savedSpeed {
                owner?.model.setRate(savedSpeed)
                owner?.accelerating = false
                self.savedSpeed = nil
            }
        }

        private func handle(_ event: NSEvent) -> Bool {
            if event.type == .leftMouseUp { restore(); return false }
            // A SwiftUI tap may be delivered after mouse-up has restored the speed.
            if event.type == .leftMouseDown { owner?.heldForSpeed = false }
            guard let owner, let window, window === event.window, window.attachedSheet == nil, !owner.disabled, !isHiddenOrHasHiddenAncestor,
                  !owner.model.loadingStream, owner.model.player.engine.isFileLoaded else { return false }
            let location = self.convert(event.locationInWindow, from: nil)
            guard bounds.contains(location) else {
                if event.type == .leftMouseDragged { restore() }
                return false
            }
            if event.type == .leftMouseDown {
                guard event.clickCount == 1, location.y > owner.controlsHeight, location.y < bounds.height - 50,
                      !owner.model.player.engine.isPaused else { return false }
                restore()
                hold = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(420))
                    guard !Task.isCancelled, let self, NSEvent.pressedMouseButtons & 1 != 0 else { return }
                    savedSpeed = owner.model.speed
                    owner.model.setRate(max(2, min(3, owner.model.speed * 2)))
                    owner.heldForSpeed = true
                    owner.accelerating = true
                }
                return false
            }
            guard event.type == .scrollWheel, abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) else { return false }
            if !event.momentumPhase.isEmpty { return true }
            let precise = event.hasPreciseScrollingDeltas
            if event.timestamp - lastEvent > 0.25 { wheel = 0 }
            lastEvent = event.timestamp
            wheel += event.scrollingDeltaY * (event.isDirectionInvertedFromDevice ? -1 : 1)
            guard abs(wheel) >= (precise ? 14 : 0.1) else { return true }
            let up = wheel > 0
            wheel = 0
            if event.modifierFlags.contains(.control) || event.modifierFlags.contains(.command) {
                let rates = Preferences.rates.sorted()
                let speed = owner.model.speed
                if let next = up ? rates.first(where: { $0 > speed }) : rates.last(where: { $0 < speed }) {
                    owner.model.setRate(next)
                }
            } else {
                owner.model.stepVolume(up: up, boost: false)
            }
            return true
        }
    }
}
