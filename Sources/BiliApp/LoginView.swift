import AppKit
import BiliKit
import SwiftUI

/// 扫码登录：生成二维码 → 轮询状态。
@MainActor
final class LoginModel: ObservableObject {
    @Published var qrImage: NSImage?
    @Published var state: QRLoginState = .waiting
    @Published var errorMessage: String?
    @Published var isGenerating = true

    private var session: QRLoginSession?
    private var pollTask: Task<Void, Never>?

    func start() {
        pollTask?.cancel()
        isGenerating = true
        errorMessage = nil
        pollTask = Task {
            do {
                let session = try await BiliClient.shared.startQRLogin()
                self.session = session
                self.qrImage = Self.makeQRImage(from: session.url)
                self.isGenerating = false
                self.state = .waiting
                await self.pollLoop()
            } catch {
                self.isGenerating = false
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
    }

    private func pollLoop() async {
        guard let key = session?.qrcodeKey else { return }
        while !Task.isCancelled {
            do {
                let state = try await BiliClient.shared.pollQRLogin(key)
                self.state = state
                switch state {
                case .confirmed:
                    return
                case .expired:
                    return
                case .waiting, .scanned:
                    try await Task.sleep(nanoseconds: 2 * 1_000_000_000)
                }
            } catch {
                self.errorMessage = error.localizedDescription
                try? await Task.sleep(nanoseconds: 3 * 1_000_000_000)
            }
        }
    }

    /// CoreImage 生成二维码
    static func makeQRImage(from string: String) -> NSImage? {
        guard let data = string.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scale = max(1, 220 / output.extent.width)
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let rep = NSCIImageRep(ciImage: scaled)
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return image
    }
}

struct LoginView: View {
    @StateObject private var model = LoginModel()
    @EnvironmentObject private var appModel: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 20) {
            Text("扫码登录")
                .font(.title2.bold())

            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(.white)
                    .frame(width: 240, height: 240)
                if model.isGenerating {
                    ProgressView()
                } else if let qr = model.qrImage {
                    Image(nsImage: qr)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 220, height: 220)
                }
            }

            statusView

            HStack {
                Button("刷新二维码") { model.start() }
                Spacer()
                Button("先逛逛（游客）") { dismiss() }
                Spacer()
                Button("关闭") {
                    model.stop()
                    dismiss()
                }
            }
            .frame(width: 320)
        }
        .padding(32)
        .frame(width: 420)
        .onAppear { model.start() }
        .onDisappear { model.stop() }
        .onChange(of: model.state) { _, newState in
            if newState == .confirmed {
                appModel.updateSession()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    dismiss()
                }
            }
        }
    }

    @ViewBuilder
    private var statusView: some View {
        switch model.state {
        case .waiting:
            Label("请使用哔哩哔哩 App 扫描二维码", systemImage: "qrcode.viewfinder")
                .foregroundStyle(.secondary)
        case .scanned:
            Label("已扫码，请在手机上确认登录", systemImage: "checkmark.circle")
                .foregroundStyle(.green)
        case .confirmed:
            Label("登录成功", systemImage: "checkmark.seal.fill")
                .foregroundStyle(.green)
        case .expired:
            Label("二维码已过期，请刷新", systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
        }
        if let error = model.errorMessage {
            Text(error)
                .font(.caption)
                .foregroundStyle(.red)
        }
    }
}
