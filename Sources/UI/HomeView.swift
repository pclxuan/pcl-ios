import SwiftUI

struct HomeView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: InstanceStore
    @EnvironmentObject var installer: InstallManager
    @State private var launching = false

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header

                    if let inst = store.selected {
                        launchCard(inst)
                        instanceStrip
                    } else {
                        emptyState
                    }

                    coreStatus
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 96)
            }
            .background(PCLTheme.bg)
            .navigationBarHidden(true)
        }
        .navigationViewStyle(.stack)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("启动").font(.system(size: 30, weight: .bold))
            Text(Date(), style: .date)
                .font(.system(size: 13))
                .foregroundColor(PCLTheme.textSub)
        }
        .padding(.top, 18)
    }

    private func launchCard(_ inst: Instance) -> some View {
        PCLCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(inst.name)
                            .font(.system(size: 21, weight: .bold))
                        Text(inst.subtitle)
                            .font(.system(size: 13))
                            .foregroundColor(PCLTheme.textSub)
                    }
                    Spacer()
                    Image(systemName: "cube.fill")
                        .font(.system(size: 26))
                        .foregroundColor(PCLTheme.accent.opacity(0.9))
                }

                HStack(spacing: 8) {
                    tag(inst.loader.display)
                    tag(inst.versionId)
                    if inst.totalPlaySeconds > 0 {
                        tag("累计 \(Int(inst.totalPlaySeconds / 60)) 分钟")
                    }
                }

                if !installer.isInstalled(inst) {
                    installBlock(inst)
                } else {
                    Button {
                        launching = true
                        Task {
                            await app.launch(inst)
                            launching = false
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if launching { ProgressView().tint(.white) }
                            Text(launching ? "启动中…" : "启动游戏")
                        }
                    }
                    .buttonStyle(PCLButtonStyle())
                    .disabled(launching)
                }
            }
        }
    }

    @ViewBuilder
    private func installBlock(_ inst: Instance) -> some View {
        if installer.running.contains(inst.id), let p = installer.progress(for: inst) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(p.description)
                        .font(.system(size: 12))
                        .foregroundColor(PCLTheme.textSub)
                    Spacer()
                    Text("\(Int(p.fraction * 100))%")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(PCLTheme.accent)
                }
                ProgressView(value: p.fraction)
                    .tint(PCLTheme.accent)
            }
        } else {
            Button {
                Task { await installer.install(inst) }
            } label: {
                Text("安装游戏文件（\(inst.versionId)）")
            }
            .buttonStyle(PCLButtonStyle(fill: PCLTheme.accentDark))
            if let err = installer.lastError[inst.id] {
                Text(err)
                    .font(.system(size: 11))
                    .foregroundColor(.red)
            }
        }
    }

    private var instanceStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(text: "全部实例")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(store.instances) { inst in
                        Button {
                            store.selectedId = inst.id
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(inst.name)
                                    .font(.system(size: 14, weight: .semibold))
                                    .lineLimit(1)
                                Text(inst.versionId)
                                    .font(.system(size: 11))
                                    .foregroundColor(PCLTheme.textSub)
                            }
                            .padding(12)
                            .frame(width: 132, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(store.selectedId == inst.id
                                          ? PCLTheme.accent.opacity(0.12)
                                          : PCLTheme.card)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(store.selectedId == inst.id ? PCLTheme.accent : .clear)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 2)
            }
        }
        .padding(.top, 4)
    }

    private var coreStatus: some View {
        Group {
            if let reason = app.core.unavailableReason {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("游戏内核未就绪")
                            .font(.system(size: 13, weight: .semibold))
                        Text(reason)
                            .font(.system(size: 12))
                            .foregroundColor(PCLTheme.textSub)
                    }
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.orange.opacity(0.10))
                )
            }
        }
    }

    private var emptyState: some View {
        PCLCard {
            VStack(alignment: .leading, spacing: 8) {
                Text("还没有实例")
                    .font(.system(size: 17, weight: .semibold))
                Text("去「实例」页新建一个，版本号例如 1.20.1，加载器可选 Fabric / Forge")
                    .font(.system(size: 13))
                    .foregroundColor(PCLTheme.textSub)
            }
        }
    }

    private func tag(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(PCLTheme.accent)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(PCLTheme.accent.opacity(0.10)))
    }
}