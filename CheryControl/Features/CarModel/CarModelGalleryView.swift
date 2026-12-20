import SwiftUI
import SceneKit

/// 3D 模型页：内置离线模型（挖掘机 / 塔吊），支持转台查看、重置视角、自动旋转与许可署名。
struct CarModelGalleryView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var selected: BundledCarModel = CarModelCatalog.models[0]
    @State private var autoRotate = true
    @State private var resetToken = 0
    @State private var loadedScene: SCNScene?
    @State private var isLoading = true
    @State private var errorMessage: String?

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        let theme = StudioTheme(scheme: colorScheme)
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()
                VStack(spacing: 14) {
                    stage(theme: theme)
                    modelPicker(theme: theme)
                    infoCard(theme: theme)
                }
                .padding(.horizontal, 18)
                .padding(.top, 4)
                .padding(.bottom, 10)
            }
            .navigationTitle("3D 模型")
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
        .task(id: selected.id) {
            await load(selected)
        }
    }

    // MARK: - Stage

    @ViewBuilder
    private func stage(theme: StudioTheme) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color(uiColor: CarModelSceneConfigurator.background(isDark: isDark)))

            CarModelSceneView(
                scene: loadedScene,
                isDark: isDark,
                autoRotate: autoRotate,
                resetToken: resetToken
            )
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))

            if isLoading {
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
                VStack(spacing: 10) {
                    Image(systemName: "cube.transparent")
                        .font(.system(size: 38, weight: .light))
                        .foregroundStyle(theme.secondaryText)
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                        .multilineTextAlignment(.center)
                    Button {
                        resetToken += 1
                        Task { await load(selected) }
                    } label: {
                        Text("重试")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(theme.accent)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(theme.tileSurface, in: Capsule())
                    }
                }
                .padding(18)
            } else {
                VStack {
                    HStack {
                        Label(selected.title, systemImage: selected.iconName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(theme.primaryText)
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
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(theme.borderGradient, lineWidth: 1))
        .shadow(color: theme.cardShadow, radius: 12, y: 5)
    }

    // MARK: - Model picker

    private func modelPicker(theme: StudioTheme) -> some View {
        HStack(spacing: 10) {
            ForEach(CarModelCatalog.models) { item in
                let active = item.id == selected.id
                Button {
                    guard !active else { return }
                    selected = item
                    resetToken += 1
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: item.iconName)
                            .font(.subheadline.weight(.semibold))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.title)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            Text(item.subtitle)
                                .font(.caption2)
                                .opacity(0.72)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        Spacer(minLength: 0)
                        if active {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.subheadline)
                        }
                    }
                    .foregroundStyle(active ? Color.white : theme.primaryText)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity)
                    .background(
                        active ? AnyShapeStyle(theme.accent) : AnyShapeStyle(theme.dockSurface),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(theme.borderGradient, lineWidth: active ? 0 : 1)
                    )
                    .shadow(color: theme.cardShadow, radius: 6, y: 2)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(item.title)，\(item.subtitle)")
                .accessibilityAddTraits(active ? AccessibilityTraits.isSelected : AccessibilityTraits())
            }
        }
    }

    // MARK: - Info card

    private func infoCard(theme: StudioTheme) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(selected.detail)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(theme.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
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
            Text(selected.attribution)
                .font(.caption2)
                .foregroundStyle(theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(theme.dockSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(theme.borderGradient, lineWidth: 1))
        .shadow(color: theme.cardShadow, radius: 8, y: 3)
    }

    // MARK: - Loading

    @MainActor
    private func load(_ model: BundledCarModel) async {
        isLoading = true
        errorMessage = nil
        loadedScene = nil

        guard let url = model.resourceURL else {
            errorMessage = "未在应用内找到模型文件（\(model.resourceName).\(model.resourceExtension)）"
            isLoading = false
            return
        }
        let dark = isDark
        do {
            let scene = try await Task.detached(priority: .userInitiated) {
                try GLBSceneLoader.loadScene(from: url)
            }.value
            guard !Task.isCancelled, selected.id == model.id else { return }
            CarModelSceneConfigurator.decorate(scene: scene, isDark: dark)
            loadedScene = scene
            isLoading = false
        } catch {
            guard !Task.isCancelled, selected.id == model.id else { return }
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            errorMessage = message
            isLoading = false
        }
    }
}
