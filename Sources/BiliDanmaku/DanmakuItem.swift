import Foundation

/// 单条弹幕（来自 DmSegMobileReply.DanmakuElem）
public struct DanmakuItem: Identifiable, Hashable, Sendable {

    public enum Mode: Int, Sendable {
        /// 1-3 滚动（右→左）
        case scroll = 1
        /// 4 底部
        case bottom = 4
        /// 5 顶部
        case top = 5
        /// 6 逆向（左→右）
        case reverse = 6
    }

    public let id: Int64
    /// 出现时刻（毫秒，视频时间轴）
    public let timeMs: Int
    public let text: String
    /// 0xRRGGBB
    public let color: UInt32
    /// 弹幕模式；nil 表示不支持（高级/代码弹幕等）
    public let mode: Mode?
    /// 原始字号（18/25/36）
    public let fontSize: Int

    public init(id: Int64, timeMs: Int, text: String, color: UInt32, mode: Mode?, fontSize: Int) {
        self.id = id
        self.timeMs = timeMs
        self.text = text
        self.color = color
        self.mode = mode
        self.fontSize = fontSize
    }
}

/// DmSegMobileReply 的极简 protobuf 解码器（只取 elems → DanmakuElem 的用到字段）。
/// 线格式参考：reference/bili-kernel/.../dm/v1.proto
public enum DanmakuDecoder {

    public static func decode(_ data: Data) -> [DanmakuItem] {
        let bytes = [UInt8](data)
        var items: [DanmakuItem] = []
        items.reserveCapacity(256)
        var cursor = 0

        // DmSegMobileReply.elems = field 1, wire type 2（length-delimited）
        while cursor < bytes.count {
            guard let (field, wire, next) = readKey(bytes, from: cursor) else { break }
            cursor = next
            if field == 1 && wire == 2 {
                guard let (len, bodyStart) = readVarint(bytes, from: cursor) else { break }
                let bodyEnd = bodyStart + Int(len)
                guard bodyEnd <= bytes.count else { break }
                if let item = decodeElem(bytes[bodyStart..<bodyEnd]) {
                    items.append(item)
                }
                cursor = bodyEnd
            } else {
                cursor = skipValue(bytes, from: cursor, wire: wire) ?? bytes.count
            }
        }
        return items
    }

    // MARK: - DanmakuElem

    private static func decodeElem(_ slice: ArraySlice<UInt8>) -> DanmakuItem? {
        let bytes = Array(slice)
        var cursor = 0
        var id: Int64 = 0
        var progress: Int = 0
        var modeRaw = 1
        var fontSize = 25
        var color: UInt32 = 0xFFFFFF
        var content = ""

        while cursor < bytes.count {
            guard let (field, wire, next) = readKey(bytes, from: cursor) else { break }
            cursor = next
            switch (field, wire) {
            case (1, 0): id = Int64(readVarint(bytes, from: cursor)?.0 ?? 0); cursor = skipValue(bytes, from: cursor, wire: wire) ?? bytes.count
            case (2, 0): progress = Int(readVarint(bytes, from: cursor)?.0 ?? 0); cursor = skipValue(bytes, from: cursor, wire: wire) ?? bytes.count
            case (3, 0): modeRaw = Int(readVarint(bytes, from: cursor)?.0 ?? 1); cursor = skipValue(bytes, from: cursor, wire: wire) ?? bytes.count
            case (4, 0): fontSize = Int(readVarint(bytes, from: cursor)?.0 ?? 25); cursor = skipValue(bytes, from: cursor, wire: wire) ?? bytes.count
            case (5, 0): color = UInt32(readVarint(bytes, from: cursor)?.0 ?? 0xFFFFFF); cursor = skipValue(bytes, from: cursor, wire: wire) ?? bytes.count
            case (7, 2):
                if let (len, start) = readVarint(bytes, from: cursor) {
                    let end = start + Int(len)
                    if end <= bytes.count {
                        content = String(decoding: bytes[start..<end], as: UTF8.self)
                        cursor = end
                        continue
                    }
                }
                cursor = bytes.count
            default:
                cursor = skipValue(bytes, from: cursor, wire: wire) ?? bytes.count
            }
        }

        guard !content.isEmpty else { return nil }
        let mode: DanmakuItem.Mode?
        switch modeRaw {
        case 1, 2, 3: mode = .scroll
        case 4: mode = .bottom
        case 5: mode = .top
        case 6: mode = .reverse
        default: mode = nil
        }
        guard mode != nil else { return nil }
        return DanmakuItem(
            id: id,
            timeMs: max(0, progress),
            text: content,
            color: color,
            mode: mode,
            fontSize: fontSize > 0 ? fontSize : 25
        )
    }

    // MARK: - 线格式原语

    /// 读取 key：返回 (fieldNumber, wireType, 下一游标)
    private static func readKey(_ bytes: [UInt8], from i: Int) -> (Int, UInt64, Int)? {
        guard let (key, next) = readVarint(bytes, from: i) else { return nil }
        return (Int(key >> 3), key & 0x7, next)
    }

    /// 读取 varint：返回 (值, 下一游标)
    private static func readVarint(_ bytes: [UInt8], from i: Int) -> (UInt64, Int)? {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        var idx = i
        while idx < bytes.count {
            let b = bytes[idx]
            idx += 1
            result |= UInt64(b & 0x7F) << shift
            if b & 0x80 == 0 { return (result, idx) }
            shift += 7
            if shift >= 64 { return nil }
        }
        return nil
    }

    /// 跳过一个字段值，返回下一游标；无法识别时返回 nil
    private static func skipValue(_ bytes: [UInt8], from i: Int, wire: UInt64) -> Int? {
        switch wire {
        case 0:
            return readVarint(bytes, from: i)?.1
        case 1:
            return i + 8 <= bytes.count ? i + 8 : nil
        case 2:
            guard let (len, start) = readVarint(bytes, from: i) else { return nil }
            let end = start + Int(len)
            return end <= bytes.count ? end : nil
        case 5:
            return i + 4 <= bytes.count ? i + 4 : nil
        default:
            return nil
        }
    }
}
