import SwiftUI
import MapKit
import CheryVehicleSDK

/// 历史行程加载器：按平台选择最优查询路径并统一成 TripHistoryEntry。
@MainActor
final class TripHistoryLoader: ObservableObject {
    @Published var entries: [TripHistoryEntry] = []
    @Published var loading = false
    @Published var status = ""
    @Published var errorMessage: String?
    @Published var loaded = false
    @Published var selectedDay: String?
    @Published var sourceNote = ""

    func load(car: Vehicle, model: AppModel, day: String? = nil) async {
        guard !loading else { return }
        loading = true
        errorMessage = nil
        loaded = true
        entries = []
        selectedDay = day
        defer { loading = false; status = "" }

        if model.isDemo {
            entries = TripHistoryParser.demoEntries()
            sourceNote = "演示数据"
            return
        }

        do {
            if let day {
                status = "正在读取 \(day) 的行程…"
                let raw = try await model.loadTripData("day", day: day, expectedVehicleID: car.controlID)
                entries = TripHistoryParser.entries(from: raw, fallbackDay: day).sorted { $0.sortKey > $1.sortKey }
                sourceNote = "指定日期 · \(day)"
                return
            }

            if car.isZhiyun {
                status = "正在读取行程记录…"
                let raw = try await model.loadTripData("record", day: nil, expectedVehicleID: car.controlID)
                entries = TripHistoryParser.entries(from: raw, fallbackDay: "").sorted { $0.sortKey > $1.sortKey }
                sourceNote = "智云互联 · 近期行程"
            } else if car.isNTSP {
                status = "正在读取行程列表…"
                let index = try? await model.loadTripData("record", day: nil, expectedVehicleID: car.controlID)
                let listed = TripHistoryParser.dates(from: index ?? .null)
                let days = listed.isEmpty ? TripHistoryParser.recentDays(count: 7) : Array(listed.suffix(7))
                entries = await collectDays(Array(days.reversed()), car: car, model: model)
                sourceNote = "最近 \(days.count) 天"
            } else if car.isDTSP {
                entries = await collectDays(TripHistoryParser.recentDays(count: 7), car: car, model: model)
                sourceNote = "最近 7 天"
            } else {
                throw CheryError.unsupported
            }

            if entries.isEmpty {
                status = "正在读取最近一次行程…"
                if let fallback = await loadLastTrip(car: car, model: model) {
                    entries = [fallback]
                    sourceNote = "最近一次行程"
                }
            }
        } catch {
            errorMessage = ErrorFormatter.message(for: error)
        }
    }

    private func collectDays(_ days: [String], car: Vehicle, model: AppModel) async -> [TripHistoryEntry] {
        var result: [TripHistoryEntry] = []
        for (index, day) in days.enumerated() {
            if Task.isCancelled { break }
            status = "正在读取 \(day)（\(index + 1)/\(days.count)）…"
            if let raw = try? await model.loadTripData("day", day: day, expectedVehicleID: car.controlID) {
                result.append(contentsOf: TripHistoryParser.entries(from: raw, fallbackDay: day))
            }
        }
        return result.sorted { $0.sortKey > $1.sortKey }
    }

    private func loadLastTrip(car: Vehicle, model: AppModel) async -> TripHistoryEntry? {
        guard let summary = try? await model.loadTripData("last", day: nil, expectedVehicleID: car.controlID) else { return nil }
        let detail = (try? await model.loadTripData("detail", day: nil, expectedVehicleID: car.controlID)) ?? .null
        return TripHistoryParser.lastTripEntry(summary: summary, detail: detail)
    }

    var groupedEntries: [(day: String, items: [TripHistoryEntry])] {
        var order: [String] = []
        var buckets: [String: [TripHistoryEntry]] = [:]
        for item in entries {
            if buckets[item.day] == nil {
                order.append(item.day)
                buckets[item.day] = []
            }
            buckets[item.day]?.append(item)
        }
        return order.map { (day: $0, items: buckets[$0] ?? []) }
    }

    var totalDistance: Double {
        entries.compactMap(\.mileageValue).reduce(0, +)
    }
}

