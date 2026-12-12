import Foundation

#if canImport(AmethystCore)
import AmethystCore

/// 接了 Amethyst 内核之后的真实实现。
/// 前提：把 Amethyst（https://github.com/AngelAuraMC/Amethyst-iOS，GPL-3.0）
/// 的内核编成 AmethystCore.xcframework 并拖进本工程，模块名保持 AmethystCore。
final class AmethystHost: JVMHost {

    var isReady: Bool { true }

    func launch(_ spec: LaunchSpec) async throws {
        // Amethyst 内核暴露的入口（按其 Objective-C 桥头文件填写）
        let argv: [String] = spec.jvmArgs
            + [spec.mainClass]
            + spec.gameArgs
        try await AmethystBridge.launchJVM(
            javaHome: (spec.javaExecutable as NSString).deletingLastPathComponent,
            arguments: argv,
            workingDirectory: spec.workingDirectory.path,
            environment: spec.environment
        )
    }
}

#endif

/// 没接内核时用一个占位实现，保证工程永远能编译、UI 能跑
final class StubHost: JVMHost {
    var isReady: Bool { false }
    func launch(_ spec: LaunchSpec) async throws { throw LaunchError.coreMissing }
}

enum HostBootstrap {
    static func register() {
        #if canImport(AmethystCore)
        JVMHostRegistry.host = AmethystHost()
        #else
        JVMHostRegistry.host = StubHost()
        #endif
    }
}