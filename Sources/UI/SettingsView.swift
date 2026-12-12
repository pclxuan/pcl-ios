import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: InstanceStore

    var body: some View {
        NavigationView {
            Form {
                Section {
                    if let acc = app.account {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(acc.name).font(.system(size: 15, weight: .semibold))
                                Text("正版登录 · \(acc.uuid.prefix(8))…")
                                    .font(.system(size: 11))
                                    .foregroundColor(PCLTheme.textSub)
                            }
                            Spacer()
                            Button("退出") { app.logout() }
                                .foregroundColor(.red)
                        }
                    } else {
                        Button {
                            Task { await app.startMSLogin() }
                        } label: {
                            HStack {
                                Image(systemName: "person.badge.key.fill")
                                Text("微软账号登录")
                                Spacer()
                            }
                        }
                        TextField("离线玩家名", text: $app.settings.playerName)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                    }
                } header: {
                    Text("账号")
                } footer: {
                    if let code = app.deviceCode {
                        Text("浏览器里打开 \(code.verificationURI)，输入代码 \(code.userCode) 完成登录。")
                            .font(.system(size: 11))
                    } else {
                        Text("不登录即为离线模式。与电脑版 PCL 用同一个名字时，服务器里是同一个存档身份。")
                            .font(.system(size: 11))
                    }
                }

                Section("性能") {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("最大内存")
                            Spacer()
                            Text("\(app.settings.memoryMB) MB")
                                .foregroundColor(PCLTheme.textSub)
                        }
                        Slider(value: Binding(
                            get: { Double(app.settings.memoryMB) },
                            set: { app.settings.memoryMB = Int($0 / 256) * 256 }
                        ), in: 512...6144, step: 256)
                        .tint(PCLTheme.accent)
                    }
                    Stepper("渲染距离 \(app.settings.renderDistance) 区块",
                            value: $app.settings.renderDistance, in: 2...32)
                }

                Section("联机") {
                    Toggle("启动时自动发现局域网世界",
                           isOn: $app.settings.autoEnableLANDiscovery)
                        .tint(PCLTheme.accent)
                }

                Section("高级") {
                    TextField("附加 JVM 参数", text: $app.settings.jvmArgs)
                        .font(.system(size: 13, design: .monospaced))
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                }

                Section("内核状态") {
                    HStack {
                        Text("Amethyst OpenJDK")
                        Spacer()
                        Text(app.core.isAvailable ? "已就绪" : "未接入")
                            .foregroundColor(app.core.isAvailable ? .green : .orange)
                    }
                    if let reason = app.core.unavailableReason {
                        Text(reason)
                            .font(.system(size: 11))
                            .foregroundColor(PCLTheme.textSub)
                    }
                    Text("Java 运行时与游戏资源已打包在 App 内部，无需另外安装")
                        .font(.system(size: 11))
                        .foregroundColor(PCLTheme.textSub)
                }

                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("本软件是第三方基于 PCL 源码独立进行的二次创作，与 PCL 官方无关。")
                            .font(.system(size: 12))
                        Text("原作者：龙腾猫跃（Meloong）")
                            .font(.system(size: 12, weight: .semibold))
                        Text("二创作者 / iOS 版作者：灰色专辑")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(PCLTheme.accent)
                        Link("支持原作者 → afdian.net/a/Meloong",
                             destination: URL(string: "https://afdian.net/a/Meloong")!)
                            .font(.system(size: 12))
                        Text("本工程遵循 PCL 存储库合理使用指南，源码公开。界面主色相为蓝色。")
                            .font(.system(size: 11))
                            .foregroundColor(PCLTheme.textSub)
                        Text("PCL-iOS v1.3 · 二创作者：灰色专辑 · 仅供自签个人使用，不得上架或倒卖")
                            .font(.system(size: 11))
                            .foregroundColor(PCLTheme.textSub)
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("关于")
                }
            }
            .navigationTitle("设置")
        }
        .navigationViewStyle(.stack)
    }
}
