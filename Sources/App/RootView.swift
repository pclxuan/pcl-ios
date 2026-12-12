import SwiftUI

/// 根视图：五页底栏。
/// 独立构建由 PCLiOSApp 挂载；并入 Amethyst 后由 PCL_launchInitialViewController 挂到它的 window 上。
struct RootView: View {
    @EnvironmentObject var app: AppState
    @State private var tab: Tab = .home

    enum Tab: Hashable { case home, instance, download, lan, settings }

    var body: some View {
        ZStack(alignment: .bottom) {
            PCLTheme.bg.ignoresSafeArea()

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            bottomBar
        }
        .overlay(alignment: .top) {
            if let toast = app.toast {
                Text(toast)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(Color.black.opacity(0.82)))
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: app.toast)
        .onAppear {
            if app.settings.autoEnableLANDiscovery { app.lan.start() }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .home:     HomeView()
        case .instance: InstanceView()
        case .download: DownloadView()
        case .lan:      MultiplayerView()
        case .settings: SettingsView()
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 0) {
            barItem(.home, "启动", "house.fill")
            barItem(.instance, "实例", "square.stack.3d.up.fill")
            barItem(.download, "下载", "arrow.down.circle.fill")
            barItem(.lan, "联机", "wifi")
            barItem(.settings, "设置", "gearshape.fill")
        }
        .padding(.top, 8)
        .padding(.bottom, 4)
        .background(
            PCLTheme.card
                .ignoresSafeArea(edges: .bottom)
                .shadow(color: .black.opacity(0.06), radius: 8, y: -2)
        )
    }

    private func barItem(_ item: Tab, _ title: String, _ icon: String) -> some View {
        Button {
            tab = item
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .medium))
                Text(title).font(.system(size: 10, weight: .medium))
            }
            .foregroundColor(tab == item ? PCLTheme.accent : Color.secondary)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}