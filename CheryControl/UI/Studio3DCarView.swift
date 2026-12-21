import SwiftUI
import SceneKit

struct Studio3DCarView: View {
    let car: Vehicle
    let snapshot: VehicleSnapshot
    let vin: String
    let vehicleName: String
    let theme: StudioTheme
    let tyres: [TyreReading]
    let isFlashing: Bool
    let isEngineRunning: Bool
    let isLocked: Bool?
    let updatedAt: String
    var onCustomizeBadges: (() -> Void)? = nil
    var maxHeight: CGFloat = 235
    var showsBadges: Bool = true
    var widthFill: CGFloat = 0.78
    var heightFill: CGFloat = 0.72

    @ObservedObject private var photoStore = VehiclePhotoStore.shared
    @ObservedObject private var topLayoutStore = HomeTopLayoutStore.shared
    @ObservedObject private var modelSelectionStore = CarModelSelectionStore.shared
    @ObservedObject private var paintStore = CarPaintPreferenceStore.shared
    @AppStorage("chery.tyreUnit") private var tyreUnitRaw = TyrePressureUnit.bar.rawValue
    @AppStorage("chery.showTyreTemperature") private var showTyreTemperature = true
    @AppStorage("chery.show3DModel") private var show3DModel = true
    @State private var dragOffset: CGSize = .zero
    @State private var stageScene: SCNScene?
    @State private var stagePaintApplier: CarPaintApplier?
    @State private var stagePalette: CarPaintPalette?
    @State private var stageLoadedSelectionKey = ""
    @State private var stageLoadingKey: String?

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height

