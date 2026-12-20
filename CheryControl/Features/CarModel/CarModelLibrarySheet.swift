import SwiftUI

/// 模型库：按当前车型自动匹配 / 已下载 / 全部云端模型 / 内置模型。
struct CarModelLibrarySheet: View {
    @ObservedObject var cloud: CarModelCloudStore
    let vehicleNames: [String]
    let activePackID: String?
    let onSelectBundled: (BundledCarModel) -> Void
    let onSelectCloud: (CloudPack) -> Void
    let onSelectInstalled: (InstalledModelPack) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var redistributableOnly = false

    /// 画廊传入的 activePackID 带前缀（"cloud:<id>" / "bundled:<id>"），这里拆出来比对。
    private var activeCloudID: String? {
        guard let activePackID, activePackID.hasPrefix("cloud:") else { return nil }
        return String(activePackID.dropFirst("cloud:".count))
    }

    private var activeBundledID: String? {
        guard let activePackID, activePackID.hasPrefix("bundled:") else { return nil }
        return String(activePackID.dropFirst("bundled:".count))
    }

    var body: some View {
        let theme = StudioTheme(scheme: colorScheme)
        NavigationStack {
            List {
                matchedSection(theme: theme)
                installedSection(theme: theme)
                cloudSection(theme: theme)
                bundledSection(theme: theme)
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(theme.background.ignoresSafeArea())
            .navigationTitle("3D 模型库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(theme.secondaryText)
                    }
                    .accessibilityLabel("关闭")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await cloud.refreshIndex() }
                    } label: {
                        if cloud.indexLoading {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .disabled(cloud.indexLoading)
                    .accessibilityLabel("刷新云端模型索引")
                }
            }
            .task {
                if cloud.index == nil {
                    await cloud.refreshIndex()
                }
            }
        }
    }

    // MARK: - Matched by vehicle

    @ViewBuilder
    private func matchedSection(theme: StudioTheme) -> some View {
        let matches = CarModelMatcher.rank(packs: cloud.packs, vehicleNames: vehicleNames)
        Section {
            if vehicleNames.isEmpty {
                Text("当前未选择车辆。绑定并选中车辆后，会按车型自动匹配车模与车漆预设。")
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)
            } else if cloud.index == nil {
                if cloud.indexLoading {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在获取云端模型索引…")
                            .font(.caption)
                            .foregroundStyle(theme.secondaryText)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(cloud.indexError ?? "云端模型索引尚未加载")
                            .font(.caption)
                            .foregroundStyle(theme.statusWarn)
                        Button("重新加载") {
                            Task { await cloud.refreshIndex() }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.accent)
                    }
                }
            } else if matches.isEmpty {
                Text("云端暂未收录「\(vehicleNames[0])」的模型，可从下方「全部云端模型」或「内置模型」中选择。")
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)
            } else {
                ForEach(matches) { match in
                    packRow(pack: match.pack, matchHint: match.matchedHint, theme: theme)
                }
            }
        } header: {
            Text(vehicleNames.isEmpty ? "按当前车型匹配" : "按当前车型匹配 · \(vehicleNames[0])")
        } footer: {
            if !matches.isEmpty {
                Text("点按模型即可下载并切换到 3D 预览；已下载的模型点「使用」立即切换。匹配方式：用车辆名称 / 官方车名与模型包 vehicleHints 归一化比对（忽略空格、大小写与符号），优先精确命中与可再分发许可。")
                    .font(.caption2)
            }
        }
    }

    // MARK: - Installed

    @ViewBuilder
    private func installedSection(theme: StudioTheme) -> some View {
        let items = cloud.installedList
        if !items.isEmpty {
            Section("已下载 · 离线可用（\(items.count)）") {
                ForEach(items) { item in
                    Button {
                        onSelectInstalled(item)
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(theme.tileSurface)
                                Image(systemName: "cube.fill")
                                    .foregroundStyle(theme.accent)
                            }
                            .frame(width: 52, height: 52)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(theme.primaryText)
                                Text("v\(item.version) · \(item.manifest.license?.name ?? "许可未标注") · 已校验并缓存在本机")
                                    .font(.caption2)
                                    .foregroundStyle(theme.secondaryText)
                                    .lineLimit(2)
                            }
                            Spacer(minLength: 6)
                            if activeCloudID == item.id {
                                Label("使用中", systemImage: "checkmark.circle.fill")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(theme.accent)
                            } else {
                                Text("使用")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(theme.accent, in: Capsule())
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - All cloud packs

    @ViewBuilder
    private func cloudSection(theme: StudioTheme) -> some View {
        let all = cloud.packs
        let filtered = all.filter { !redistributableOnly || !$0.isUsageRestricted }
        Section {
            if all.isEmpty {
                Text(cloud.indexLoading ? "正在加载云端模型…" : (cloud.indexError ?? "暂无云端模型，请检查网络后刷新。"))
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)
            } else {
                Toggle("仅显示可再分发许可（CC0 / CC BY / 自制）", isOn: $redistributableOnly)
                    .font(.caption)
                    .tint(theme.accent)
                ForEach(filtered) { pack in
                    packRow(pack: pack, matchHint: nil, theme: theme)
                }
            }
        } header: {
            Text("全部云端模型（\(filtered.count)/\(all.count)）")
        } footer: {
            Text("模型索引来自第三方公开源 chery-models.dalao.me，下载到手机后按包校验大小与 SHA-256 再解压，不随 App 分发。请遵守每个模型的许可：CC BY 需署名；标注 NC 或 Sketchfab Standard 的模型仅限个人非商业用途，不可再分发。")
                .font(.caption2)
        }
    }

    // MARK: - Bundled

    @ViewBuilder
    private func bundledSection(theme: StudioTheme) -> some View {
        Section("内置模型 · 随 App 离线内置") {
            ForEach(CarModelCatalog.models) { item in
                Button {
                    onSelectBundled(item)
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(theme.tileSurface)
                            Image(systemName: item.iconName)
                                .foregroundStyle(theme.accent)
                        }
                        .frame(width: 52, height: 52)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(theme.primaryText)
                            Text(item.subtitle)
                                .font(.caption2)
                                .foregroundStyle(theme.secondaryText)
                        }
                        Spacer(minLength: 6)
                        if activeBundledID == item.id {
                            Label("使用中", systemImage: "checkmark.circle.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(theme.accent)
                        } else {
                            Text("使用")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(theme.accent, in: Capsule())
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Pack row

    @ViewBuilder
    private func packRow(pack: CloudPack, matchHint: String?, theme: StudioTheme) -> some View {
        let state = cloud.state(for: pack)
        let active = activeCloudID == pack.id
        HStack(alignment: .top, spacing: 10) {
            // 整行主体是真正的 Button（在 List 里比 onTapGesture 更可靠）：
            // 已下载 → 立即切换使用；未下载 → 下载，成功后自动切换使用。
            Button {
                handleTap(pack: pack, state: state)
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    thumbnail(for: pack, theme: theme)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(pack.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(theme.primaryText)
                            if active {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(theme.accent)
                            }
                        }
                        Text(subtitle(for: pack, matchHint: matchHint))
                            .font(.caption2)
                            .foregroundStyle(theme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                        if active {
                            Text("当前使用中")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(theme.accent)
                        }
                        if pack.isUsageRestricted {
                            Text("仅限个人非商业 · 不可再分发")
                                .font(.caption2)
                                .foregroundStyle(theme.statusWarn)
                        }
                        if case .failed(let message) = state {
                            Text(message)
                                .font(.caption2)
                                .foregroundStyle(.red)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(active ? "\(pack.name)，当前使用中" : "选择并查看 \(pack.name)")

            trailingControl(pack: pack, state: state, active: active, theme: theme)
        }
        .padding(.vertical, 4)
    }

    private func subtitle(for pack: CloudPack, matchHint: String?) -> String {
        var parts: [String] = []
        if let matchHint, !matchHint.isEmpty {
            parts.append("匹配「\(matchHint)」")
        }
        parts.append("v\(pack.version)")
        parts.append(pack.sizeText)
        parts.append(pack.displayLicense)
        if let author = pack.displayAuthor {
            parts.append(author)
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func thumbnail(for pack: CloudPack, theme: StudioTheme) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(theme.tileSurface)
            Image(systemName: "car.side.fill")
                .foregroundStyle(theme.secondaryText.opacity(0.55))
            if let url = pack.thumbnailURL {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image
                            .resizable()
                            .scaledToFill()
                    } else {
                        Color.clear
                    }
                }
            }
        }
        .frame(width: 52, height: 52)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder
    private func trailingControl(pack: CloudPack, state: PackInstallState, active: Bool, theme: StudioTheme) -> some View {
        switch state {
        case .installed(_):
            Button(active ? "使用中" : "使用") {
                handleTap(pack: pack, state: state)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(active ? theme.secondaryText : Color.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(active ? AnyShapeStyle(theme.tileSurface) : AnyShapeStyle(theme.accent), in: Capsule())
            .buttonStyle(.plain)
            .disabled(active)
        case .downloading(let progress):
            VStack(spacing: 4) {
                ProgressView(value: progress)
                    .frame(width: 58)
                    .tint(theme.accent)
                Text("\(Int(progress * 100))%")
                    .font(.caption2)
                    .foregroundStyle(theme.secondaryText)
            }
        case .installing:
            HStack(spacing: 6) {
                ProgressView()
                Text("安装中")
                    .font(.caption2)
                    .foregroundStyle(theme.secondaryText)
            }
        case .failed(_):
            Button("重试并使用") {
                handleTap(pack: pack, state: state)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(theme.accent, in: Capsule())
            .buttonStyle(.plain)
        case .notInstalled:
            Button {
                handleTap(pack: pack, state: state)
            } label: {
                Label(cloud.installed[pack.id] != nil ? "更新并使用" : "下载并使用", systemImage: "arrow.down.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(theme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private func handleTap(pack: CloudPack, state: PackInstallState) {
        if case .installed(let item) = state, item.version == pack.version {
            onSelectCloud(pack)
            dismiss()
            return
        }
        switch state {
        case .downloading(_), .installing:
            return
        default:
            Task {
                await cloud.download(pack)
                if let item = cloud.installed[pack.id], item.version == pack.version {
                    onSelectCloud(pack)
                    dismiss()
                }
            }
        }
    }
}
