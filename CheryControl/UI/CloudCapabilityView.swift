import SwiftUI

/// 云端能力探测：向云端读取权限清单并逐个探测数据接口，展示当前车辆可用的云端功能。
/// 只读，不发送任何车辆控制。
struct CloudCapabilityView: View {
    let car: Vehicle
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var report: CloudCapabilityReport?
    @State private var loading = false
    @State private var errorText: String?
    @State private var rawItem: CloudRawItem?
    @State private var didLoad = false

    var body: some View {
        let theme = StudioTheme(scheme: colorScheme)
        ZStack {
            StudioBackdrop(theme: theme)
            content(theme: theme)
        }
        .navigationTitle("云端能力")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await load() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(loading)
                .accessibilityLabel("重新拉取云端能力")
            }
        }
        .task { await loadIfNeeded() }
        .sheet(item: $rawItem) { item in
            CloudRawSheet(item: item)
        }
    }

    @ViewBuilder
    private func content(theme: StudioTheme) -> some View {
        if let report {
            reportBody(report, theme: theme)
        } else if loading {
            ScrollView {
                loadingCard(theme: theme)
                    .padding(.horizontal, 16)
                    .padding(.top, 18)
            }
        } else if let errorText {
            ScrollView {
                errorCard(errorText, theme: theme)
                    .padding(.horizontal, 16)
                    .padding(.top, 18)
            }
        } else {
            ScrollView {
                loadingCard(theme: theme)
                    .padding(.horizontal, 16)
                    .padding(.top, 18)
            }
        }
    }

    @MainActor
    private func loadIfNeeded() async {
        guard !didLoad else { return }
        didLoad = true
        await load()
    }

    @MainActor
    private func load() async {
        guard !loading else { return }
        loading = true
        errorText = nil
        report = nil
        defer { loading = false }
        let carID = car.controlID
        do {
            let result = try await model.probeCloudCapabilities(for: car)
            guard !Task.isCancelled, model.selected?.controlID == carID else { return }
            report = result
        } catch is CancellationError {
            return
        } catch {
            if Task.isCancelled { return }
            errorText = ErrorFormatter.message(for: error)
        }
    }

    private func loadingCard(theme: StudioTheme) -> some View {
        VStack(spacing: 14) {
            ProgressView()
                .tint(theme.accent)
            Text("正在从云端拉取能力清单…")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.primaryText)
            if let progress = model.cloudProbeProgress, !progress.isEmpty {
                Text(progress)
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)
                    .multilineTextAlignment(.center)
            }
            Text("只读取权限清单与数据接口，不会发送车辆控制。")
                .font(.caption2)
                .foregroundStyle(theme.tertiaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34)
        .padding(.horizontal, 18)
        .glassCard(theme, radius: 22)
    }

    private func errorCard(_ message: String, theme: StudioTheme) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(theme.statusWarn)
            Text("拉取失败")
                .font(.headline)
                .foregroundStyle(theme.primaryText)
            Text(message)
                .font(.caption)
                .foregroundStyle(theme.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                Task { await load() }
            } label: {
                Label("重新拉取", systemImage: "arrow.clockwise")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(theme.accentGradient))
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
        .padding(.horizontal, 18)
        .glassCard(theme, radius: 22)
    }

    private func reportBody(_ report: CloudCapabilityReport, theme: StudioTheme) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                summaryCard(report, theme: theme)
                permissionCard(report, theme: theme)

                StudioSectionHeader(title: "云端控制", theme: theme,
                                    subtitle: "可用 \(report.availableControls.count) · 共 \(report.controls.count) 项")
                    .padding(.top, 4)

                if report.controls.isEmpty {
                    emptyCard("当前平台没有可列出的云端控制", theme: theme)
                } else {
                    if !report.availableControls.isEmpty {
                        subHeader("可用", theme: theme)
                        ForEach(report.availableControls) { item in
                            controlRow(item, theme: theme)
                        }
                    }
                    if !report.unavailableControls.isEmpty {
                        subHeader("受限 / 未确认", theme: theme)
                        ForEach(report.unavailableControls) { item in
                            controlRow(item, theme: theme)
                        }
                    }
                }

                StudioSectionHeader(title: "云端数据接口", theme: theme,
                                    subtitle: "\(report.availableDataCount)/\(report.dataProbes.count) 项有数据")
                    .padding(.top, 8)

                if report.dataProbes.isEmpty {
                    emptyCard("当前平台没有可探测的数据接口", theme: theme)
                } else {
                    ForEach(report.dataProbes) { probe in
                        dataRow(probe, theme: theme)
                    }
                }

                Text("本页只读取云端权限清单与数据接口，不会发送任何车辆控制。探测结果以云端实际返回为准；权限清单未列出控制项时可能存在账号或配置限制，不代表硬件一定不存在。")
                    .font(.caption2)
                    .foregroundStyle(theme.tertiaryText)
                    .padding(.horizontal, 6)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 30)
        }
    }

    private func summaryCard(_ report: CloudCapabilityReport, theme: StudioTheme) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                GlassIconTile(icon: "cloud.fill", tint: theme.accent, theme: theme, size: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text(report.carName)
                        .font(.headline)
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(1)
                    Text("\(report.platformLabel) · \(report.powertrainLabel) · VIN …\(report.vinSuffix)")
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                    Text("拉取时间 \(report.generatedAt.formatted(date: .omitted, time: .standard))")
                        .font(.caption2)
                        .foregroundStyle(theme.tertiaryText)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                statTile("可用控制", "\(report.availableControls.count)", tint: theme.statusReady, theme: theme)
                statTile("受限/未确认", "\(report.unavailableControls.count)", tint: theme.statusWarn, theme: theme)
                statTile("数据有返回", "\(report.availableDataCount)/\(report.dataProbes.count)", tint: theme.accent, theme: theme)
            }
        }
        .padding(14)
        .glassCard(theme, radius: 22)
    }

    private func statTile(_ label: String, _ value: String, tint: Color, theme: StudioTheme) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(theme.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(theme.tileSurface)
        )
    }

    private func permissionCard(_ report: CloudCapabilityReport, theme: StudioTheme) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("权限清单")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.primaryText)
                Spacer(minLength: 4)
                Text(report.permissionSource + (report.permissionCount.map { " · \($0) 项" } ?? ""))
                    .font(.caption2)
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(1)
            }
            if !report.permissionPoints.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(report.permissionPoints) { point in
                        HStack(spacing: 6) {
                            Circle()
                                .fill(pointColor(point.granted, theme: theme))
                                .frame(width: 6, height: 6)
                            Text(point.title)
                                .font(.caption2)
                                .foregroundStyle(theme.secondaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            Spacer(minLength: 2)
                            Text(point.text)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(pointColor(point.granted, theme: theme))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(theme.tileSurface)
                        )
                    }
                }
            }
            Text(report.permissionNote)
                .font(.caption2)
                .foregroundStyle(theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .glassCard(theme, radius: 20)
    }

    private func subHeader(_ title: String, theme: StudioTheme) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(theme.secondaryText)
            .padding(.horizontal, 6)
            .padding(.top, 2)
    }

    private func emptyCard(_ message: String, theme: StudioTheme) -> some View {
        Text(message)
            .font(.caption)
            .foregroundStyle(theme.secondaryText)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
            .glassCard(theme, radius: 18)
    }

    private func controlRow(_ item: CloudControlCapability, theme: StudioTheme) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: item.icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(rowTint(item.state, theme: theme))
                .frame(width: 32, height: 32)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(rowTint(item.state, theme: theme).opacity(0.14))
                )
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.primaryText)
                Text(item.detail)
                    .font(.caption2)
                    .foregroundStyle(theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            stateBadge(item.state, theme: theme)
        }
        .padding(12)
        .glassCard(theme, radius: 18)
    }

    @ViewBuilder
    private func dataRow(_ probe: CloudDataProbe, theme: StudioTheme) -> some View {
        if let raw = probe.rawText {
            Button {
                rawItem = CloudRawItem(id: probe.id, title: probe.title, text: raw)
            } label: {
                dataRowContent(probe, theme: theme, showsChevron: true)
            }
            .buttonStyle(.plain)
        } else {
            dataRowContent(probe, theme: theme, showsChevron: false)
        }
    }

    private func dataRowContent(_ probe: CloudDataProbe, theme: StudioTheme, showsChevron: Bool) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: "tray.full.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(rowTint(probe.state, theme: theme))
                .frame(width: 32, height: 32)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(rowTint(probe.state, theme: theme).opacity(0.14))
                )
            VStack(alignment: .leading, spacing: 2) {
                Text(probe.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.primaryText)
                Text(probe.detail)
                    .font(.caption2)
                    .foregroundStyle(theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            stateBadge(probe.state, theme: theme)
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(theme.tertiaryText)
                    .padding(.top, 4)
            }
        }
        .padding(12)
        .contentShape(Rectangle())
        .glassCard(theme, radius: 18)
    }

    private func stateBadge(_ state: CloudProbeState, theme: StudioTheme) -> some View {
        Text(stateText(state))
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(stateColor(state, theme: theme))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(stateColor(state, theme: theme).opacity(0.14)))
            .lineLimit(1)
            .fixedSize()
    }

    private func stateText(_ state: CloudProbeState) -> String {
        switch state {
        case .available: return "可用"
        case .empty: return "返回为空"
        case .restricted: return "受限/未开通"
        case .unsupported: return "不支持"
        case .failed: return "拉取失败"
        case .unknown: return "未确认"
        }
    }

    private func stateColor(_ state: CloudProbeState, theme: StudioTheme) -> Color {
        switch state {
        case .available: return theme.statusReady
        case .restricted: return theme.statusWarn
        case .failed: return Color.red
        case .empty, .unsupported, .unknown: return theme.secondaryText
        }
    }

    private func rowTint(_ state: CloudProbeState, theme: StudioTheme) -> Color {
        switch state {
        case .available: return theme.statusReady
        case .restricted: return theme.statusWarn
        case .failed: return Color.red
        case .empty, .unsupported, .unknown: return theme.secondaryText
        }
    }

    private func pointColor(_ granted: Bool?, theme: StudioTheme) -> Color {
        if granted == true { return theme.statusReady }
        if granted == false { return theme.statusWarn }
        return theme.tertiaryText
    }
}

private struct CloudRawItem: Identifiable {
    let id: String
    let title: String
    let text: String
}

private struct CloudRawSheet: View {
    let item: CloudRawItem
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = StudioTheme(scheme: colorScheme)
        NavigationStack {
            ZStack {
                StudioBackdrop(theme: theme)
                ScrollView {
                    Text(item.text)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(theme.primaryText)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(theme.tileSurface)
                        )
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                }
            }
            .navigationTitle(item.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
