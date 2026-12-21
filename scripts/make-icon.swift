#!/usr/bin/env swift
import CoreGraphics
import Foundation
import ImageIO

// Convert upstream RGBA artwork into the ten macOS iconset representations.
// Keep the original aspect ratio and transparent outline, including the antenna.
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let source = root.appendingPathComponent("Artwork/BiliCopilot.png")
let output = root.appendingPathComponent("Sources/BiliApp/Resources/AppIcon.icns")
let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let iconset = directory.appendingPathComponent("AppIcon.iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: directory) }

guard let input = CGImageSourceCreateWithURL(source as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(input, 0, nil),
      let space = CGColorSpace(name: CGColorSpace.sRGB) else { fatalError("无法读取原始图标") }

for pt in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = pt * scale
        guard let context = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8,
            bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { fatalError("无法创建图标画布") }
        let side = CGFloat(px)
        let width = side * (pt <= 32 ? 0.94 : 0.86)
        let height = width * CGFloat(image.height) / CGFloat(image.width)
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: (side - width) / 2, y: (side - height) / 2, width: width, height: height))
        let suffix = scale == 2 ? "@2x" : ""
        let path = iconset.appendingPathComponent("icon_\(pt)x\(pt)\(suffix).png")
        guard let raster = context.makeImage(),
              let dest = CGImageDestinationCreateWithURL(path as CFURL, "public.png" as CFString, 1, nil)
        else { fatalError("无法导出图标") }
        CGImageDestinationAddImage(dest, raster, nil)
        guard CGImageDestinationFinalize(dest) else { fatalError("无法保存图标") }
    }
}
let result = directory.appendingPathComponent("AppIcon.icns")
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", iconset.path, "-o", result.path]
try tool.run()
tool.waitUntilExit()
guard tool.terminationStatus == 0 else { fatalError("iconutil 转换失败") }
try Data(contentsOf: result).write(to: output, options: .atomic)
print(output.path)