                ZStack {
                    if show3DModel, let stageScene {
                        // 已在模型库选择并下载了 3D 模型：主页直接展示该模型（可拖动环绕）。
                        StudioCarModelSceneView(
                            scene: stageScene,
                            autoRotate: true,
                            widthFill: widthFill,
                            heightFill: heightFill
                        )
                        .frame(width: max(w * 0.98, 1), height: max(h * 0.96, 1))
                    } else {
                    Group {
                        if let custom = photoStore.adaptiveCustomImage(for: vin) {
                            Image(uiImage: custom)
                                .resizable()
                                .scaledToFit()
                                .shadow(color: .black.opacity(theme.isDark ? 0.45 : 0.16), radius: 14, y: 10)
                        } else {
                            Image(theme.carImageName)
                                .resizable()
                                .scaledToFit()
                                .mask(
                                    LinearGradient(
                                        stops: [
                                            .init(color: .clear, location: 0.0),
                                            .init(color: .black, location: 0.14),
                                            .init(color: .black, location: 0.86),
                                            .init(color: .clear, location: 1.0),
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .mask(
                                    LinearGradient(
                                        stops: [
                                            .init(color: .clear, location: 0.0),
                                            .init(color: .black, location: 0.10),
                                            .init(color: .black, location: 0.90),
                                            .init(color: .clear, location: 1.0),
                                        ],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                        }
                    }
                    .frame(maxWidth: w * 0.92, maxHeight: h * 0.92)
                    .brightness(isFlashing ? 0.08 : 0)
                    .shadow(
                        color: isEngineRunning ? theme.statusReady.opacity(0.24) : .clear,
                        radius: 24,
                        y: 8
                    )
                    .rotation3DEffect(
                        .degrees(Double(dragOffset.width / 16)),
                        axis: (x: 0, y: 1, z: 0),
                        perspective: 0.65
                    )
                    .rotation3DEffect(
                        .degrees(Double(-dragOffset.height / 24)),
                        axis: (x: 1, y: 0, z: 0),
                        perspective: 0.65
                    )
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                dragOffset = CGSize(
                                    width: min(max(value.translation.width, -90), 90),
                                    height: min(max(value.translation.height, -50), 50)
                                )
                            }
                            .onEnded { _ in
                                withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) {
                                    dragOffset = .zero
                                }
                            }
                    )
                    }

                    if showsBadges {
                        let unit = TyrePressureUnit(rawValue: tyreUnitRaw) ?? .bar
                        // 四轮胎压改由首页「TPMS 胎压监测」面板统一显示；此处仅保留用户自定义的其他悬浮标签。
                        ForEach(topLayoutStore.config.stageBadges.filter { $0.enabled && !$0.isDefaultTyre }) { badge in
                            let anchor = photoStore.anchor(for: badge.id, vin: vin)
                            let resolved = StageBadgeResolver.resolve(
                                badge: badge,
                                car: car,
                                snapshot: snapshot,
                                tyreUnit: unit,
                                showTyreTemperature: showTyreTemperature,
                                theme: theme
                            )
                            StageMetricBadge(resolved: resolved, theme: theme)
                                .onLongPressGesture(minimumDuration: 0.45) {
                                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                    onCustomizeBadges?()
                                }
                                .position(
                                    x: anchor.x * w + dragOffset.width * 0.08,
                                    y: anchor.y * h + dragOffset.height * 0.06
                                )
                        }
                    }
                }
            }
            .frame(maxHeight: maxHeight)

            Text("更新于 \(updatedAt)")
                .font(.system(size: 10))
                .foregroundStyle(theme.tertiaryText)
        }
        .task(id: stageReloadToken) {
            await loadStageModel()
        }
        .onAppear {
            // 从其它标签页（例如在「我的 → 3D 车模与车漆」里切换模型）回到爱车页时，
            // 确保按当前选择重新检查并装载模型。
            if stageScene == nil || stageLoadedSelectionKey != selectedStageKey {
                Task { await loadStageModel() }
            }
        }
        .onChange(of: stagePaintSwatchID) { _, _ in
            applyStagePaint()
        }
    }

    // MARK: - 主页 3D 车模（跟随模型库选择与车漆）

    /// 该车在「模型库」中明确选中的模型（"bundled:<id>" / "cloud:<id>"）；未选择时回退静态车图。
    private var selectedStageKey: String {
        modelSelectionStore.selectionKey(vehicleKey: vin) ?? ""
    }

    private var stageCloudPackID: String? {
        let key = selectedStageKey
        guard key.hasPrefix("cloud:") else { return nil }
        return String(key.dropFirst("cloud:".count))
    }

    private var stagePaintSwatchID: String {
        guard let packID = stageCloudPackID else { return "original" }
        return paintStore.swatchID(packID: packID, vehicleKey: vin) ?? "original"
    }

    private var stageReloadToken: String {
        "\(vin)|\(selectedStageKey)|\(show3DModel ? 1 : 0)"
    }

    @MainActor
    private func loadStageModel() async {
        let key = selectedStageKey
        if key.isEmpty || !show3DModel {
            resetStage()
            return
        }
        // 只有「已成功装载」时才记录 stageLoadedSelectionKey，避免任务在后台被取消后
        // 留下错误的已加载标记，导致回到主页时误以为无需切换模型。
        if key == stageLoadedSelectionKey, stageScene != nil { return }
        if stageLoadingKey == key { return }
        stageLoadingKey = key
        defer {
            if stageLoadingKey == key { stageLoadingKey = nil }
        }

        var modelURL: URL?
        var palette: CarPaintPalette?
        if key.hasPrefix("bundled:") {
            let id = String(key.dropFirst("bundled:".count))
            modelURL = CarModelCatalog.models.first(where: { $0.id == id })?.resourceURL
        } else if key.hasPrefix("cloud:") {
            let id = String(key.dropFirst("cloud:".count))
            if let installed = CarModelCloudStore.installedPack(id: id) {
                modelURL = installed.modelURL
                palette = CarPaintPalette(manifest: installed.manifest, packID: id)
            }
        }
        guard let modelURL else {
            resetStage()
            return
        }

        let dark = theme.isDark
        let loaded = try? await Task.detached(priority: .userInitiated) {
            try GLBSceneLoader.loadScene(from: modelURL)
        }.value
        guard !Task.isCancelled, key == selectedStageKey else { return }
        guard let scene = loaded else {
            resetStage()
            return
        }
        CarModelSceneConfigurator.decorate(scene: scene, isDark: dark)
        // 主页背景自带渐变光效，3D 场景保持透明叠加。
        scene.background.contents = UIColor.clear

        var applier: CarPaintApplier?
        if let palette {
            let savedID = paintStore.swatchID(packID: palette.packID, vehicleKey: vin) ?? "original"
            let swatch = palette.swatch(id: savedID) ?? palette.defaultSwatch
            applier = CarPaintApplier(scene: scene, materialNames: palette.materials)
            applier?.apply(hex: swatch.hex)
        }
        stageScene = scene
        stagePaintApplier = applier
        stagePalette = palette
        stageLoadedSelectionKey = key
    }

    @MainActor
    private func resetStage() {
        stageScene = nil
        stagePaintApplier = nil
        stagePalette = nil
        stageLoadedSelectionKey = ""
    }

    @MainActor
    private func applyStagePaint() {
        guard let applier = stagePaintApplier, let palette = stagePalette else { return }
        let savedID = paintStore.swatchID(packID: palette.packID, vehicleKey: vin) ?? "original"
        let swatch = palette.swatch(id: savedID) ?? palette.defaultSwatch
        applier.apply(hex: swatch.hex)
    }
}

private struct StageMetricBadge: View {
    let resolved: ResolvedStageBadge
    let theme: StudioTheme

    var body: some View {
        VStack(spacing: 1) {
            HStack(spacing: 3) {
                Circle()
                    .fill(resolved.dotColor)
                    .frame(width: 5, height: 5)
                Text(resolved.valueText)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(resolved.isWarning ? theme.statusWarn : theme.primaryText)
                    .lineLimit(1)
                if !resolved.unitText.isEmpty {
                    Text(resolved.unitText)
                        .font(.system(size: 8.5, weight: .medium))
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                }
            }
            Text(resolved.subtitleText)
                .font(.system(size: 8.5))
                .foregroundStyle(theme.secondaryText)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4.5)
        .background(theme.pillSurface.opacity(theme.isDark ? 0.85 : 0.94), in: RoundedRectangle(cornerRadius: 9))
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .stroke(resolved.isWarning ? AnyShapeStyle(theme.statusWarn.opacity(0.6)) : AnyShapeStyle(theme.borderGradient), lineWidth: 0.9)
        )
        .shadow(color: .black.opacity(theme.isDark ? 0.30 : 0.08), radius: 6, y: 2)
    }
}