/// 历史行程页：按日期查看每段行程的里程、时长与轨迹。
struct TripHistoryView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    let car: Vehicle

    @StateObject private var loader = TripHistoryLoader()
    @State private var pickedDay = Date()
    @State private var showDayPicker = false

    var body: some View {
        let theme = StudioTheme(scheme: colorScheme)
        ZStack {
            StudioBackdrop(theme: theme)
            ScrollView {
                VStack(spacing: 16) {
                    summaryCard(theme: theme)
                    queryBar(theme: theme)
                    content(theme: theme)
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 30)
            }
            .refreshable {
                await loader.load(car: car, model: model, day: nil)
            }
        }
        .navigationTitle("历史行程")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await loader.load(car: car, model: model, day: nil) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(loader.loading)
                .accessibilityLabel("刷新历史行程")
            }
        }
        .sheet(isPresented: $showDayPicker) {
            TripDayPickerSheet(day: $pickedDay, theme: theme) { day in
                Task { await loader.load(car: car, model: model, day: day) }
            }
        }
        .task {
            if !loader.loaded {
                await loader.load(car: car, model: model, day: nil)
            }
        }
    }

    // MARK: - 概览卡片

    private var totalDistanceText: String {
        let total = loader.totalDistance
        guard total > 0 else { return "—" }
        return total >= 100 ? String(format: "%.0f", total) : String(format: "%.1f", total)
    }

    private var activeDayCount: Int {
        Set(loader.entries.map(\.day).filter { !$0.isEmpty }).count
    }

    private func summaryCard(theme: StudioTheme) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                GlassIconTile(icon: "road.lanes", tint: theme.accent, theme: theme, size: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text(car.name)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(1)
                    Text(subtitleText)
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 0) {
                statColumn(value: "\(loader.entries.count)", unit: "段行程", theme: theme)
                statDivider(theme: theme)
                statColumn(value: totalDistanceText, unit: "总里程 km", theme: theme)
                statDivider(theme: theme)
                statColumn(value: activeDayCount > 0 ? "\(activeDayCount)" : "—", unit: "出行天数", theme: theme)
            }
        }
        .padding(16)
        .glassCard(theme, radius: 28, tint: theme.accent)
    }

    private var subtitleText: String {
        let note = loader.sourceNote.isEmpty ? "历史行程" : loader.sourceNote
        return note + " · " + car.platformLabel
    }

    private func statColumn(value: String, unit: String, theme: StudioTheme) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(unit)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(theme.secondaryText)
        }
        .frame(maxWidth: .infinity)
    }

    private func statDivider(theme: StudioTheme) -> some View {
        Rectangle()
            .fill(theme.divider)
            .frame(width: 1, height: 28)
    }

    // MARK: - 查询栏

    private func queryBar(theme: StudioTheme) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                chip(title: "最近 7 天", icon: "calendar.badge.clock", active: loader.selectedDay == nil, theme: theme) {
                    Task { await loader.load(car: car, model: model, day: nil) }
                }
                chip(title: "选择日期", icon: "calendar", active: loader.selectedDay != nil, theme: theme) {
                    showDayPicker = true
                }
                if let day = loader.selectedDay {
                    chip(title: day, icon: "xmark.circle.fill", active: false, theme: theme) {
                        Task { await loader.load(car: car, model: model, day: nil) }
                    }
                }
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 4)
        }
    }

    private func chip(title: String, icon: String, active: Bool, theme: StudioTheme, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(active ? Color.white : theme.primaryText)
                .padding(.horizontal, 14)
                .frame(height: 38)
                .background {
                    if active {
                        Capsule(style: .continuous)
                            .fill(theme.accentGradient)
                            .shadow(color: theme.accent.opacity(0.38), radius: 10, x: 0, y: 5)
                    } else {
                        GlassPillBackground(theme: theme)
                    }
                }
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(
                            active ? AnyShapeStyle(Color.white.opacity(0.32)) : AnyShapeStyle(theme.glassBorder),
                            lineWidth: 1
                        )
                )
        }
        .buttonStyle(StudioPressStyle())
        .disabled(loader.loading)
    }

    // MARK: - 内容

    @ViewBuilder
    private func content(theme: StudioTheme) -> some View {
        if loader.loading {
            loadingCard(theme: theme)
        } else if let message = loader.errorMessage {
            messageCard(icon: "wifi.exclamationmark", title: "暂时无法读取历史行程", message: message, showsRetry: true, theme: theme)
        } else if loader.entries.isEmpty {
            messageCard(
                icon: "car.side",
                title: "暂无历史行程",
                message: "车辆近期没有上报行程记录，或当前通道（\(car.platformLabel)）暂未返回可用数据。你可以选择某个日期单独查询。",
                showsRetry: true,
                theme: theme
            )
        } else {
            let groups = loader.groupedEntries
            LazyVStack(alignment: .leading, spacing: 14) {
                ForEach(Array(groups.enumerated()), id: \.offset) { pair in
                    dayHeader(day: pair.element.day, items: pair.element.items, theme: theme)
                    ForEach(pair.element.items) { entry in
                        NavigationLink {
                            TripHistoryDetailView(entry: entry)
                        } label: {
                            tripCard(entry, theme: theme)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func loadingCard(theme: StudioTheme) -> some View {
        VStack(spacing: 14) {
            ProgressView()
                .controlSize(.large)
                .tint(theme.accent)
            Text(loader.status.isEmpty ? "正在读取历史行程…" : loader.status)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(theme.primaryText)
                .multilineTextAlignment(.center)
            Text("逐日查询行程可能需要几秒钟，请稍候。")
                .font(.caption2)
                .foregroundStyle(theme.tertiaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 18)
        .padding(.vertical, 44)
        .glassCard(theme, radius: 28)
    }

    private func messageCard(icon: String, title: String, message: String, showsRetry: Bool, theme: StudioTheme) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(theme.secondaryText)
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(theme.primaryText)
            Text(message)
                .font(.caption)
                .foregroundStyle(theme.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if showsRetry {
                Button {
                    Task { await loader.load(car: car, model: model, day: nil) }
                } label: {
                    Label("重新加载", systemImage: "arrow.clockwise")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .frame(height: 38)
                        .background(Capsule(style: .continuous).fill(theme.accentGradient))
                        .shadow(color: theme.accent.opacity(0.35), radius: 10, x: 0, y: 4)
                }
                .buttonStyle(StudioPressStyle())
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 22)
        .padding(.vertical, 36)
        .glassCard(theme, radius: 28)
    }

    private func dayHeader(day: String, items: [TripHistoryEntry], theme: StudioTheme) -> some View {
        let total = items.compactMap(\.mileageValue).reduce(0, +)
        let summary = total > 0 ? "\(items.count) 段 · " + String(format: total >= 100 ? "%.0f km" : "%.1f km", total) : "\(items.count) 段"
        return HStack(alignment: .firstTextBaseline) {
            Text(TripHistoryParser.dayTitle(day))
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(theme.primaryText)
            Spacer()
            Text(summary)
                .font(.caption.weight(.medium))
                .foregroundStyle(theme.secondaryText)
        }
        .padding(.horizontal, 6)
        .padding(.top, 2)
    }

    private func tripCard(_ entry: TripHistoryEntry, theme: StudioTheme) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                GlassIconTile(
                    icon: "location.fill",
                    tint: entry.hasRoute ? theme.accent : theme.secondaryText,
                    theme: theme,
                    size: 38
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.timeRange)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                    Text(entryCaption(entry))
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(theme.tertiaryText)
            }

            HStack(spacing: 10) {
                metricPill(title: "里程", value: entry.mileage, icon: "speedometer", theme: theme)
                metricPill(title: "时长", value: entry.duration, icon: "timer", theme: theme)
            }
        }
        .padding(14)
        .glassCard(theme, radius: 24)
    }

    private func entryCaption(_ entry: TripHistoryEntry) -> String {
        if !entry.startPlace.isEmpty || !entry.endPlace.isEmpty {
            let start = entry.startPlace.isEmpty ? "起点" : entry.startPlace
            let end = entry.endPlace.isEmpty ? "终点" : entry.endPlace
            return start + " → " + end
        }
        if entry.hasRoute { return "轨迹 \(entry.points.count) 个点" }
        return entry.day.isEmpty ? "行程记录" : TripHistoryParser.dayTitle(entry.day)
    }

    private func metricPill(title: String, value: String, icon: String, theme: StudioTheme) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(theme.secondaryText)
                Text(value)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(theme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(
            theme.isDark ? Color.white.opacity(0.055) : Color.white.opacity(0.55),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(theme.borderGradient, lineWidth: 0.8)
        )
    }
}

// MARK: - 行程详情

struct TripHistoryDetailView: View {
    let entry: TripHistoryEntry
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = StudioTheme(scheme: colorScheme)
        ZStack {
            StudioBackdrop(theme: theme)
            ScrollView {
                VStack(spacing: 16) {
                    mapCard(theme: theme)
                    statsCard(theme: theme)
                    if !entry.startPlace.isEmpty || !entry.endPlace.isEmpty {
                        placesCard(theme: theme)
                    }
                    Text("里程与时长按服务端返回字段展示，缺失数据不估算；坐标系以服务端上报为准，地图可能存在偏移。")
                        .font(.caption2)
                        .foregroundStyle(theme.tertiaryText)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 10)
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 30)
            }
        }
        .navigationTitle("行程详情")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func mapCard(theme: StudioTheme) -> some View {
        Group {
            if entry.hasRoute {
                TripRouteMap(points: entry.points, accent: theme.accent)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "map")
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(theme.secondaryText)
                    Text("本次未返回完整有效轨迹")
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(GlassCardBackground(theme: theme, radius: 28))
            }
        }
        .frame(height: 300)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(theme.glassBorder, lineWidth: 1)
                .allowsHitTesting(false)
        )
        .shadow(color: theme.glassShadow, radius: 18, x: 0, y: 10)
    }

    private func statsCard(theme: StudioTheme) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                GlassIconTile(icon: "car.fill", tint: theme.accent, theme: theme, size: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.timeRange)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                    Text(entry.day.isEmpty ? "行程记录" : TripHistoryParser.dayTitle(entry.day))
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                }
                Spacer(minLength: 0)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                detailCell(title: "行程里程", value: entry.mileage, icon: "speedometer", theme: theme)
                detailCell(title: "行程时长", value: entry.duration, icon: "timer", theme: theme)
                detailCell(title: "出发时间", value: clockOrDash(entry.startTime), icon: "play.circle", theme: theme)
                detailCell(title: "到达时间", value: clockOrDash(entry.endTime), icon: "flag.checkered", theme: theme)
                detailCell(title: "轨迹点", value: entry.points.isEmpty ? "—" : "\(entry.points.count) 个", icon: "point.topleft.down.to.point.bottomright.curvepath", theme: theme)
                detailCell(title: "日期", value: entry.day.isEmpty ? "—" : entry.day, icon: "calendar", theme: theme)
            }
        }
        .padding(16)
        .glassCard(theme, radius: 28)
    }

    private func placesCard(theme: StudioTheme) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if !entry.startPlace.isEmpty {
                placeRow(title: "起点", value: entry.startPlace, icon: "circle.fill", color: theme.statusReady, theme: theme)
            }
            if !entry.endPlace.isEmpty {
                if !entry.startPlace.isEmpty {
                    Rectangle().fill(theme.divider).frame(width: 1, height: 18).padding(.leading, 5)
                }
                placeRow(title: "终点", value: entry.endPlace, icon: "mappin.circle.fill", color: theme.statusWarn, theme: theme)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .glassCard(theme, radius: 28)
    }

    private func placeRow(title: String, value: String, icon: String, color: Color, theme: StudioTheme) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(color)
                .frame(width: 12)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(theme.secondaryText)
                Text(value)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(theme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    private func detailCell(title: String, value: String, icon: String, theme: StudioTheme) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.accent)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.secondaryText)
            }
            Text(value)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            theme.isDark ? Color.white.opacity(0.055) : Color.white.opacity(0.55),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(theme.borderGradient, lineWidth: 0.8)
        )
    }

    private func clockOrDash(_ raw: String) -> String {
        let value = TripHistoryEntry.clock(raw)
        return value.isEmpty ? "—" : value
    }
}

