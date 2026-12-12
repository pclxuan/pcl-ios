import SwiftUI
import UIKit

/// 把 PCL 的 SwiftUI 界面挂到 Amethyst 的 window 上。
/// 由 Objective-C 的 SceneDelegate 调用（替换它原本的 launchInitialViewController）。
@_cdecl("PCL_launchInitialViewController")
public func PCL_launchInitialViewController(_ window: UIWindow) {
    DispatchQueue.main.async {
        installPCLUI(window)
    }
}

private func installPCLUI(_ window: UIWindow) {
    // 游戏根目录交给 Amethyst 的 GAME_DIR，这样版本文件、libraries、assets 都在它认识的位置
    let dir = PCL_gameDir()
    if !dir.isEmpty {
        Paths.mcRoot = URL(fileURLWithPath: dir)
        NSLog("[PCL] GAME_DIR = %@", dir)
    }

    // 用 Amethyst 既有的启动链做内核
    JVMHostRegistry.host = JVMHostRegistry.fallback

    let app = AppState.shared
    let root = RootView()
        .environmentObject(app)
        .environmentObject(app.store)
        .environmentObject(app.installer)
        .environmentObject(app.lan)

    let host = UIHostingController(rootView: root)
    window.rootViewController = host
    window.makeKeyAndVisible()
}

/// 内核适配：不自己拉 JVM，而是把版本 JSON 交给 Amethyst 的
/// UIKit_launchMinecraftSurfaceVC，由它完成 JVM 启动、Metal 渲染、触屏 HUD
final class AmethystGLHost: JVMHost {

    var isReady: Bool { true }

    func launch(_ spec: LaunchSpec) async throws {
        guard let data = spec.metadataJSON,
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw LaunchError.versionJSONMissing
        }
        // 优先用版本目录名（Amethyst 就是按 versions/<名字> 找文件的），
        // JSON 里的 id 可能是 fabric-loader-xxx 之类，跟目录名对不上
        var versionId = spec.versionId
        if versionId.isEmpty { versionId = (obj["id"] as? String) ?? "" }
        guard !versionId.isEmpty else { throw LaunchError.badVersionJSON }
        let meta = (obj as NSDictionary) as! [AnyHashable: Any]
        let code = PCL_startMinecraft(versionId, meta)
        if code != 0 {
            NSLog("[PCL] PCL_startMinecraft 返回 %d (versionId=%@)", code, versionId)
            throw LaunchError.coreLaunchFailed(Int(code))
        }
    }
}
