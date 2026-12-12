import Foundation
import Compression

/// 最小 ZIP 读取器：只为解压 natives 用，支持 store(0) 和 deflate(8)
enum Zip {

    static func extract(archive url: URL, into dir: URL, excluding: [String] = []) throws {
        let data = try Data(contentsOf: url)
        let entries = try centralDirectory(data)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        for entry in entries {
            if entry.name.hasSuffix("/") { continue }
            if entry.name.contains("..") { continue }
            if excluding.contains(where: { entry.name.hasPrefix($0) }) { continue }

            let payload = try rawEntry(data, entry)
            let dest = dir.appendingPathComponent(entry.name)
            try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try payload.write(to: dest, options: .atomic)
        }
    }

    // MARK: 结构

    struct Entry {
        let name: String
        let method: UInt16
        let compressedSize: Int
        let uncompressedSize: Int
        let localOffset: Int
    }

    enum ZipError: LocalizedError {
        case badArchive, unsupportedMethod(UInt16), inflateFailed

        var errorDescription: String? {
            switch self {
            case .badArchive:              return "压缩包结构异常"
            case .unsupportedMethod(let m): return "不支持的压缩方式 \(m)"
            case .inflateFailed:           return "解压失败"
            }
        }
    }

    private static func u16(_ d: Data, _ i: Int) -> UInt16 {
        UInt16(d[i]) | (UInt16(d[i + 1]) << 8)
    }

    private static func u32(_ d: Data, _ i: Int) -> UInt32 {
        UInt32(d[i]) | (UInt32(d[i + 1]) << 8) | (UInt32(d[i + 2]) << 16) | (UInt32(d[i + 3]) << 24)
    }

    private static func centralDirectory(_ data: Data) throws -> [Entry] {
        // 找到 EOCD（0x06054b50），从尾部向前扫最多 64KB
        let maxScan = min(data.count, 65_536)
        var eocd = -1
        var i = data.count - 22
        let lowerBound = data.count - maxScan
        while i >= lowerBound {
            if u32(data, i) == 0x0605_4B50 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw ZipError.badArchive }

        let count = Int(u16(data, eocd + 10))
        var offset = Int(u32(data, eocd + 16))
        var entries: [Entry] = []
        entries.reserveCapacity(count)

        for _ in 0..<count {
            guard offset + 46 <= data.count, u32(data, offset) == 0x0201_4B50 else { break }
            let method = u16(data, offset + 10)
            let compressed = Int(u32(data, offset + 20))
            let uncompressed = Int(u32(data, offset + 24))
            let nameLen = Int(u16(data, offset + 28))
            let extraLen = Int(u16(data, offset + 30))
            let commentLen = Int(u16(data, offset + 32))
            let localOffset = Int(u32(data, offset + 42))
            let nameStart = offset + 46
            guard nameStart + nameLen <= data.count else { break }
            let name = String(decoding: data[nameStart..<(nameStart + nameLen)], as: UTF8.self)

            entries.append(Entry(name: name,
                                 method: method,
                                 compressedSize: compressed,
                                 uncompressedSize: uncompressed,
                                 localOffset: localOffset))
            offset = nameStart + nameLen + extraLen + commentLen
        }
        return entries
    }

    private static func rawEntry(_ data: Data, _ entry: Entry) throws -> Data {
        guard entry.localOffset + 30 <= data.count,
              u32(data, entry.localOffset) == 0x0403_4B50 else { throw ZipError.badArchive }

        let nameLen = Int(u16(data, entry.localOffset + 26))
        let extraLen = Int(u16(data, entry.localOffset + 28))
        let start = entry.localOffset + 30 + nameLen + extraLen
        guard start + entry.compressedSize <= data.count else { throw ZipError.badArchive }
        let raw = data.subdata(in: start..<(start + entry.compressedSize))

        switch entry.method {
        case 0:
            return raw
        case 8:
            guard let out = inflate(raw) else { throw ZipError.inflateFailed }
            return out
        default:
            throw ZipError.unsupportedMethod(entry.method)
        }
    }

    /// raw deflate 解压（Apple 的 COMPRESSION_ZLIB 正是 zip method 8 的裸 deflate）
    static func inflate(_ input: Data) -> Data? {
        guard !input.isEmpty else { return Data() }
        let bufSize = 64 * 1024
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufSize)
        defer { buffer.deallocate() }

        var output = Data()
        return input.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Data? in
            guard let src = raw.bindMemory(to: UInt8.self).baseAddress else { return nil }
            var stream = compression_stream(dst_ptr: buffer,
                                            dst_size: bufSize,
                                            src_ptr: src,
                                            src_size: input.count,
                                            state: nil)
            guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB)
                    == COMPRESSION_STATUS_OK else { return nil }
            defer { compression_stream_destroy(&stream) }

            stream.src_ptr = src
            stream.src_size = input.count
            stream.dst_ptr = buffer
            stream.dst_size = bufSize

            var guardCount = 0
            while true {
                guardCount += 1
                if guardCount > 1_000_000 { break }
                let status = compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                if status == COMPRESSION_STATUS_ERROR { return nil }
                let produced = bufSize - stream.dst_size
                if produced > 0 { output.append(buffer, count: produced) }
                if status == COMPRESSION_STATUS_END { break }
                stream.dst_ptr = buffer
                stream.dst_size = bufSize
                if stream.src_size == 0 && produced == 0 { break }
            }
            return output
        }
    }
}