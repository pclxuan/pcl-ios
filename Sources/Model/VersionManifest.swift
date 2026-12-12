import Foundation

/// 通用 JSON 值（Mojang 的 arguments 里字符串和对象是混排的）
enum JSONValue: Decodable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case array([JSONValue])
    case object([String: JSONValue])
    case null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        if let v = try? c.decode(String.self) { self = .string(v); return }
        if let v = try? c.decode(Bool.self) { self = .bool(v); return }
        if let v = try? c.decode(Double.self) { self = .number(v); return }
        if let v = try? c.decode([JSONValue].self) { self = .array(v); return }
        if let v = try? c.decode([String: JSONValue].self) { self = .object(v); return }
        self = .null
    }

    var stringValue: String? { if case .string(let s) = self { return s }; return nil }
    var objectValue: [String: JSONValue]? { if case .object(let o) = self { return o }; return nil }
    var arrayValue: [JSONValue]? { if case .array(let a) = self { return a }; return nil }
    var boolValue: Bool? { if case .bool(let b) = self { return b }; return nil }
}

struct VersionManifest: Decodable {
    struct Item: Decodable {
        let id: String
        let type: String
        let url: String
        let releaseTime: String
    }
    let latest: [String: String]
    let versions: [Item]
}

struct VersionDetail: Decodable {

    struct Download: Decodable {
        let path: String?
        let url: String
        let sha1: String?
        let size: Int?
    }

    struct AssetIndexInfo: Decodable {
        let id: String
        let url: String
        let sha1: String?
        let size: Int?
    }

    struct Extract: Decodable {
        let exclude: [String]?
    }

    struct Library: Decodable {
        struct Downloads: Decodable {
            let artifact: Download?
            let classifiers: [String: Download]?
        }
        struct Rule: Decodable {
            struct OSInfo: Decodable {
                let name: String?
                let arch: String?
                let version: String?
            }
            let action: String
            let os: OSInfo?
            let features: [String: Bool]?
        }

        let name: String
        let downloads: Downloads?
        let rules: [Rule]?
        let natives: [String: String]?
        let extract: Extract?
    }

    let id: String
    let type: String?
    let mainClass: String
    let assets: String?
    let assetIndex: AssetIndexInfo?
    let downloads: Downloads?
    let libraries: [Library]
    let arguments: Arguments?
    let minecraftArguments: String?
    let javaVersion: JavaVersion?

    struct Downloads: Decodable {
        let client: Download?
    }

    struct Arguments: Decodable {
        let game: [JSONValue]?
        let jvm: [JSONValue]?
    }

    struct JavaVersion: Decodable {
        let majorVersion: Int?
        let component: String?
    }

    /// 该版本建议的 Java 大版本
    var requiredJavaMajor: Int { javaVersion?.majorVersion ?? 8 }
}

// MARK: - 规则求值

enum RuleEvaluator {

    /// iOS 上按 macOS 规则求值（Darwin 内核，且各加载器的 mac 分支产物最通用）
    static let osName = "osx"

    static func allowed(_ library: VersionDetail.Library) -> Bool {
        guard let rules = library.rules, !rules.isEmpty else { return true }
        var result = false
        for rule in rules {
            guard matches(rule) else { continue }
            result = (rule.action == "allow")
        }
        return result
    }

    static func matches(_ rule: VersionDetail.Library.Rule) -> Bool {
        if let os = rule.os {
            if let name = os.name, name != osName { return false }
            if let arch = os.arch, arch != "arm64" { return false }
        }
        if let features = rule.features {
            // 我们不启用任何可选特性（demo、custom resolution 等）
            for (_, needed) in features where needed { return false }
        }
        return true
    }

    /// 展开 arguments 数组里的规则对象
    static func expand(_ args: [JSONValue], context: [String: String]) -> [String] {
        var out: [String] = []
        for item in args {
            switch item {
            case .string(let s):
                out.append(substitute(s, context))
            case .object(let obj):
                let rules = obj["rules"]?.arrayValue ?? []
                var pass = rules.isEmpty ? true : false
                for r in rules {
                    guard let o = r.objectValue else { continue }
                    var ok = true
                    if let os = o["os"]?.objectValue?["name"]?.stringValue, os != osName { ok = false }
                    if let feats = o["features"]?.objectValue {
                        for (_, v) in feats where v.boolValue == true { ok = false }
                    }
                    if ok { pass = (o["action"]?.stringValue == "allow") }
                }
                guard pass else { continue }
                if let value = obj["value"] {
                    switch value {
                    case .string(let s): out.append(substitute(s, context))
                    case .array(let arr):
                        for v in arr { if let s = v.stringValue { out.append(substitute(s, context)) } }
                    default: break
                    }
                }
            default:
                break
            }
        }
        return out
    }

    static func substitute(_ input: String, _ context: [String: String]) -> String {
        var s = input
        for (k, v) in context {
            s = s.replacingOccurrences(of: "${\(k)}", with: v)
        }
        // 清掉未解析的占位符，避免把 ${xxx} 传给 JVM
        while let r = s.range(of: "\\$\\{[^}]+\\}", options: .regularExpression) {
            s.removeSubrange(r)
        }
        return s
    }
}

// MARK: - 资源索引

struct AssetIndexFile: Decodable {
    struct Object: Decodable {
        let hash: String
        let size: Int
    }
    let objects: [String: Object]
}