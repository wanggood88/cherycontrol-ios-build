import SwiftUI
import SceneKit

/// 3D 车模页：按当前车型自动匹配云端模型与车漆预设（支持下载/校验/解压/本地缓存），
/// 同时保留离线内置的挖掘机、塔吊模型。
struct CarModelGalleryView: View {
    let vehicleNames: [String]
    let vehicleKey: String

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var cloud = CarModelCloudStore()

    @State private var selection: Selection = .bundled(id: CarModelCatalog.models[0].id)
    @State private var didAutoSelect = false
    @State private var userPicked = false
    @State private var showLibrary = false

    @State private var autoRotate = true
    @State private var resetToken = 0
    @State private var loadedScene: SCNScene?
    @State private var isLoading = true
    @State private var errorMessage: String?

    @State private var palette: CarPaintPalette?
    @State private var paintApplier: CarPaintApplier?
    @State private var selectedSwatchID = "original"

    private enum Selection: Equatable {
        case bundled(id: String)
        case cloud(id: String)

        var key: String {
            switch self {
            case .bundled(let id): return "bundled:\(id)"
            case .cloud(let id): return "cloud:\(id)"
            }
        }

        init?(rawKey: String) {
            if rawKey.hasPrefix("bundled:") {
                let id = String(rawKey.dropFirst("bundled:".count))
                guard !id.isEmpty else { return nil }
                self = .bundled(id: id)
            } else if rawKey.hasPrefix("cloud:") {
                let id = String(rawKey.dropFirst("cloud:".count))
                guard !id.isEmpty else { return nil }
                self = .cloud(id: id)
            } else {
                return nil
            }
        }
    }

    init(vehicleNames: [String] = [], vehicleKey: String = "default") {
        self.vehicleNames = vehicleNames
        self.vehicleKey = vehicleKey
        // 恢复该车辆上次在模型库中明确选择的模型；没有则先用内置挖掘机，随后按车型自动匹配。
        let saved = CarModelSelectionStore.shared.selectionKey(vehicleKey: vehicleKey)
            .flatMap { Selection(rawKey: $0) }
        _selection = State(initialValue: saved ?? .bundled(id: CarModelCatalog.models[0].id))
        _didAutoSelect = State(initialValue: saved != nil)
    }

    private var isDark: Bool { colorScheme == .dark }

    private var bundledModel: BundledCarModel? {
        if case .bundled(let id) = selection {
            return CarModelCatalog.models.first(where: { $0.id == id })
        }
        return nil
    }

    private var selectedPack: CloudPack? {
        guard case .cloud(let id) = selection else { return nil }
        return cloud.packs.first(where: { $0.id == id })
    }

    private var installedPack: InstalledModelPack? {
        guard case .cloud(let id) = selection else { return nil }
        return cloud.installed[id]
    }

    /// 当前选中的云端模型需要下载或更新时，返回对应模型包
    private var pendingPack: CloudPack? {
        guard case .cloud(let id) = selection else { return nil }
        guard let pack = cloud.packs.first(where: { $0.id == id }) else { return nil }
        if let item = cloud.installed[id], item.version == pack.version { return nil }
        return pack
    }

    private var loadToken: String {
        switch selection {
        case .bundled(let id):
            return "bundled:\(id)"
        case .cloud(let id):
            let installedVersion = cloud.installed[id]?.version ?? -1
            let packVersion = cloud.packs.first(where: { $0.id == id })?.version ?? -2
            return "cloud:\(id):\(installedVersion):\(packVersion)"
        }
    }

    private var currentTitle: String {
        if let bundledModel { return bundledModel.title }
        if let installedPack { return installedPack.name }
        if let selectedPack { return selectedPack.name }
        return "3D 车模"
    }

    private var currentIcon: String {
        if let bundledModel { return bundledModel.iconName }
        return "car.side.fill"
    }

    private var currentDetail: String {
        if let bundledModel { return bundledModel.detail }
        if let installedPack {
            var parts = ["云端模型包 v\(installedPack.version)"]
            let license = installedPack.manifest.license?.name ?? ""
            if !license.isEmpty { parts.append(license) }
            if let author = installedPack.manifest.license?.author, !author.isEmpty { parts.append(author) }
            parts.append("已校验并缓存在本机")
            return parts.joined(separator: " · ")
        }
        if let selectedPack {
            return "\(selectedPack.sizeText) · \(selectedPack.displayLicense)"
        }
        return ""
    }

