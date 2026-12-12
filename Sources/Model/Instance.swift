import Foundation
import Combine

// MARK: - 启动器基础数据模型

enum ModLoader: String, Codable, CaseIterable, Identifiable {
    case vanilla, fabric, forge, neoforge, quilt

    var id: String { rawValue }

    var display: String {
        switch self {
        case .vanilla:  return "原版"
        case .fabric:   return "Fabric"
        case .forge:    return "Forge"
        case .neoforge: return "NeoForge"
        case .quilt:    return "Quilt"
        }
    }
}

struct Instance: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var versionId: String          // 例如 1.20.1
    var loader: ModLoader = .vanilla
    var loaderVersion: String = ""
    var createdAt: Date = Date()
    var lastPlayed: Date? = nil
    var totalPlaySeconds: Double = 0

    var subtitle: String {
        loader == .vanilla ? versionId : "\(versionId) · \(loader.display) \(loaderVersion)"
    }
}

// MARK: - 全局设置

struct GlobalSettings: Codable {
    var playerName: String = "架空"
    var memoryMB: Int = 2048          // -Xmx
    var renderDistance: Int = 8
    var jvmArgs: String = ""
    var autoEnableLANDiscovery: Bool = true
    var showSnapshots: Bool = false

    static let `default` = GlobalSettings()
}

// MARK: - 实例仓库

final class InstanceStore: ObservableObject {
    @Published private(set) var instances: [Instance] = []
    @Published var selectedId: UUID?

    private let fileURL: URL

    init() {
        let dir = Paths.root.appendingPathComponent("instances", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = Paths.root.appendingPathComponent("instances.json")
        load()
        migrateLegacyDirectory()
        if selectedId == nil { selectedId = instances.first?.id }
    }

    var selected: Instance? {
        guard let id = selectedId else { return instances.first }
        return instances.first { $0.id == id }
    }

    // MARK: 增删改

    func create(name: String, version: String, loader: ModLoader, loaderVersion: String = "") -> Instance {
        let inst = Instance(name: name.isEmpty ? "未命名实例" : name,
                            versionId: version,
                            loader: loader,
                            loaderVersion: loaderVersion)
        instances.insert(inst, at: 0)
        selectedId = inst.id
        ensureDirectories(inst)
        save()
        return inst
    }

    func delete(_ inst: Instance) {
        instances.removeAll { $0.id == inst.id }
        try? FileManager.default.removeItem(at: instDir(inst))
        if selectedId == inst.id { selectedId = instances.first?.id }
        save()
    }

    func rename(_ inst: Instance, to newName: String) {
        guard let idx = instances.firstIndex(where: { $0.id == inst.id }) else { return }
        instances[idx].name = newName
        save()
    }

    func markPlayed(_ inst: Instance, seconds: Double) {
        guard let idx = instances.firstIndex(where: { $0.id == inst.id }) else { return }
        instances[idx].lastPlayed = Date()
        instances[idx].totalPlaySeconds += seconds
        save()
    }

    // MARK: 目录

    func instDir(_ inst: Instance) -> URL {
        Paths.root.appendingPathComponent("instances/\(inst.id.uuidString)", isDirectory: true)
    }

    func modsDir(_ inst: Instance) -> URL {
        instDir(inst).appendingPathComponent("mods", isDirectory: true)
    }

    private func ensureDirectories(_ inst: Instance) {
        for sub in ["", "mods", "config", "saves", "resourcepacks", "shaderpacks"] {
            try? FileManager.default.createDirectory(
                at: instDir(inst).appendingPathComponent(sub, isDirectory: true),
                withIntermediateDirectories: true)
        }
    }

    private func migrateLegacyDirectory() {
        for inst in instances where !FileManager.default.fileExists(atPath: instDir(inst).path) {
            ensureDirectories(inst)
        }
    }

    // MARK: 持久化

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let list = try? JSONDecoder().decode([Instance].self, from: data) else { return }
        instances = list
    }

    func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        guard let data = try? encoder.encode(instances) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

// MARK: - 路径

enum Paths {
    /// Documents 可被「文件」App 直接访问，自签环境下这是唯一的读写根目录
    static var root: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    /// Minecraft 游戏根目录（versions / libraries / assets 都在这下面）。
    /// 独立构建时落在 Documents；并入 Amethyst 后由内核的 GAME_DIR 接管。
    static var mcRoot: URL = root

    static func versionDir(_ versionId: String) -> URL {
        mcRoot.appendingPathComponent("versions/\(versionId)", isDirectory: true)
    }

    static var librariesDir: URL { mcRoot.appendingPathComponent("libraries", isDirectory: true) }

    static var settingsFile: URL { root.appendingPathComponent("settings.json") }
    static var accountFile: URL { root.appendingPathComponent("account.json") }
    static var runtimeDir: URL { root.appendingPathComponent("runtime", isDirectory: true) }
    static var assetsDir: URL { mcRoot.appendingPathComponent("assets", isDirectory: true) }
}