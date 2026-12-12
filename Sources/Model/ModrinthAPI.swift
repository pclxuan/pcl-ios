import Foundation

// MARK: - Modrinth 开放 API

struct ModrinthProject: Identifiable, Decodable {
    let project_id: String
    let slug: String
    let title: String
    let description: String
    let icon_url: String?
    let downloads: Int
    let author: String?

    var id: String { project_id }
}

struct ModrinthSearchResult: Decodable {
    let hits: [ModrinthProject]
    let total_hits: Int
}

struct ModrinthVersion: Decodable {
    struct File: Decodable {
        let url: String
        let filename: String
        let primary: Bool
        let size: Int
    }
    let id: String
    let name: String
    let version_number: String
    let game_versions: [String]
    let loaders: [String]
    let files: [File]
}

enum ModrinthError: LocalizedError {
    case badURL, http(Int), noFile

    var errorDescription: String? {
        switch self {
        case .badURL:      return "请求地址错误"
        case .http(let c): return "服务端返回 \(c)"
        case .noFile:      return "该版本没有可下载文件"
        }
    }
}

enum ModrinthAPI {
    private static let base = "https://api.modrinth.com/v2"
    private static let userAgent = "PCL-iOS/0.1 (self-signed personal build)"

    static func search(_ query: String,
                       projectType: String = "mod",
                       gameVersion: String? = nil,
                       loader: String? = nil,
                       limit: Int = 20) async throws -> [ModrinthProject] {
        var comps = URLComponents(string: "\(base)/search")!
        var facets: [[String]] = [["project_type:\(projectType)"]]
        if let gameVersion { facets.append(["versions:\(gameVersion)"]) }
        if let loader { facets.append(["categories:\(loader)"]) }

        comps.queryItems = [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "limit", value: "\(limit)"),
            URLQueryItem(name: "index", value: "relevance"),
            URLQueryItem(name: "facets", value: encodeFacets(facets))
        ]
        guard let url = comps.url else { throw ModrinthError.badURL }
        let result: ModrinthSearchResult = try await get(url)
        return result.hits
    }

    static func versions(projectId: String, gameVersion: String?, loader: String?) async throws -> [ModrinthVersion] {
        var comps = URLComponents(string: "\(base)/project/\(projectId)/version")!
        var items: [URLQueryItem] = []
        if let gameVersion { items.append(URLQueryItem(name: "game_versions", value: "[\"\(gameVersion)\"]")) }
        if let loader { items.append(URLQueryItem(name: "loaders", value: "[\"\(loader)\"]")) }
        comps.queryItems = items.isEmpty ? nil : items
        guard let url = comps.url else { throw ModrinthError.badURL }
        return try await get(url)
    }

    /// 下载到指定目录，返回落盘路径
    @discardableResult
    static func download(_ version: ModrinthVersion, to dir: URL) async throws -> URL {
        guard let file = version.files.first(where: { $0.primary }) ?? version.files.first else {
            throw ModrinthError.noFile
        }
        guard let url = URL(string: file.url) else { throw ModrinthError.badURL }
        var req = URLRequest(url: url)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        let (tmp, response) = try await URLSession.shared.download(for: req)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw ModrinthError.http(http.statusCode)
        }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent(file.filename)
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.moveItem(at: tmp, to: dest)
        return dest
    }

    // MARK: 内部

    private static func get<T: Decodable>(_ url: URL) async throws -> T {
        var req = URLRequest(url: url)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw ModrinthError.http(http.statusCode)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private static func encodeFacets(_ facets: [[String]]) -> String {
        let arrays = facets.map { inner in
            "[" + inner.map { "\"\($0)\"" }.joined(separator: ",") + "]"
        }
        return "[" + arrays.joined(separator: ",") + "]"
    }
}