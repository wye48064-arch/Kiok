import Foundation
import Compression

/// 解析 Keiyoushi / Mihon 扩展仓库索引（index.pb / index.json）
///
/// 只读取目录元数据（扩展名称、包名、版本、图标、站点列表），
/// 不会下载或执行扩展 APK 代码。
enum KeiyoushiIndexParser {

    static func parse(data: Data, url: String) throws -> ExtensionRepo {
        var raw = data
        let bytes = [UInt8](raw)
        if bytes.count >= 2, bytes[0] == 0x1f, bytes[1] == 0x8b {
            raw = try gunzip(Data(bytes))
        }
        let rawBytes = [UInt8](raw)
        if let first = rawBytes.first(where: { !isWhitespace($0) }),
           first == UInt8(ascii: "{") || first == UInt8(ascii: "[") {
            return try parseJSON(raw, url: url)
        }
        return try parseProtobuf(raw, url: url)
    }

    // MARK: - JSON（index.json / 旧版 index.min.json）

    private static func parseJSON(_ data: Data, url: String) throws -> ExtensionRepo {
        guard let object = try? JSONSerialization.jsonObject(with: data) else {
            throw SourceError.parse("索引解析失败：JSON 格式无效")
        }
        let root: [String: Any]
        if let dict = object as? [String: Any] {
            root = dict
        } else if let array = object as? [[String: Any]] {
            root = ["extensionList": ["extensions": array]]
        } else {
            throw SourceError.parse("索引解析失败：无法识别的 JSON 结构")
        }

        let name = (root["name"] as? String) ?? hostName(url)
        let icon = root["iconUrl"] as? String
        var rawExtensions: [[String: Any]] = []
        if let list = root["extensionList"] as? [String: Any],
           let arr = list["extensions"] as? [[String: Any]] {
            rawExtensions = arr
        } else if let arr = root["extensions"] as? [[String: Any]] {
            rawExtensions = arr
        } else if let arr = root["extensionList"] as? [[String: Any]] {
            rawExtensions = arr
        }

        let extensions = rawExtensions.compactMap { parseJSONExtension($0) }
        guard !extensions.isEmpty else {
            throw SourceError.parse("索引里没有找到任何扩展")
        }
        return ExtensionRepo(url: url, name: name, iconURL: icon, extensions: extensions, updatedAt: Date())
    }

    private static func parseJSONExtension(_ dict: [String: Any]) -> RepoExtension? {
        let pkg = (dict["packageName"] as? String) ?? (dict["pkg"] as? String) ?? ""
        guard !pkg.isEmpty else { return nil }
        let name = (dict["name"] as? String) ?? pkg
        let resources = dict["resources"] as? [String: Any] ?? [:]
        let apk = resources["apkUrl"] as? String
        let icon = resources["iconUrl"] as? String
        let jar = resources["jarUrl"] as? String

        let version = (dict["versionName"] as? String) ?? "1.0"
        let code: Int
        if let n = dict["versionCode"] as? Int {
            code = n
        } else if let s = dict["versionCode"] as? String {
            code = Int(s) ?? 0
        } else {
            code = 0
        }

        let warning = (dict["contentWarning"] as? String) ?? ""
        let rating: ContentRating
        if warning.contains("NSFW") {
            rating = .nsfw
        } else if warning.contains("MIXED") {
            rating = .mixed
        } else {
            rating = .safe
        }

        var sources: [RepoSource] = []
        for item in (dict["sources"] as? [[String: Any]] ?? []) {
            let id: String
            if let s = item["id"] as? String {
                id = s
            } else if let n = item["id"] as? NSNumber {
                id = n.stringValue
            } else {
                id = ""
            }
            let source = RepoSource(
                id: id,
                name: (item["name"] as? String) ?? name,
                lang: (item["language"] as? String) ?? "all",
                homeURL: (item["homeUrl"] as? String) ?? ""
            )
            sources.append(source)
        }

        return RepoExtension(
            pkg: pkg,
            name: name,
            version: version,
            versionCode: code,
            iconURL: icon,
            apkURL: apk,
            jarURL: jar,
            rating: rating,
            sources: sources
        )
    }

