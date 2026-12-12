import Foundation
import Combine
import Darwin

/// 局域网中的一个世界（由电脑版 PCL 启动的「对局域网开放」世界）
struct LANWorld: Identifiable, Hashable {
    var id: String { "\(host):\(port)" }
    let host: String
    let port: UInt16
    let motd: String
    var lastSeen: Date = Date()

    var address: String { "\(host):\(port)" }
}

/// 监听 Minecraft 局域网广播：组播地址 224.0.2.60，端口 4445
/// 报文格式：`[MOTD]标题[/MOTD][AD]端口[/AD]`
final class LANDiscovery: ObservableObject {
    @Published private(set) var worlds: [LANWorld] = []
    @Published private(set) var isRunning = false

    private var fd: Int32 = -1
    private let queue = DispatchQueue(label: "pcl.lan.discovery")
    private var reaper: DispatchSourceTimer?
    private let lock = NSLock()

    // MARK: 生命周期

    func start() {
        lock.lock(); defer { lock.unlock() }
        guard fd < 0 else { return }

        let sock = socket(AF_INET, SOCK_DGRAM, 0)
        guard sock >= 0 else { return }

        var yes: Int32 = 1
        setsockopt(sock, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(sock, SOL_SOCKET, SO_REUSEPORT, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = CFSwapInt16HostToBig(4445)
        addr.sin_addr.s_addr = 0   // INADDR_ANY

        let bound = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(sock, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else {
            close(sock)
            return
        }

        // 加入 224.0.2.60 组播组
        var mreq = ip_mreq()
        mreq.imr_multiaddr.s_addr = inet_addr("224.0.2.60")
        mreq.imr_interface.s_addr = 0
        setsockopt(sock, IPPROTO_IP, IP_ADD_MEMBERSHIP, &mreq, socklen_t(MemoryLayout<ip_mreq>.size))

        fd = sock
        isRunning = true

        queue.async { [weak self] in
            guard let self else { return }
            var buffer = [UInt8](repeating: 0, count: 4192)
            while true {
                var sender = sockaddr_in()
                var len = socklen_t(MemoryLayout<sockaddr_in>.size)
                let n = withUnsafeMutablePointer(to: &sender) { sp in
                    sp.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                        recvfrom(sock, &buffer, buffer.count, 0, sa, &len)
                    }
                }
                if n <= 0 {
                    if errno == EBADF || errno == EINTR { break }
                    continue
                }
                let text = String(decoding: buffer[0..<n], as: UTF8.self)
                let host = String(cString: inet_ntoa(sender.sin_addr))
                self.handle(text: text, host: host)
            }
        }

        startReaper()
    }

    func stop() {
        lock.lock(); defer { lock.unlock() }
        reaper?.cancel(); reaper = nil
        guard fd >= 0 else { return }
        close(fd)
        fd = -1
        DispatchQueue.main.async {
            self.isRunning = false
            self.worlds = []
        }
    }

    // MARK: 报文解析

    private func handle(text: String, host: String) {
        guard let motd = Self.between(text, "[MOTD]", "[/MOTD]"),
              let portText = Self.between(text, "[AD]", "[/AD]"),
              let port = UInt16(portText) else { return }

        let cleanMOTD = motd
            .replacingOccurrences(of: "\u{00A7}.", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let world = LANWorld(host: host, port: port, motd: cleanMOTD, lastSeen: Date())
        DispatchQueue.main.async {
            if let idx = self.worlds.firstIndex(where: { $0.id == world.id }) {
                self.worlds[idx] = world
            } else {
                self.worlds.append(world)
            }
        }
    }

    private static func between(_ s: String, _ a: String, _ b: String) -> String? {
        guard let r1 = s.range(of: a), let r2 = s.range(of: b, range: r1.upperBound..<s.endIndex)
        else { return nil }
        return String(s[r1.upperBound..<r2.lowerBound])
    }

    // MARK: 过期清理

    private func startReaper() {
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.main)
        timer.schedule(deadline: .now() + 2, repeating: 2)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            let cutoff = Date().addingTimeInterval(-6)
            self.worlds.removeAll { $0.lastSeen < cutoff }
        }
        timer.resume()
        reaper = timer
    }
}