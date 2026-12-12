import Foundation
import CryptoKit

/// 一组可直接交给 JVM 的启动参数
struct LaunchSpec {
    var javaExecutable: String
    var jvmArgs: [String]
    var classpath: [URL]
    var mainClass: String
    var gameArgs: [String]
    var workingDirectory: URL
    var environment: [String: String]
    /// 原始版本 JSON，Amethyst 内核的 UIKit_launchMinecraftSurfaceVC 需要它
    var metadataJSON: Data? = nil
    /// 版本目录名（versions/ 下的文件夹名），Amethyst 靠它定位游戏文件
    var versionId: String = ""
}

/// 按 Mojang 的 version json 拼装启动参数（与 PCL 的拼装思路一致）
enum LaunchBuilder {

    static func build(detail: VersionDetail,
                      instance: Instance,
                      settings: GlobalSettings,
                      account: MSAuth.Account?,
                      nativesDir: URL,
                      gameDir: URL,
                      assetsRoot: URL,
                      runtimeDir: URL,
                      join: LANWorld?) -> LaunchSpec {

        let classpath = classpathURLs(detail: detail, gameDir: gameDir)
        let cpString = classpath.map(\.path).joined(separator: ":")

        let userName = account?.name ?? settings.playerName
        let uuid = account?.uuid ?? OfflineUUID.forName(settings.playerName)
        let token = account?.accessToken ?? "0"

        var context: [String: String] = [
            "auth_player_name": userName,
            "version_name": detail.id,
            "game_directory": gameDir.path,
            "assets_root": assetsRoot.path,
            "assets_index_name": detail.assetIndex?.id ?? detail.assets ?? detail.id,
            "auth_uuid": uuid,
            "auth_access_token": token,
            "auth_session": token,
            "clientid": "",
            "auth_xuid": account?.xuid ?? "",
            "user_type": account == nil ? "legacy" : "msa",
            "version_type": detail.type ?? "release",
            "natives_directory": nativesDir.path,
            "launcher_name": "PCL-iOS",
            "launcher_version": "0.2.0",
            "classpath": cpString,
            "classpath_separator": ":",
            "resolution_width": "1280",
            "resolution_height": "720",
            "user_properties": "{}",
            "game_assets": assetsRoot.path
        ]
        context["library_directory"] = gameDir.appendingPathComponent("libraries").path

        // JVM 参数
        var jvmArgs: [String] = []
        if let list = detail.arguments?.jvm {
            jvmArgs = RuleEvaluator.expand(list, context: context)
        }
        // 去掉会覆盖 classpath 的旧式写法，统一由我们补
        jvmArgs.removeAll { $0 == "-cp" || $0 == "-classpath" }
        if let cpIndex = jvmArgs.firstIndex(of: "-Djava.class.path=\(cpString)") {
            jvmArgs.remove(at: cpIndex)
        }
        jvmArgs.removeAll { $0.hasPrefix("-Djava.class.path=") }
        jvmArgs.removeAll { $0.hasPrefix("-Djava.library.path=") }
        jvmArgs.removeAll { $0.hasPrefix("-Xmx") || $0.hasPrefix("-Xms") }
        // iOS 上由内核管理主线程与内存，去掉桌面专用的启动参数
        jvmArgs.removeAll { $0 == "-XstartOnFirstThread" || $0 == "-XX:+UseG1GC" }

        var finalJVM = [
            "-Xmx\(settings.memoryMB)M",
            "-Xms512M",
            "-Djava.library.path=\(nativesDir.path)",
            "-Dorg.lwjgl.librarypath=\(nativesDir.path)",
            "-Dfile.encoding=UTF-8",
            "-Duser.home=\(gameDir.path)",
            "-Dminecraft.launcher.brand=PCL-iOS",
            "-Dminecraft.launcher.version=0.2.0",
            "-Dfml.ignoreInvalidMinecraftCertificates=true",
            "-Dfml.ignorePatchDiscrepancies=true"
        ]
        finalJVM.append(contentsOf: settings.jvmArgs
            .split(separator: " ")
            .map(String.init)
            .filter { !$0.isEmpty })
        finalJVM.append(contentsOf: jvmArgs.filter { !$0.hasPrefix("-Djava.library.path=") })
        finalJVM.append(contentsOf: ["-cp", cpString])

        // 游戏参数
        var gameArgs: [String] = []
        if let list = detail.arguments?.game {
            gameArgs = RuleEvaluator.expand(list, context: context)
        } else if let legacy = detail.minecraftArguments {
            gameArgs = RuleEvaluator.substitute(legacy, context)
                .split(separator: " ")
                .map(String.init)
        }
        if let join {
            gameArgs += ["--server", join.host, "--port", "\(join.port)"]
        }

        return LaunchSpec(
            javaExecutable: runtimeDir.appendingPathComponent("bin/java").path,
            jvmArgs: finalJVM,
            classpath: classpath,
            mainClass: detail.mainClass,
            gameArgs: gameArgs,
            workingDirectory: gameDir,
            environment: [
                "HOME": gameDir.path,
                "TMPDIR": NSTemporaryDirectory(),
                "PATH": runtimeDir.appendingPathComponent("bin").path
            ],
            metadataJSON: try? Data(contentsOf: gameDir.appendingPathComponent("\(detail.id).json")),
            versionId: instance.versionId
        )
    }

    /// 从版本 JSON 复现 classpath（libraries/*.jar + client.jar）
    static func classpathURLs(detail: VersionDetail, gameDir: URL) -> [URL] {
        let libsRoot = Paths.librariesDir
        var urls: [URL] = []
        for lib in detail.libraries where RuleEvaluator.allowed(lib) {
            guard let artifact = lib.downloads?.artifact, let path = artifact.path else { continue }
            urls.append(libsRoot.appendingPathComponent(path))
        }
        urls.append(gameDir.appendingPathComponent("\(detail.id).jar"))
        return urls
    }
}

enum OfflineUUID {
    /// 等价 Java 的 UUID.nameUUIDFromBytes("OfflinePlayer:<name>")
    static func forName(_ name: String) -> String {
        var hash = [UInt8](repeating: 0, count: 16)
        // 用 CryptoKit MD5 保证与 Java 完全一致
        let digest = InsecureMD5.hash("OfflinePlayer:\(name)")
        for i in 0..<16 { hash[i] = digest[i] }
        hash[6] = (hash[6] & 0x0F) | 0x30
        hash[8] = (hash[8] & 0x3F) | 0x80
        let hex = hash.map { String(format: "%02x", $0) }.joined()
        let c = Array(hex)
        return "\(String(c[0..<8]))-\(String(c[8..<12]))-\(String(c[12..<16]))-\(String(c[16..<20]))-\(String(c[20..<32]))"
    }
}

enum InsecureMD5 {
    static func hash(_ s: String) -> [UInt8] {
        Array(Insecure.MD5.hash(data: Data(s.utf8)))
    }
}
