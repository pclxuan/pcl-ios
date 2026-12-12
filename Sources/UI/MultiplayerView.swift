import SwiftUI

struct MultiplayerView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: InstanceStore

    @State private var manualHost = ""
    @State private var manualPort = "25565"
    @State private var statuses: [String: ServerStatus] = [:]
    @State private var manualStatus: ServerStatus?
    @State private var manualError: String?
    @State private var probing = false

    private var lan: LANDiscovery { app.lan }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header

                    PCLCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Toggle(isOn: Binding(
                                get: { lan.isRunning },
                                set: { on in
                                    if on { lan.start() } else { lan.stop() }
                                }
                            )) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("自动发现局域网世界")
                                        .font(.system(size: 15, weight: .semibold))
                                    Text("监听 224.0.2.60:4445 广播")
                                        .font(.system(size: 12))
                                        .foregroundColor(PCLTheme.textSub)
                                }
                            }
                            .tint(PCLTheme.accent)
                        }
                    }

                    SectionTitle(text: "局域网世界")

                    if lan.worlds.isEmpty {
                        PCLCard {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("暂未发现")
                                    .font(.system(size: 15, weight: .semibold))
                                Text("电脑上用 PCL 启动游戏 → 按 ESC → 对局域网开放 → 手机连同一个 WiFi，这里会自动出现。")
                                    .font(.system(size: 12))
                                    .foregroundColor(PCLTheme.textSub)
                            }
                        }
                    } else {
                        ForEach(lan.worlds) { world in
                            worldRow(world)
                        }
                    }

                    SectionTitle(text: "手动连接")

                    PCLCard {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                TextField("服务器地址 / 内网 IP", text: $manualHost)
                                    .textFieldStyle(.roundedBorder)
                                    .autocapitalization(.none)
                                    .disableAutocorrection(true)
                                TextField("端口", text: $manualPort)
                                    .textFieldStyle(.roundedBorder)
                                    .keyboardType(.numberPad)
                                    .frame(width: 84)
                            }
                            HStack(spacing: 10) {
                                Button("测试连接") { probeManual() }
                                    .font(.system(size: 14, weight: .semibold))
                                    .disabled(probing || manualHost.isEmpty)
                                if probing { ProgressView() }
                            }

                            if let s = manualStatus {
                                Divider()
                                statusView(s)
                                Button("加入这个世界") { join(host: manualHost, port: UInt16(manualPort) ?? 25565, motd: s.motd) }
                                    .buttonStyle(PCLButtonStyle())
                            }
                            if let e = manualError {
                                Text(e).font(.system(size: 12)).foregroundColor(.red)
                            }
                        }
                    }

                    Text("跨网络联机：电脑和手机各装一个 EasyTier / Tailscale，加入同一虚拟局域网后，这里填对方的内网 IP 即可。PCL 自带的 EasyTier 入口可以直接用。")
                        .font(.system(size: 11))
                        .foregroundColor(PCLTheme.textSub)
                        .padding(.horizontal, 4)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 96)
            }
            .background(PCLTheme.bg)
            .navigationBarHidden(true)
            .onAppear {
                for world in lan.worlds { ping(world) }
            }
            .onChange(of: lan.worlds) { worlds in
                for world in worlds where statuses[world.id] == nil { ping(world) }
            }
        }
        .navigationViewStyle(.stack)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("联机").font(.system(size: 30, weight: .bold))
            Text("与电脑版 PCL 启动的世界联机")
                .font(.system(size: 13))
                .foregroundColor(PCLTheme.textSub)
        }
        .padding(.top, 18)
    }

    private func worldRow(_ world: LANWorld) -> some View {
        PCLCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(world.motd.isEmpty ? "未命名世界" : world.motd)
                            .font(.system(size: 15, weight: .semibold))
                            .lineLimit(1)
                        Text(world.address)
                            .font(.system(size: 12))
                            .foregroundColor(PCLTheme.textSub)
                    }
                    Spacer()
                    if let s = statuses[world.id] {
                        Text("\(s.latencyMs)ms")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(s.latencyMs < 80 ? .green : (s.latencyMs < 200 ? .orange : .red))
                    } else {
                        ProgressView()
                    }
                }
                if let s = statuses[world.id] {
                    Text("\(s.versionName) · 玩家 \(s.playerText)")
                        .font(.system(size: 11))
                        .foregroundColor(PCLTheme.textSub)
                }
                Button("加入") {
                    join(host: world.host, port: world.port, motd: world.motd)
                }
                .buttonStyle(PCLButtonStyle())
            }
        }
    }

    private func statusView(_ s: ServerStatus) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(s.motd.replacingOccurrences(of: "\n", with: " ")).font(.system(size: 13, weight: .medium))
            Text("\(s.versionName) · 协议 \(s.protocolNumber) · 玩家 \(s.playerText) · \(s.latencyMs)ms")
                .font(.system(size: 11))
                .foregroundColor(PCLTheme.textSub)
        }
    }

    private func ping(_ world: LANWorld) {
        Task {
            let s = try? await ServerPing.ping(host: world.host, port: world.port)
            await MainActor.run {
                if let s { statuses[world.id] = s }
            }
        }
    }

    private func probeManual() {
        probing = true; manualError = nil; manualStatus = nil
        let port = UInt16(manualPort) ?? 25565
        let host = manualHost.trimmingCharacters(in: .whitespaces)
        Task {
            defer { Task { @MainActor in probing = false } }
            do {
                let s = try await ServerPing.ping(host: host, port: port)
                await MainActor.run { manualStatus = s }
            } catch {
                await MainActor.run { manualError = error.localizedDescription }
            }
        }
    }

    private func join(host: String, port: UInt16, motd: String) {
        guard let inst = store.selected else {
            app.flash("请先在「实例」页选择一个实例")
            return
        }
        let world = LANWorld(host: host, port: port, motd: motd)
        Task { await app.join(world: world, using: inst) }
    }
}