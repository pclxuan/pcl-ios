import Foundation

struct InstallProgress {
    var stage: String
    var done: Int = 0
    var total: Int = 0

    var fraction: Double {
        total > 0 ? Double(done) / Double(total) : 0
    }

    var description: String {
        total > 0 ? "\(stage) \(done)/\(total)" : stage
    }
}

/// 把某个版本完整装配到实例目录：client.jar + 依赖库 + natives + 资源索引
final class VersionInstaller {

    static let manifestURL = URL(string: "https://piston-meta.mojang.com/mc/game/version_manifest_v2.json")!
    static let resourcesBase = URL(string: "https://resources.download.minecraft.net/")!

    private let gameDir: URL
    private let librariesRoot: URL
    private let assetsRoot: URL

    init(gameDir: URL, librariesRoot: URL? = nil, assetsRoot: URL) {
        self.gameDir = gameDir
        self.librariesRoot = librariesRoot ?? gameDir.appendingPathComponent("libraries", isDirectory: true)
        self.assetsRoot = assetsRoot
    }

    // MARK: 清单

    static func manifest() async throws -> VersionManifest {
        let data = try await Downloader.data(manifestURL)
        return try JSONDecoder().decode(VersionManifest.self, from: data)
    }

    static func detail(url: URL) async throws -> VersionDetail {
        let data = try await Downloader.data(url)
        return try JSONDecoder().decode(VersionDetail.self, from: data)
    }

    // MARK: 安装

    /// 返回 (classpath 列表, 版本 JSON 本地路径)
    func install(detail: VersionDetail,
                 detailURL: URL,
                 installAssets: Bool = true,
                 progress: @escaping (InstallProgress) -> Void) async throws -> ([URL], URL) {

        let fm = FileManager.default
        let libsRoot = librariesRoot
        let nativesDir = gameDir.appendingPathComponent("natives", isDirectory: true)
        try fm.createDirectory(at: libsRoot, withIntermediateDirectories: true)
        try fm.createDirectory(at: nativesDir, withIntermediateDirectories: true)

        // 1. 版本 JSON 存档
        progress(InstallProgress(stage: "保存版本信息"))
        let jsonData = try await Downloader.data(detailURL)
        let jsonPath = gameDir.appendingPathComponent("\(detail.id).json")
        try jsonData.write(to: jsonPath, options: .atomic)

        // 2. client.jar
        progress(InstallProgress(stage: "下载 client.jar"))
        let clientJar = gameDir.appendingPathComponent("\(detail.id).jar")
        if let client = detail.downloads?.client {
            try await Downloader.fetch(.init(url: URL(string: client.url)!,
                                             dest: clientJar,
                                             sha1: client.sha1))
        }

        // 3. 依赖库
        var classpath: [URL] = []
        var libraryItems: [Downloader.Item] = []
        var nativeJars: [(URL, [String])] = []

        for lib in detail.libraries where RuleEvaluator.allowed(lib) {
            guard let downloads = lib.downloads else { continue }

            if let artifact = downloads.artifact, let path = artifact.path {
                let dest = libsRoot.appendingPathComponent(path)
                classpath.append(dest)
                libraryItems.append(.init(url: URL(string: artifact.url)!, dest: dest, sha1: artifact.sha1))
            }

            if let natives = lib.natives, let classifierKey = natives[RuleEvaluator.osName],
               let classifiers = downloads.classifiers, let native = classifiers[classifierKey] {
                let name = native.path.map { ($0 as NSString).lastPathComponent }
                    ?? (native.url as NSString).lastPathComponent
                let dest = gameDir.appendingPathComponent("natives-tmp/\(name)")
                libraryItems.append(.init(url: URL(string: native.url)!, dest: dest, sha1: native.sha1))
                nativeJars.append((dest, lib.extract?.exclude ?? ["META-INF/"]))
            }
        }

        progress(InstallProgress(stage: "下载依赖库", done: 0, total: libraryItems.count))
        var lastTick = 0
        let failures = await Downloader.batch(libraryItems, concurrency: 6) { done, total in
            if done - lastTick >= 5 || done == total {
                lastTick = done
                progress(InstallProgress(stage: "下载依赖库", done: done, total: total))
            }
        }
        if failures > 0 {
            NSLog("[PCL] 有 \(failures) 个依赖库下载失败，通常是网络或镜像问题")
        }

        // 4. natives 解压
        if !nativeJars.isEmpty {
            progress(InstallProgress(stage: "解压 natives", done: 0, total: nativeJars.count))
            for (idx, pair) in nativeJars.enumerated() {
                if fm.fileExists(atPath: pair.0.path) {
                    try? Zip.extract(archive: pair.0, into: nativesDir, excluding: pair.1)
                }
                progress(InstallProgress(stage: "解压 natives", done: idx + 1, total: nativeJars.count))
            }
        }

        // 5. 资源文件
        if installAssets, let index = detail.assetIndex {
            try await installAssetsFiles(index: index, progress: progress)
        }

        return (classpath + [clientJar], jsonPath)
    }

    private func installAssetsFiles(index: VersionDetail.AssetIndexInfo,
                                    progress: @escaping (InstallProgress) -> Void) async throws {
        let fm = FileManager.default
        let indexesDir = assetsRoot.appendingPathComponent("indexes", isDirectory: true)
        let objectsDir = assetsRoot.appendingPathComponent("objects", isDirectory: true)
        try fm.createDirectory(at: indexesDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: objectsDir, withIntermediateDirectories: true)

        progress(InstallProgress(stage: "获取资源索引"))
        let indexData = try await Downloader.data(URL(string: index.url)!)
        let indexPath = indexesDir.appendingPathComponent("\(index.id).json")
        try indexData.write(to: indexPath, options: .atomic)

        let parsed = try JSONDecoder().decode(AssetIndexFile.self, from: indexData)

        // 同一个 hash 只下一次
        var seen = Set<String>()
        var items: [Downloader.Item] = []
        for (_, obj) in parsed.objects {
            guard !seen.contains(obj.hash) else { continue }
            seen.insert(obj.hash)
            let prefix = String(obj.hash.prefix(2))
            let dest = objectsDir.appendingPathComponent(prefix)
                .appendingPathComponent(obj.hash)
            items.append(.init(url: Self.resourcesBase.appendingPathComponent("\(prefix)/\(obj.hash)"),

                               dest: dest,
                               sha1: obj.hash))
        }

        progress(InstallProgress(stage: "下载资源文件", done: 0, total: items.count))
        var lastTick = 0
        _ = await Downloader.batch(items, concurrency: 8) { done, total in
            if done - lastTick >= 50 || done == total {
                lastTick = done
                progress(InstallProgress(stage: "下载资源文件", done: done, total: total))
            }
        }
    }
}
