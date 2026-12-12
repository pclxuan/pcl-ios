import Foundation
import Darwin

/// 判断内核是否真的在包里：pcl_bridge.m 只有并入 Amethyst 构建时才会被链接，
/// 所以能找到 PCL_startMinecraft 这个符号，就说明内核一定在。
/// 这比依赖运行时注册的 host 可靠——注册可能发生在界面渲染之后，
/// 甚至因静态库副本导致读到另一份 nil，界面就会一直假装「未接入」。
private func pclCoreLinked() -> Bool {
    return dlsym(UnsafeMutableRawPointer(bitPattern: -2), "PCL_startMinecraft") != nil
}

/// 原生内核桥：真正在 iOS 上拉起 OpenJDK 并进入游戏
/// 由 Amethyst（PojavLauncher iOS 分支）的内核实现，见 Sources/Game/AmethystHost.swift
protocol JVMHost: AnyObject {
    var isReady: Bool { get }
    func launch(_ spec: LaunchSpec) async throws
}

enum JVMHostRegistry {
    // 必须强引用：AmethystGLHost 是临时创建后注册的，weak 会在注册完立刻被释放，
    // 导致界面永远显示「内核未接入」。
    static var host: JVMHost?
    static let fallback = AmethystGLHost()
}

enum LaunchError: LocalizedError {
    case coreMissing
    case runtimeMissing
    case notInstalled
    case versionJSONMissing
    case badVersionJSON
    case coreLaunchFailed(Int)

    var errorDescription: String? {
        switch self {
        case .coreMissing:        return "尚未接入游戏内核（OpenJDK + Metal 层）"
        case .runtimeMissing:     return "缺少 iOS 版 Java 运行时"
        case .notInstalled:       return "该实例还没装游戏文件，先在实例页点「安装」"
        case .versionJSONMissing: return "版本 JSON 丢失，请重新安装"
        case .badVersionJSON:     return "版本 JSON 里没有可用的版本号，请重新安装"
        case .coreLaunchFailed(let code):
            return "内核拒绝启动（错误码 \(code)）：版本文件可能不完整，请重新安装该实例"
        }
    }
}

protocol GameCore {
    var isAvailable: Bool { get }
    var unavailableReason: String? { get }
    func launch(instance: Instance, settings: GlobalSettings, account: MSAuth.Account?, join: LANWorld?) async throws
}

final class AmethystCore: GameCore {

    // MARK: - 可用性

    /// 并入 Amethyst 后由 PCLAmethystAdapter 注册真实 host；
    /// 独立构建时 runtime 目录里没有 bin/java，这里会一直是 false。
    var isAvailable: Bool {
        if JVMHostRegistry.host?.isReady == true { return true }
        return pclCoreLinked()
    }

    var unavailableReason: String? {
        if isAvailable { return nil }
        return "内核未接入：需要并入 Amethyst 工程构建（见 docs/合并Amethyst内核.md）"
    }

    var javaPath: URL { Paths.runtimeDir.appendingPathComponent("bin/java") }

    func launch(instance: Instance,
                settings: GlobalSettings,
                account: MSAuth.Account?,
                join: LANWorld?) async throws {
        guard isAvailable else { throw LaunchError.coreMissing }
        let host = JVMHostRegistry.host ?? JVMHostRegistry.fallback

        let versionDir = Paths.versionDir(instance.versionId)
        let jsonPath = versionDir.appendingPathComponent("\(instance.versionId).json")
        guard FileManager.default.fileExists(atPath: jsonPath.path) else {
            throw LaunchError.notInstalled
        }
        let jsonData = try Data(contentsOf: jsonPath)
        let detail = try JSONDecoder().decode(VersionDetail.self, from: jsonData)

        var spec = LaunchBuilder.build(
            detail: detail,
            instance: instance,
            settings: settings,
            account: account,
            nativesDir: Paths.mcRoot.appendingPathComponent("natives", isDirectory: true),
            gameDir: versionDir,
            assetsRoot: Paths.assetsDir,
            runtimeDir: Paths.runtimeDir,
            join: join
        )
        spec.metadataJSON = jsonData
        spec.versionId = instance.versionId
        try await host.launch(spec)
    }
}
