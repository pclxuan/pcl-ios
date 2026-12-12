import SwiftUI

struct InstanceView: View {
    @EnvironmentObject var store: InstanceStore
    @EnvironmentObject var app: AppState
    @State private var showCreate = false

    var body: some View {
        NavigationView {
            List {
                Section {
                    ForEach(store.instances) { inst in
                        Button {
                            store.selectedId = inst.id
                        } label: {
                            HStack(spacing: 12) {
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(PCLTheme.accent.opacity(0.14))
                                    .frame(width: 34, height: 34)
                                    .overlay(
                                        Image(systemName: "cube.fill")
                                            .font(.system(size: 15))
                                            .foregroundColor(PCLTheme.accent)
                                    )
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(inst.name)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundColor(.primary)
                                    Text(inst.subtitle)
                                        .font(.system(size: 12))
                                        .foregroundColor(PCLTheme.textSub)
                                }
                                Spacer()
                                if store.selectedId == inst.id {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundColor(PCLTheme.accent)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .onDelete { indexSet in
                        for i in indexSet { store.delete(store.instances[i]) }
                    }
                } header: {
                    SectionTitle(text: "实例（左滑删除）")
                } footer: {
                    Text("实例目录位于「文件」App → 我的 iPhone → PCL → instances")
                        .font(.system(size: 11))
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("实例")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showCreate = true } label: {
                        Image(systemName: "plus.circle.fill")
                    }
                }
            }
            .sheet(isPresented: $showCreate) {
                CreateInstanceView()
                    .environmentObject(store)
            }
        }
        .navigationViewStyle(.stack)
    }
}

struct CreateInstanceView: View {
    @EnvironmentObject var store: InstanceStore
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var version = "1.20.1"
    @State private var loader: ModLoader = .fabric
    @State private var loaderVersion = ""

    private let presets = ["1.21.4", "1.21.1", "1.20.1", "1.20.4", "1.19.2", "1.18.2", "1.16.5", "1.12.2", "1.8.9"]

    var body: some View {
        NavigationView {
            Form {
                Section("基本信息") {
                    TextField("实例名称", text: $name)
                    TextField("游戏版本", text: $version)
                }
                Section("常用版本") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(presets, id: \.self) { v in
                                Button(v) { version = v }
                                    .font(.system(size: 13, weight: .medium))
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(
                                        Capsule().fill(version == v
                                                       ? PCLTheme.accent.opacity(0.15)
                                                       : Color.secondary.opacity(0.10))
                                    )
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                }
                Section("加载器") {
                    Picker("类型", selection: $loader) {
                        ForEach(ModLoader.allCases) { Text($0.display).tag($0) }
                    }
                    if loader != .vanilla {
                        TextField("加载器版本（留空取最新）", text: $loaderVersion)
                    }
                }
            }
            .navigationTitle("新建实例")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("创建") {
                        _ = store.create(name: name, version: version,
                                         loader: loader, loaderVersion: loaderVersion)
                        dismiss()
                    }
                    .disabled(version.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}