    // MARK: - Protobuf（index.pb）

    private struct ProtoField {
        let number: Int
        let varint: UInt64?
        let bytes: [UInt8]?
    }

    private static func parseProtobuf(_ data: Data, url: String) throws -> ExtensionRepo {
        let bytes = [UInt8](data)
        guard let top = parseFields(bytes) else {
            throw SourceError.parse("索引解析失败：protobuf 数据无效")
        }
        let name = stringValue(top, 1) ?? hostName(url)
        let icon = stringValue(top, 6)

        var extensions: [RepoExtension] = []
        if let container = top.first(where: { $0.number == 101 })?.bytes,
           let listFields = parseFields(container) {
            for field in listFields where field.number == 1 {
                if let extBytes = field.bytes, let ext = parseProtoExtension(extBytes) {
                    extensions.append(ext)
                }
            }
        }
        guard !extensions.isEmpty else {
            throw SourceError.parse("索引里没有找到任何扩展")
        }
        return ExtensionRepo(url: url, name: name, iconURL: icon, extensions: extensions, updatedAt: Date())
    }

    private static func parseProtoExtension(_ bytes: [UInt8]) -> RepoExtension? {
        guard let fields = parseFields(bytes) else { return nil }
        let name = stringValue(fields, 1) ?? ""
        let pkg = stringValue(fields, 2) ?? ""
        guard !pkg.isEmpty else { return nil }

        let resourceFields: [ProtoField]
        if let resBytes = fields.first(where: { $0.number == 3 })?.bytes,
           let parsed = parseFields(resBytes) {
            resourceFields = parsed
        } else {
            resourceFields = []
        }
        let apk = stringValue(resourceFields, 1)
        let icon = stringValue(resourceFields, 2)
        let jar = stringValue(resourceFields, 501)

        let code = Int(fields.first(where: { $0.number == 5 })?.varint ?? 0)
        let version = stringValue(fields, 6) ?? "1.0"
        let warning = Int(fields.first(where: { $0.number == 7 })?.varint ?? 3)
        let rating: ContentRating
        if warning == 1 {
            rating = .nsfw
        } else if warning == 2 {
            rating = .mixed
        } else {
            rating = .safe
        }

        var sources: [RepoSource] = []
        for field in fields where field.number == 8 {
            guard let sourceBytes = field.bytes, let sf = parseFields(sourceBytes) else { continue }
            let id = sf.first(where: { $0.number == 1 })?.varint.map { String($0) } ?? ""
            let source = RepoSource(
                id: id,
                name: stringValue(sf, 2) ?? name,
                lang: stringValue(sf, 3) ?? "all",
                homeURL: stringValue(sf, 4) ?? ""
            )
            sources.append(source)
        }

        return RepoExtension(
            pkg: pkg,
            name: name,
            version: version,
            versionCode: code,
            iconURL: icon,
            apkURL: apk,
            jarURL: jar,
            rating: rating,
            sources: sources
        )
    }

    private static func readVarint(_ bytes: [UInt8], _ index: inout Int) -> UInt64? {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        while index < bytes.count {
            let byte = bytes[index]
            index += 1
            result |= UInt64(byte & 0x7f) << shift
            if byte & 0x80 == 0 { return result }
            shift += 7
            if shift >= 64 { return nil }
        }
        return nil
    }

