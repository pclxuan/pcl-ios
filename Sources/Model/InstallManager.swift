import Foundation
import Combine

/// 负责把某个 MC 版本完整装进实例目录，并对外暴露进度
@MainActor
final class InstallManager: ObservableObject {

    @Published private(set) var progress: [UUID: InstallProgress] = [:]
    @Published private(set) var running: Set<UUID> = []
    @Published private(set) var lastError: [UUID: String] = [:]

    private var versionCache: [String: String] = [:]   // versionId -> detail url

    func isInstalled(_ instance: Instance) -> Bool {
        let dir = Paths.versionDir(instance.versionId)
        return FileManager.default.fileExists(atPath: dir.appendingPathComponent("\(instance.versionId).jar").path)
            && FileManager.default.fileExists(atPath: dir.appendingPathComponent("\(instance.versionId).json").path)
    }

    func progress(for instance: Instance) -> InstallProgress? { progress[instance.id] }

    // MARK: 安装

    func install(_ instance: Instance) async {
        guard !running.contains(instance.id) else { return }
        running.insert(instance.id)
        lastError[instance.id] = nil
        progress[instance.id] = InstallProgress(stage: "准备中")

        let gameDir = Paths.versionDir(instance.versionId)
        try? FileManager.default.createDirectory(at: gameDir, withIntermediateDirectories: true)

        do {
            let detailURL = try await detailURL(for: instance.versionId)
            let detail = try await VersionInstaller.detail(url: detailURL)

            let installer = VersionInstaller(gameDir: gameDir,
                                             librariesRoot: Paths.librariesDir,
                                             assetsRoot: Paths.assetsDir)
            _ = try await installer.install(detail: detail, detailURL: detailURL,
                                            installAssets: true) { [weak self] p in
                Task { @MainActor in self?.progress[instance.id] = p }
            }
            progress[instance.id] = InstallProgress(stage: "安装完成", done: 1, total: 1)
        } catch {
            lastError[instance.id] = error.localizedDescription
            progress[instance.id] = nil
        }
        running.remove(instance.id)
    }

    // MARK: 版本清单

    private func detailURL(for versionId: String) async throws -> URL {
        if let cached = versionCache[versionId], let url = URL(string: cached) { return url }

        let manifest = try await VersionInstaller.manifest()
        for item in manifest.versions where item.id == versionId {
            versionCache[versionId] = item.url
            if let url = URL(string: item.url) { return url }
        }
        // 清单里没有就去官方 CDN 猜一个（形如 1.20.1.json 都在版本 URL 里索引过，猜不到就报错）
        throw InstallError.versionNotFound(versionId)
    }

    func availableVersions(includeSnapshots: Bool = false) async throws -> [VersionManifest.Item] {
        let manifest = try await VersionInstaller.manifest()
        return includeSnapshots ? manifest.versions
                                : manifest.versions.filter { $0.type == "release" }
    }

    enum InstallError: LocalizedError {
        case versionNotFound(String)
        var errorDescription: String? {
            switch self {
            case .versionNotFound(let v): return "找不到版本 \(v)"
            }
        }
    }
}