    private var currentAttribution: String {
        if let bundledModel { return bundledModel.attribution }
        if let installedPack { return installedPack.attribution }
        if let selectedPack {
            var parts = ["模型：\(selectedPack.name)"]
            if let author = selectedPack.displayAuthor { parts.append("作者 \(author)") }
            parts.append("许可 \(selectedPack.displayLicense)")
            parts.append(selectedPack.usageNote)
            parts.append("来源 chery-models.dalao.me")
            return parts.joined(separator: " · ")
        }
        return ""
    }

    private var vehicleBanner: String {
        guard let first = vehicleNames.first, !first.isEmpty else { return "未选择车辆 · 手动选择模型" }
        return "当前车辆：\(first)"
    }

    var body: some View {
        let theme = StudioTheme(scheme: colorScheme)
        NavigationStack {
            ZStack {
                StudioBackdrop(theme: theme)
                VStack(spacing: 10) {
                    banner(theme: theme)
                    stage(theme: theme)
                    if let palette, !palette.swatches.isEmpty {
                        paintBar(palette: palette, theme: theme)
                    }
                    summaryCard(theme: theme)
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 8)
            }
            .navigationTitle("3D 车模")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(theme.secondaryText)
                    }
                    .accessibilityLabel("关闭")
                }
            }
        }
        .sheet(isPresented: $showLibrary) {
            CarModelLibrarySheet(
                cloud: cloud,
                vehicleNames: vehicleNames,
                activePackID: selection.key,
                onSelectBundled: { item in
                    selectModel(.bundled(id: item.id))
                },
                onSelectCloud: { pack in
                    selectModel(.cloud(id: pack.id))
                },
                onSelectInstalled: { item in
                    selectModel(.cloud(id: item.id))
                }
            )
        }
        .task {
            await cloud.refreshIndex()
            await autoSelectIfNeeded()
        }
        .task(id: loadToken) {
            await loadCurrent()
        }
    }

    // MARK: - Banner

    private func banner(theme: StudioTheme) -> some View {
        HStack(spacing: 10) {
            GlassIconTile(icon: "car.fill", tint: theme.accent, theme: theme, size: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(vehicleBanner)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(theme.primaryText)
                    .lineLimit(1)
                Text("当前模型：\(currentTitle)")
                    .font(.caption2)
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            Button {
                showLibrary = true
            } label: {
                Label("模型库", systemImage: "square.grid.2x2.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 13)
                    .frame(height: 34)
                    .background(Capsule(style: .continuous).fill(theme.accentGradient))
                    .shadow(color: theme.accent.opacity(0.32), radius: 8, x: 0, y: 4)
            }
            .buttonStyle(StudioPressStyle())
            .accessibilityLabel("打开模型库")
        }
        .padding(10)
        .glassCard(theme, radius: 24)
    }

    // MARK: - Stage

    @ViewBuilder
    private func stage(theme: StudioTheme) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(Color(uiColor: CarModelSceneConfigurator.background(isDark: isDark)))

            if let pending = pendingPack {
                installPrompt(for: pending, theme: theme)
            } else if isLoading {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("正在加载模型…")
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else if let errorMessage {
                placeholder(message: errorMessage, showsRetry: true, theme: theme)
            } else if loadedScene != nil {
                CarModelSceneView(
                    scene: loadedScene,
                    isDark: isDark,
                    autoRotate: autoRotate,
                    resetToken: resetToken
                )
                .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
                stageChrome(theme: theme)
            } else {
                placeholder(message: "未找到该模型，请在模型库中重新选择或下载。", showsRetry: false, theme: theme)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(minHeight: 220)
        .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).stroke(theme.glassBorder, lineWidth: 1))
        .shadow(color: theme.glassShadow, radius: 18, x: 0, y: 10)
    }

    private func placeholder(message: String, showsRetry: Bool, theme: StudioTheme) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "cube.transparent")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(theme.secondaryText)
            Text(message)
                .font(.caption)
                .foregroundStyle(theme.secondaryText)
                .multilineTextAlignment(.center)
            if showsRetry {
                Button("重试") {
                    Task { await loadCurrent() }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.accent)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(theme.tileSurface, in: Capsule())
                .buttonStyle(.plain)
            }
        }
        .padding(18)
    }

    private func stageChrome(theme: StudioTheme) -> some View {
        VStack {
            HStack {
                Label(currentTitle, systemImage: currentIcon)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(theme.primaryText)
                    .lineLimit(1)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())
                Spacer()
                Button {
                    resetToken += 1
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.primaryText)
                        .padding(8)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel("重置视角")
            }
            Spacer()
            Text("拖动旋转 · 双指缩放 · 双击复位")
                .font(.caption2)
                .foregroundStyle(theme.secondaryText)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(.ultraThinMaterial, in: Capsule())
        }
        .padding(12)
    }

    private func installPrompt(for pack: CloudPack, theme: StudioTheme) -> some View {
        let state = cloud.state(for: pack)
        return VStack(spacing: 12) {
            Image(systemName: "cube.transparent")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(theme.accent)
            Text(pack.name)
                .font(.headline)
                .foregroundStyle(theme.primaryText)
            Text("\(pack.sizeText) · \(pack.displayLicense)\(pack.displayAuthor.map { " · \($0)" } ?? "")")
                .font(.caption)
                .foregroundStyle(theme.secondaryText)
                .multilineTextAlignment(.center)
            switch state {
            case .downloading(let progress):
                ProgressView(value: progress)
                    .frame(width: 190)
                    .tint(theme.accent)
                Text("正在下载 \(Int(progress * 100))%")
                    .font(.caption2)
                    .foregroundStyle(theme.secondaryText)
            case .installing:
                HStack(spacing: 8) {
                    ProgressView()
                    Text("正在校验 SHA-256 并解压安装…")
                        .font(.caption2)
                        .foregroundStyle(theme.secondaryText)
                }
            case .installed(_):
                HStack(spacing: 8) {
                    ProgressView()
                    Text("正在加载模型…")
                        .font(.caption2)
                        .foregroundStyle(theme.secondaryText)
                }
            case .failed(let message):
                Text("上次失败：\(message)")
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                downloadButton(for: pack, title: "重试下载", theme: theme)
            case .notInstalled:
                downloadButton(
                    for: pack,
                    title: cloud.installed[pack.id] != nil ? "更新并查看" : "下载并查看",
                    theme: theme
                )
            }
            if pack.isUsageRestricted {
                Text("该模型许可为 \(pack.displayLicense)，仅限个人非商业使用，不可再分发。")
                    .font(.caption2)
                    .foregroundStyle(theme.statusWarn)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(22)
    }

    private func downloadButton(for pack: CloudPack, title: String, theme: StudioTheme) -> some View {
        Button {
            Task { await cloud.download(pack) }
        } label: {
            Label("\(title)（\(pack.sizeText)）", systemImage: "arrow.down.circle.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .frame(height: 38)
                .background(Capsule(style: .continuous).fill(theme.accentGradient))
                .shadow(color: theme.accent.opacity(0.34), radius: 10, x: 0, y: 5)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Paint bar

    private func paintBar(palette: CarPaintPalette, theme: StudioTheme) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "paintpalette.fill")
                .font(.caption)
                .foregroundStyle(theme.accent)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(palette.swatches) { swatch in
                        let active = swatch.id == selectedSwatchID
                        Button {
                            selectSwatch(swatch, palette: palette)
                        } label: {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(swatchColor(swatch))
                                    .frame(width: 18, height: 18)
                                    .overlay(Circle().stroke(Color.white.opacity(0.35), lineWidth: 1))
                                Text(swatch.name)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(active ? Color.white : theme.primaryText)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                active ? AnyShapeStyle(theme.accentGradient) : AnyShapeStyle(.ultraThinMaterial),
                                in: Capsule()
                            )
                            .overlay(Capsule().strokeBorder(active ? AnyShapeStyle(Color.white.opacity(0.3)) : AnyShapeStyle(theme.glassBorder), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("车漆：\(swatch.name)")
                        .accessibilityAddTraits(active ? AccessibilityTraits.isSelected : AccessibilityTraits())
                    }
                }
            }
        }
    }

    private func swatchColor(_ swatch: CarPaintPalette.Swatch) -> Color {
        if let hex = swatch.hex, let color = UIColor(carPaintHex: hex) {
            return Color(uiColor: color)
        }
        return Color(uiColor: UIColor(white: 0.55, alpha: 1))
    }

    // MARK: - Summary

    private func summaryCard(theme: StudioTheme) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(currentTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(1)
                    Text(currentDetail)
                        .font(.caption2)
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(2)
                }
                Spacer(minLength: 8)
                Button {
                    autoRotate.toggle()
                } label: {
                    Label("自动旋转", systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(autoRotate ? theme.accent : theme.secondaryText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(theme.tileSurface, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(autoRotate ? "自动旋转已开启，点按关闭" : "自动旋转已关闭，点按开启")
            }
            Divider().overlay(theme.divider)
            Text(currentAttribution)
                .font(.caption2)
                .foregroundStyle(theme.secondaryText)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .glassCard(theme, radius: 24)
    }

    // MARK: - Actions & loading

    private func selectSwatch(_ swatch: CarPaintPalette.Swatch, palette: CarPaintPalette) {
        selectedSwatchID = swatch.id
        paintApplier?.apply(hex: swatch.hex)
        CarPaintPreferenceStore.shared.save(swatchID: swatch.id, packID: palette.packID, vehicleKey: vehicleKey)
    }

    @MainActor
    private func selectModel(_ newSelection: Selection) {
        userPicked = true
        selection = newSelection
        CarModelSelectionStore.shared.save(key: newSelection.key, vehicleKey: vehicleKey)
    }

    /// 打开页面时：优先恢复该车辆上次明确选择的模型；否则按车型自动匹配云端模型。
    @MainActor
    private func autoSelectIfNeeded() async {
        guard !userPicked else { return }
        if let raw = CarModelSelectionStore.shared.selectionKey(vehicleKey: vehicleKey),
           let saved = Selection(rawKey: raw) {
            switch saved {
            case .bundled(let id):
                if CarModelCatalog.models.contains(where: { $0.id == id }) {
                    selection = saved
                    return
                }
            case .cloud(let id):
                // 已缓存到本机 → 离线也能继续使用。
                if cloud.installed[id] != nil {
                    selection = saved
                    return
                }
                // 云端索引里仍有这个包 → 保持选择（未下载则显示下载入口）。
                if cloud.packs.contains(where: { $0.id == id }) {
                    selection = saved
                    return
                }
                // 索引没加载成功（例如断网）：先回退内置模型，但保留选择记录，下次联网再恢复。
                if cloud.packs.isEmpty {
                    selection = .bundled(id: CarModelCatalog.models[0].id)
                    return
                }
            }
            // 保存的模型已下架且本机没有缓存：清掉记录后回退到自动匹配 / 内置模型。
            CarModelSelectionStore.shared.clear(vehicleKey: vehicleKey)
            didAutoSelect = false
        }
        guard !didAutoSelect else { return }
        didAutoSelect = true
        let matches = CarModelMatcher.rank(packs: cloud.packs, vehicleNames: vehicleNames)
        guard let best = matches.first else { return }
        // 按当前车型命中模型：已下载则直接展示；未下载则切到匹配项并给出下载入口
        selection = .cloud(id: best.pack.id)
    }

    @MainActor
    private func loadCurrent() async {
        isLoading = true
        errorMessage = nil
        loadedScene = nil
        palette = nil
        paintApplier = nil
        selectedSwatchID = "original"

        switch selection {
        case .bundled(let id):
            guard let item = CarModelCatalog.models.first(where: { $0.id == id }) else {
                errorMessage = "未找到内置模型"
                isLoading = false
                return
            }
            guard let url = item.resourceURL else {
                errorMessage = "未在应用内找到模型文件（\(item.resourceName).\(item.resourceExtension)）"
                isLoading = false
                return
            }
            await loadScene(from: url, installed: nil)
        case .cloud(let id):
            let pack = cloud.packs.first(where: { $0.id == id })
            if let installed = cloud.installed[id] {
                if pack == nil || installed.version == pack!.version {
                    await loadScene(from: installed.modelURL, installed: installed)
                    return
                }
            }
            isLoading = false
        }
    }

    @MainActor
    private func loadScene(from url: URL, installed: InstalledModelPack?) async {
        let dark = isDark
        do {
            let scene = try await Task.detached(priority: .userInitiated) {
                try GLBSceneLoader.loadScene(from: url)
            }.value
            guard !Task.isCancelled else { return }
            CarModelSceneConfigurator.decorate(scene: scene, isDark: dark)

            var loadedPalette: CarPaintPalette?
            var applier: CarPaintApplier?
            var swatchID = "original"
            if let installed,
               let candidate = CarPaintPalette(manifest: installed.manifest, packID: installed.id) {
                let saved = CarPaintPreferenceStore.shared.swatchID(packID: installed.id, vehicleKey: vehicleKey)
                let swatch = saved.flatMap { candidate.swatch(id: $0) } ?? candidate.defaultSwatch
                swatchID = swatch.id
                applier = CarPaintApplier(scene: scene, materialNames: candidate.materials)
                applier?.apply(hex: swatch.hex)
                loadedPalette = candidate
            }
            guard !Task.isCancelled else { return }

            loadedScene = scene
            palette = loadedPalette
            paintApplier = applier
            selectedSwatchID = swatchID
            resetToken += 1
            isLoading = false
        } catch {
            guard !Task.isCancelled else { return }
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            errorMessage = message
            isLoading = false
        }
    }
}
