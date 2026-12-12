import SwiftUI

struct DownloadView: View {
    @EnvironmentObject var store: InstanceStore
    @EnvironmentObject var app: AppState

    @State private var query = ""
    @State private var kind: Kind = .mod
    @State private var results: [ModrinthProject] = []
    @State private var loading = false
    @State private var error: String?
    @State private var picked: ModrinthProject?

    enum Kind: String, CaseIterable, Identifiable {
        case mod, modpack, shader
        var id: String { rawValue }
        var display: String {
            switch self {
            case .mod:     return "Mod"
            case .modpack: return "整合包"
            case .shader:  return "光影"
            }
        }
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                searchBar
                Picker("", selection: $kind) {
                    ForEach(Kind.allCases) { Text($0.display).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)

                if let error {
                    Text(error)
                        .font(.system(size: 13))
                        .foregroundColor(.red)
                        .padding()
                    Spacer()
                } else if loading {
                    Spacer(); ProgressView("搜索中…"); Spacer()
                } else if results.isEmpty {
                    Spacer()
                    Text("输入关键词后回车搜索，例如 sodium、iris")
                        .font(.system(size: 13))
                        .foregroundColor(PCLTheme.textSub)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(results) { item in
                                Button { picked = item } label: { row(item) }
                                    .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 96)
                    }
                }
            }
            .navigationBarHidden(true)
            .sheet(item: $picked) { item in
                VersionPickerView(project: item, kind: kind)
                    .environmentObject(store)
                    .environmentObject(app)
            }
        }
        .navigationViewStyle(.stack)
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundColor(PCLTheme.textSub)
            TextField("搜索 Modrinth", text: $query)
                .submitLabel(.search)
                .onSubmit { search() }
            if !query.isEmpty {
                Button { query = ""; results = [] } label: {
                    Image(systemName: "xmark.circle.fill").foregroundColor(PCLTheme.textSub)
                }
            }
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 11).fill(PCLTheme.card))
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func row(_ item: ModrinthProject) -> some View {
        HStack(alignment: .top, spacing: 12) {
            AsyncImage(url: item.icon_url.flatMap(URL.init)) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    RoundedRectangle(cornerRadius: 8).fill(PCLTheme.accent.opacity(0.10))
                }
            }
            .frame(width: 46, height: 46)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.primary)
                Text(item.description)
                    .font(.system(size: 12))
                    .foregroundColor(PCLTheme.textSub)
                    .lineLimit(2)
                Text("↓ \(formatted(item.downloads))")
                    .font(.system(size: 11))
                    .foregroundColor(PCLTheme.textSub)
            }
            Spacer()
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 13).fill(PCLTheme.card))
    }

    private func search() {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        loading = true; error = nil
        let ver = store.selected?.versionId
        let loaderName: String? = {
            guard let l = store.selected?.loader, l != .vanilla else { return nil }
            return l.rawValue
        }()
        Task {
            defer { loading = false }
            do {
                let hits = try await ModrinthAPI.search(
                    q,
                    projectType: kind.rawValue,
                    gameVersion: ver,
                    loader: kind == .mod ? loaderName : nil
                )
                await MainActor.run { results = hits }
            } catch {
                await MainActor.run { self.error = error.localizedDescription }
            }
        }
    }

    private func formatted(_ n: Int) -> String {
        n > 1_000_000 ? String(format: "%.1fM", Double(n) / 1_000_000)
        : n > 1000 ? "\(n / 1000)K" : "\(n)"
    }
}

// MARK: - 版本选择与下载

struct VersionPickerView: View {
    @EnvironmentObject var store: InstanceStore
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss

    let project: ModrinthProject
    let kind: DownloadView.Kind

    @State private var versions: [ModrinthVersion] = []
    @State private var loading = true
    @State private var busyId: String?

    var body: some View {
        NavigationView {
            List {
                Section {
                    Text(project.description)
                        .font(.system(size: 13))
                        .foregroundColor(PCLTheme.textSub)
                } header: { Text(project.title) }

                Section("版本（匹配当前实例）") {
                    if loading {
                        HStack { ProgressView(); Text("加载中…") }
                    } else if versions.isEmpty {
                        Text("没有匹配当前实例版本/加载器的文件")
                            .font(.system(size: 13))
                            .foregroundColor(PCLTheme.textSub)
                    } else {
                        ForEach(versions, id: \.id) { v in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(v.name).font(.system(size: 14, weight: .medium))
                                    Text("\(v.version_number) · \(v.loaders.joined(separator: "/"))")
                                        .font(.system(size: 11))
                                        .foregroundColor(PCLTheme.textSub)
                                }
                                Spacer()
                                if busyId == v.id {
                                    ProgressView()
                                } else {
                                    Button("下载") { download(v) }
                                        .font(.system(size: 13, weight: .semibold))
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("选择版本")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .task { await load() }
        }
        .navigationViewStyle(.stack)
    }

    private func load() async {
        loading = true
        defer { loading = false }
        let inst = store.selected
        let loader: String? = {
            guard let l = inst?.loader, l != .vanilla else {
                return kind == .shader ? "iris" : nil
            }
            return l.rawValue
        }()
        versions = (try? await ModrinthAPI.versions(
            projectId: project.project_id,
            gameVersion: inst?.versionId,
            loader: kind == .mod ? loader : nil)) ?? []
    }

    private func download(_ v: ModrinthVersion) {
        guard let inst = store.selected else {
            app.flash("请先在「实例」页选择一个实例")
            return
        }
        busyId = v.id
        let dir: URL = {
            switch kind {
            case .shader: return store.instDir(inst).appendingPathComponent("shaderpacks")
            case .modpack: return store.instDir(inst)
            case .mod: return store.modsDir(inst)
            }
        }()
        Task {
            do {
                let path = try await ModrinthAPI.download(v, to: dir)
                await MainActor.run {
                    busyId = nil
                    app.flash("已下载到 \(path.lastPathComponent)")
                }
            } catch {
                await MainActor.run {
                    busyId = nil
                    app.flash("下载失败：\(error.localizedDescription)")
                }
            }
        }
    }
}