// MARK: - 地图

private struct TripRouteMap: View {
    let points: [TripHistoryPoint]
    let accent: Color

    private var coordinates: [CLLocationCoordinate2D] {
        points.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
    }

    private var region: MKCoordinateRegion {
        var minLat = points.first?.latitude ?? 0
        var maxLat = minLat
        var minLon = points.first?.longitude ?? 0
        var maxLon = minLon
        for point in points {
            minLat = min(minLat, point.latitude)
            maxLat = max(maxLat, point.latitude)
            minLon = min(minLon, point.longitude)
            maxLon = max(maxLon, point.longitude)
        }
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
        let span = MKCoordinateSpan(
            latitudeDelta: max((maxLat - minLat) * 1.6, 0.012),
            longitudeDelta: max((maxLon - minLon) * 1.6, 0.012)
        )
        return MKCoordinateRegion(center: center, span: span)
    }

    var body: some View {
        Map(initialPosition: .region(region)) {
            if coordinates.count > 1 {
                MapPolyline(coordinates: coordinates)
                    .stroke(accent, lineWidth: 4)
            }
            if let first = points.first {
                Annotation("起点", coordinate: CLLocationCoordinate2D(latitude: first.latitude, longitude: first.longitude)) {
                    Text("起")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Color.green))
                        .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
                        .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                }
            }
            if points.count > 1, let last = points.last {
                Annotation("终点", coordinate: CLLocationCoordinate2D(latitude: last.latitude, longitude: last.longitude)) {
                    Text("终")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Color.red))
                        .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
                        .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                }
            }
        }
        .mapStyle(.standard)
    }
}

// MARK: - 日期选择

private struct TripDayPickerSheet: View {
    @Binding var day: Date
    let theme: StudioTheme
    let onConfirm: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                StudioBackdrop(theme: theme)
                VStack(spacing: 18) {
                    DatePicker("选择日期", selection: $day, in: ...Date(), displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .environment(\.locale, Locale(identifier: "zh_CN"))
                        .tint(theme.accent)
                        .padding(10)
                        .glassCard(theme, radius: 28)
                        .padding(.horizontal, 16)
                    StudioPrimaryButton(title: "查询这一天", icon: "magnifyingglass", theme: theme) {
                        onConfirm(TripHistoryParser.dayString(day))
                        dismiss()
                    }
                    .padding(.horizontal, 24)
                    Spacer()
                }
                .padding(.top, 10)
            }
            .navigationTitle("选择日期")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }
}
