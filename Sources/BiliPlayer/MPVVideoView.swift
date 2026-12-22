import AppKit
import CLibmpv

/// AppKit owns the view. mpv never creates or manages a window.
public final class MPVVideoView: NSView {
    private let picture = CALayer()
    weak var mirror: MPVVideoView?

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        picture.frame = bounds
        picture.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        picture.contentsGravity = .resizeAspect
        picture.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        layer?.addSublayer(picture)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError() }

    private(set) var currentFrame: CGImage?
    var hasFrame: Bool { currentFrame != nil }

    func displayFrame(_ frame: CGImage?) {
        currentFrame = frame
        picture.contents = frame
        mirror?.displayFrame(frame)
    }
}

/// One serial queue owns the render context. The dispatch source coalesces
/// redraws. At most one completed frame is queued for the main thread.
final class MPVRenderer {
    private let api: BiliMPVFunctions
    private let queue = DispatchQueue(label: "BiliSwift.video", qos: .userInteractive)
    private let updates: DispatchSourceUserDataAdd
    private let present: @MainActor (CGImage?) -> Void
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private var context: OpaquePointer?
    private var width: Int32 = 0
    private var height: Int32 = 0
    private let frameLock = NSLock()
    private var latest: CGImage?
    private var deliveryScheduled = false

    init(api: BiliMPVFunctions, handle: OpaquePointer, present: @escaping @MainActor (CGImage?) -> Void) throws {
        self.api = api
        self.present = present
        updates = DispatchSource.makeUserDataAddSource(queue: queue)
        updates.activate()
        let rc = bili_create_renderer(api, handle, &context)
        guard rc >= 0, let context else { throw BiliPlayerError.initializeFailed(rc: rc) }
        updates.setEventHandler { [weak self] in self?.draw() }
        api.render_context_set_update_callback(context, { opaque in
            guard let opaque else { return }
            Unmanaged<MPVRenderer>.fromOpaque(opaque).takeUnretainedValue().updates.add(data: 1)
        }, Unmanaged.passUnretained(self).toOpaque())
    }

    func resize(width: Int64, height: Int64) {
        queue.async {
            guard width > 0, height > 0, width <= 8192, height <= 8192 else {
                self.width = 0
                self.height = 0
                self.enqueue(nil)
                return
            }
            self.width = Int32(width)
            self.height = Int32(height)
            self.draw(force: true)
        }
    }

    private func draw(force: Bool = false) {
        guard let context else { return }
        let changed = api.render_context_update(context) & UInt64(MPV_RENDER_UPDATE_FRAME.rawValue) != 0
        guard (changed || force), width > 0, height > 0 else { return }
        let stride = (Int(width) * 4 + 63) & ~63
        let bytes = stride * Int(height)
        let pixels = UnsafeMutableRawPointer.allocate(byteCount: bytes, alignment: 64)
        guard let provider = CGDataProvider(dataInfo: nil, data: pixels, size: bytes, releaseData: { _, data, _ in
            UnsafeMutableRawPointer(mutating: data).deallocate()
        }) else {
            pixels.deallocate()
            return
        }
        guard bili_render_frame(api, context, width, height, stride, pixels) >= 0 else { return }
        let format = CGBitmapInfo.byteOrder32Little.union(CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue))
        guard let image = CGImage(width: Int(width), height: Int(height), bitsPerComponent: 8,
            bitsPerPixel: 32, bytesPerRow: stride, space: colorSpace, bitmapInfo: format,
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return }
        enqueue(image)
    }

    private func enqueue(_ frame: CGImage?) {
        let schedule = frameLock.withLock {
            latest = frame
            if deliveryScheduled { return false }
            deliveryScheduled = true
            return true
        }
        guard schedule else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let image = self.frameLock.withLock {
                self.deliveryScheduled = false
                defer { self.latest = nil }
                return self.latest
            }
            self.present(image)
        }
    }

    func shutdown(then finish: @escaping () -> Void) {
        queue.async {
            if let context = self.context {
                self.api.render_context_set_update_callback(context, nil, nil)
                self.updates.cancel()
                self.api.render_context_free(context)
                self.context = nil
            }
            finish()
        }
    }
}