    private static func parseFields(_ bytes: [UInt8]) -> [ProtoField]? {
        var index = 0
        var fields: [ProtoField] = []
        while index < bytes.count {
            guard let key = readVarint(bytes, &index), key != 0 else { return nil }
            let number = Int(key >> 3)
            let wire = Int(key & 0x7)
            guard number > 0 else { return nil }
            switch wire {
            case 0:
                guard let value = readVarint(bytes, &index) else { return nil }
                fields.append(ProtoField(number: number, varint: value, bytes: nil))
            case 1:
                guard index + 8 <= bytes.count else { return nil }
                index += 8
            case 2:
                guard let length = readVarint(bytes, &index) else { return nil }
                guard length <= UInt64(bytes.count - index) else { return nil }
                let len = Int(length)
                fields.append(ProtoField(number: number, varint: nil, bytes: Array(bytes[index..<(index + len)])))
                index += len
            case 5:
                guard index + 4 <= bytes.count else { return nil }
                index += 4
            default:
                return nil
            }
        }
        return fields
    }

    private static func stringValue(_ fields: [ProtoField], _ number: Int) -> String? {
        guard let bytes = fields.first(where: { $0.number == number })?.bytes else { return nil }
        let text = String(bytes: bytes, encoding: .utf8) ?? ""
        return text.isEmpty ? nil : text
    }

    private static func hostName(_ url: String) -> String {
        if let host = URL(string: url)?.host, !host.isEmpty { return host }
        return "扩展仓库"
    }

    private static func isWhitespace(_ byte: UInt8) -> Bool {
        byte == 0x20 || byte == 0x0a || byte == 0x0d || byte == 0x09
    }

    // MARK: - gzip 解压（Compression 框架，原始 DEFLATE）

    private static func gunzip(_ data: Data) throws -> Data {
        let bytes = [UInt8](data)
        guard bytes.count > 18, bytes[0] == 0x1f, bytes[1] == 0x8b, bytes[2] == 0x08 else {
            throw SourceError.parse("索引解压失败：不是有效的 gzip 数据")
        }
        let flags = bytes[3]
        var index = 10
        if flags & 0x04 != 0 { // FEXTRA
            guard index + 2 <= bytes.count else { throw SourceError.parse("索引解压失败：gzip 头损坏") }
            let xlen = Int(bytes[index]) | (Int(bytes[index + 1]) << 8)
            index += 2 + xlen
        }
        if flags & 0x08 != 0 { // FNAME
            while index < bytes.count && bytes[index] != 0 { index += 1 }
            index += 1
        }
        if flags & 0x10 != 0 { // FCOMMENT
            while index < bytes.count && bytes[index] != 0 { index += 1 }
            index += 1
        }
        if flags & 0x02 != 0 { index += 2 } // FHCRC
        guard index >= 0, index < bytes.count - 8 else {
            throw SourceError.parse("索引解压失败：gzip 数据过短")
        }
        let deflated = Data(bytes[index..<(bytes.count - 8)])
        return try inflateRaw(deflated)
    }

    private static func inflateRaw(_ data: Data) throws -> Data {
        let streamPtr = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { streamPtr.deallocate() }
        guard compression_stream_init(streamPtr, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
            throw SourceError.parse("索引解压失败：无法初始化解压器")
        }
        defer { compression_stream_destroy(streamPtr) }

        let bufferSize = 64 * 1024
        let dstBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { dstBuffer.deallocate() }

        var output = Data()
        var failed = false
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            guard let srcBase = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                failed = true
                return
            }
            streamPtr.pointee.src_ptr = srcBase
            streamPtr.pointee.src_size = data.count
            while true {
                streamPtr.pointee.dst_ptr = dstBuffer
                streamPtr.pointee.dst_size = bufferSize
                let status = compression_stream_process(streamPtr, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let produced = bufferSize - streamPtr.pointee.dst_size
                if produced > 0 {
                    output.append(dstBuffer, count: produced)
                }
                if status == COMPRESSION_STATUS_END { break }
                if status == COMPRESSION_STATUS_ERROR {
                    failed = true
                    break
                }
                if streamPtr.pointee.src_size == 0 && produced == 0 { break }
            }
        }
        if failed || output.isEmpty {
            throw SourceError.parse("索引解压失败：数据损坏")
        }
        return output
    }
}
