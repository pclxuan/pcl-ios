import Foundation
import CryptoKit

enum DownloadError: LocalizedError {
    case http(Int), checksumMismatch(String)

    var errorDescription: String? {
        switch self {
        case .http(let c):              return "HTTP \(c)"
        case .checksumMismatch(let n):  return "校验失败：\(n)"
        }
    }
}

enum Downloader {

    struct Item {
        let url: URL
        let dest: URL
        var sha1: String? = nil
        var skipIfExists: Bool = true
    }

    static let userAgent = "PCL-iOS/0.2 (personal self-signed build)"

    // MARK: 单文件

    static func fetch(_ item: Item, verify: Bool = true) async throws {
        let fm = FileManager.default

        if item.skipIfExists, fm.fileExists(atPath: item.dest.path) {
            if let expect = item.sha1, verify {
                if let data = try? Data(contentsOf: item.dest),
                   cryptoSHA1(data) == expect { return }
            } else {
                return
            }
        }

        try fm.createDirectory(at: item.dest.deletingLastPathComponent(),
                               withIntermediateDirectories: true)

        var req = URLRequest(url: item.url)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 60

        let (tmp, response) = try await URLSession.shared.download(for: req)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw DownloadError.http(http.statusCode)
        }

        if verify, let expect = item.sha1 {
            let data = try Data(contentsOf: tmp)
            guard cryptoSHA1(data) == expect else {
                try? fm.removeItem(at: tmp)
                throw DownloadError.checksumMismatch(item.url.lastPathComponent)
            }
        }

        try? fm.removeItem(at: item.dest)
        try fm.moveItem(at: tmp, to: item.dest)
    }

    // MARK: 批量（限并发）

    @discardableResult
    static func batch(_ items: [Item],
                      concurrency: Int = 6,
                      progress: @escaping (Int, Int) -> Void) async -> Int {
        guard !items.isEmpty else { return 0 }
        var done = 0
        var failures = 0
        let total = items.count

        await withTaskGroup(of: Bool.self) { group in
            var iterator = items.makeIterator()
            var running = 0

            while running < concurrency, let next = iterator.next() {
                group.addTask { (try? await fetch(next)) != nil }
                running += 1
            }

            while let ok = await group.next() {
                done += 1
                if !ok { failures += 1 }
                progress(done, total)
                if let next = iterator.next() {
                    group.addTask { (try? await fetch(next)) != nil }
                }
            }
        }
        return failures
    }

    // MARK: 辅助

    static func data(_ url: URL) async throws -> Data {
        var req = URLRequest(url: url)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 30
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw DownloadError.http(http.statusCode)
        }
        return data
    }

    static func cryptoSHA1(_ data: Data) -> String {
        Insecure.SHA1.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func sha1(ofFile url: URL) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return cryptoSHA1(data)
    }
}