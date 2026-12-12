import Foundation
import Network

struct ServerStatus {
    var versionName: String
    var protocolNumber: Int
    var online: Int
    var max: Int
    var motd: String
    var latencyMs: Int

    var playerText: String { "\(online)/\(max)" }
}

enum PingError: LocalizedError {
    case closed, malformed, refused(String)

    var errorDescription: String? {
        switch self {
        case .closed:            return "连接被关闭"
        case .malformed:         return "返回数据格式异常"
        case .refused(let why):  return why
        }
    }
}

/// Minecraft Server List Ping（状态协议，1.7+ 通用）
enum ServerPing {

    static func ping(host: String, port: UInt16, timeout: TimeInterval = 5) async throws -> ServerStatus {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { throw PingError.malformed }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        let started = Date()
        let once = Once()

        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<ServerStatus, Error>) in
            var buffer: [UInt8] = []

            func finish(_ result: Result<ServerStatus, Error>) {
                once.run {
                    connection.cancel()
                    cont.resume(with: result)
                }
            }

            func parse(_ bytes: [UInt8]) -> ServerStatus? {
                var reader = PacketReader(bytes)
                guard let length = reader.readVarInt(), length > 0 else { return nil }
                guard bytes.count - reader.pos >= Int(length) else { return nil }
                guard let packetId = reader.readVarInt(), packetId == 0 else { return nil }
                guard let json = reader.readString(), let data = json.data(using: .utf8),
                      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                else { return nil }

                let version = root["version"] as? [String: Any]
                let players = root["players"] as? [String: Any]
                let desc = root["description"]

                var motd = ""
                if let s = desc as? String {
                    motd = s
                } else if let obj = desc as? [String: Any] {
                    motd = flatten(obj)
                }

                let latency = Int(Date().timeIntervalSince(started) * 1000)
                return ServerStatus(
                    versionName: version?["name"] as? String ?? "未知",
                    protocolNumber: version?["protocol"] as? Int ?? -1,
                    online: players?["online"] as? Int ?? 0,
                    max: players?["max"] as? Int ?? 0,
                    motd: motd.replacingOccurrences(of: "\u{00A7}.", with: "", options: .regularExpression),
                    latencyMs: latency
                )
            }

            func receive() {
                connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, isComplete, error in
                    if let data { buffer.append(contentsOf: data) }
                    if let status = parse(buffer) { finish(.success(status)); return }
                    if let error { finish(.failure(error)); return }
                    if isComplete { finish(.failure(PingError.closed)); return }
                    receive()
                }
            }

            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    var payload = PacketWriter.varInt(0)
                    payload += PacketWriter.string(host)
                    payload += PacketWriter.uint16(port)
                    payload += PacketWriter.varInt(1)          // next state = status
                    var handshake = PacketWriter.varInt(Int32(payload.count)) + payload
                    handshake += [0x01, 0x00]                 // 状态请求包
                    connection.send(content: Data(handshake), completion: .contentProcessed { error in
                        if let error { finish(.failure(error)); return }
                        receive()
                    })
                case .failed(let error):
                    finish(.failure(PingError.refused(error.localizedDescription)))
                case .waiting(let error):
                    finish(.failure(PingError.refused(error.localizedDescription)))
                default:
                    break
                }
            }

            connection.start(queue: .global(qos: .userInitiated))

            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                finish(.failure(PingError.refused("超时：\(host):\(port) 无响应")))
            }
        }
    }

    private static func flatten(_ obj: [String: Any]) -> String {
        var out = ""
        if let text = obj["text"] as? String { out += text }
        if let extra = obj["extra"] as? [[String: Any]] {
            for part in extra { out += flatten(part) }
        }
        return out
    }
}

// MARK: - 协议基础类型

struct PacketReader {
    private let bytes: [UInt8]
    private(set) var pos = 0

    init(_ bytes: [UInt8]) { self.bytes = bytes }

    mutating func readVarInt() -> Int? {
        var value = 0
        var shift = 0
        while true {
            guard pos < bytes.count else { return nil }
            let b = bytes[pos]; pos += 1
            value |= Int(b & 0x7F) << shift
            if b & 0x80 == 0 { break }
            shift += 7
            if shift > 35 { return nil }
        }
        return value
    }

    mutating func readString() -> String? {
        guard let len = readVarInt(), len >= 0, pos + len <= bytes.count else { return nil }
        let slice = bytes[pos..<(pos + len)]
        pos += len
        return String(decoding: slice, as: UTF8.self)
    }
}

enum PacketWriter {
    static func varInt(_ value: Int32) -> [UInt8] {
        var v = UInt32(bitPattern: value)
        var out: [UInt8] = []
        repeat {
            var b = UInt8(v & 0x7F)
            v >>= 7
            if v != 0 { b |= 0x80 }
            out.append(b)
        } while v != 0
        return out
    }

    static func string(_ s: String) -> [UInt8] {
        let utf8 = Array(s.utf8)
        return varInt(Int32(utf8.count)) + utf8
    }

    static func uint16(_ v: UInt16) -> [UInt8] {
        [UInt8(v >> 8), UInt8(v & 0xFF)]
    }
}

/// 防止 continuation 被重复 resume
final class Once {
    private var done = false
    private let queue = DispatchQueue(label: "pcl.once")
    func run(_ block: () -> Void) {
        queue.sync {
            if done { return }
            done = true
        }
        block()
    }
}