import Foundation
import Combine
import UIKit

/// 全局状态：设置 + 实例仓库 + 安装器 + 局域网发现 + 账号
@MainActor
final class AppState: ObservableObject {
    /// 全局单例：独立构建和并入 Amethyst 后共用一份状态
    static let shared = AppState()

    @Published var settings: GlobalSettings {
        didSet { persistSettings() }
    }
    @Published var toast: String?
    @Published var account: MSAuth.Account? {
        didSet { persistAccount() }
    }
    @Published var deviceCode: MSAuth.DeviceCode?

    let store: InstanceStore
    let lan = LANDiscovery()
    let installer = InstallManager()
    let core = AmethystCore()

    init() {
        store = InstanceStore()
        settings = Self.loadSettings()
        account = Self.loadAccount()
        HostBootstrap.register()
    }

    func flash(_ message: String) {
        toast = message
        Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if toast == message { toast = nil }
        }
    }

    // MARK: 启动 / 加入

    func launch(_ inst: Instance) async {
        guard installer.isInstalled(inst) else {
            flash("还没有游戏文件，先点「安装」")
            return
        }
        guard core.isAvailable else {
            flash(core.unavailableReason ?? "游戏内核尚未接入")
            return
        }
        let started = Date()
        do {
            try await core.launch(instance: inst, settings: settings, account: account, join: nil)
            store.markPlayed(inst, seconds: Date().timeIntervalSince(started))
        } catch {
            flash("启动失败：\(error.localizedDescription)")
        }
    }

    func join(world: LANWorld, using inst: Instance) async {
        guard installer.isInstalled(inst) else {
            flash("先给实例安装游戏文件再联机")
            return
        }
        guard core.isAvailable else {
            flash(core.unavailableReason ?? "游戏内核尚未接入")
            return
        }
        do {
            try await core.launch(instance: inst, settings: settings, account: account, join: world)
        } catch {
            flash("加入失败：\(error.localizedDescription)")
        }
    }

    // MARK: 登录

    func startMSLogin() async {
        do {
            let code = try await MSAuth.requestDeviceCode()
            deviceCode = code
            if let url = URL(string: code.verificationURI) {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            }
            let (token, refresh) = try await MSAuth.pollToken(code)
            let acc = try await MSAuth.loginMicrosoft(microsoftAccessToken: token, refreshToken: refresh)
            account = acc
            deviceCode = nil
            flash("已登录：\(acc.name)")
        } catch {
            deviceCode = nil
            flash(error.localizedDescription)
        }
    }

    func logout() {
        account = nil
        flash("已退出登录")
    }

    // MARK: 持久化

    private static func loadSettings() -> GlobalSettings {
        guard let data = try? Data(contentsOf: Paths.settingsFile),
              let s = try? JSONDecoder().decode(GlobalSettings.self, from: data) else {
            return .default
        }
        return s
    }

    private func persistSettings() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        try? data.write(to: Paths.settingsFile, options: .atomic)
    }

    private static func loadAccount() -> MSAuth.Account? {
        guard let data = try? Data(contentsOf: Paths.accountFile),
              let a = try? JSONDecoder().decode(MSAuth.Account.self, from: data) else { return nil }
        return a
    }

    private func persistAccount() {
        guard let account, let data = try? JSONEncoder().encode(account) else {
            try? FileManager.default.removeItem(at: Paths.accountFile)
            return
        }
        try? data.write(to: Paths.accountFile, options: .atomic)
    }
}
