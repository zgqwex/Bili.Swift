// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "BiliSwift",
    platforms: [.macOS(.v14)],
    targets: [
        // MARK: B 站 API 层（登录、WBI 签名、内容接口）
        .target(
            name: "BiliKit",
            dependencies: []
        ),

        // MARK: libmpv C 桥接（vendor/mpv-core.xcframework 提供动态库与头文件）
        .target(
            name: "CLibmpv",
            path: "Sources/CLibmpv"
        ),

        // MARK: 播放器（mpv 封装 + 渲染视图）
        .target(
            name: "BiliPlayer",
            dependencies: ["CLibmpv"]
        ),

        // MARK: 弹幕引擎（解码 + 布局 + 渲染）
        .target(name: "BiliDanmaku"),

        // MARK: macOS 应用
        .executableTarget(
            name: "BiliApp",
            dependencies: ["BiliKit", "BiliPlayer", "BiliDanmaku"],
            resources: [.process("Resources")]
        ),

        // MARK: BiliKit 测试（打真实 B 站接口）
        .testTarget(name: "BiliKitTests", dependencies: ["BiliKit", "BiliPlayer", "BiliDanmaku"]),
    ]
)
