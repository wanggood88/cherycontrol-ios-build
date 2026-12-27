import SwiftUI

/// 保养记录页：本机按 VIN 保存，支持新增、编辑、删除与下次保养提醒。
struct MaintenanceView: View {
    let car: Vehicle
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var records: [MaintenanceRecord] = []
    @State private var showNewRecord = false
    @State private var editingRecord: MaintenanceRecord?
    @State private var pendingDelete: MaintenanceRecord?
    @State private var loaded = false
    @State private var syncing = false
    @State private var syncMessage: String?
    @State private var syncError: String?

    private let store = MaintenanceStore()

    var body: some View {
        let theme = StudioTheme(scheme: colorScheme)
        ZStack {
            StudioBackdrop(theme: theme)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    reminderCard(theme: theme)
                    summaryCard(theme: theme)
                    cloudSyncCard(theme: theme)
                    StudioSectionHeader(title: "保养历史", theme: theme, subtitle: "共 \(records.count) 条")
                    if records.isEmpty {
                        emptyCard(theme: theme)
                    } else {
                        ForEach(records) { record in
                            recordCard(record, theme: theme)
                        }
                    }
                    Text("手动记录只保存在本机；云端同步的保养履历来自奇瑞汽车 App 账号，不会上传本机数据。下次保养日期/里程未填写时，按 6 个月 / 5000 km 估算。")
                        .font(.caption2)
                        .foregroundStyle(theme.secondaryText)
                        .padding(.horizontal, 6)
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 30)
            }
        }
        .navigationTitle("保养记录")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editingRecord = nil
                    showNewRecord = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("添加保养记录")
            }
        }
        .onAppear {
            loadIfNeeded()
            Task { await LocalReminderCenter.shared.refreshMaintenance(car: car, snapshot: model.snapshot) }
        }
        .sheet(isPresented: $showNewRecord) {
            MaintenanceEditorSheet(car: car, existing: nil, onSave: save)
        }
        .sheet(item: $editingRecord) { record in
            MaintenanceEditorSheet(car: car, existing: record, onSave: save)
        }
        .confirmationDialog(
            pendingDelete == nil ? "删除这条保养记录？" : "删除 \(pendingDelete?.date.formatted(date: .abbreviated, time: .omitted) ?? "") 的保养记录？",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                if let target = pendingDelete {
                    records = store.delete(id: target.id, vin: car.vin)
                    refreshReminders()
                }
                pendingDelete = nil
            }
            Button("取消", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("删除后无法恢复。")
        }
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        let saved = store.load(vin: car.vin)
        if saved.isEmpty && model.isDemo {
            records = MaintenanceStore.demoRecords()
        } else {
            records = saved
        }
    }

    private func save(_ record: MaintenanceRecord) {
        records = store.upsert(record, vin: car.vin)
        refreshReminders()
    }

    private func refreshReminders() {
        let snapshot = model.snapshot
        Task { await LocalReminderCenter.shared.refreshMaintenance(car: car, snapshot: snapshot) }
    }

    @MainActor
    private func syncFromCloud() async {
        guard !syncing else { return }
        syncing = true
        syncError = nil
        defer { syncing = false }
        do {
            let result = try await model.loadCloudMaintenance(for: car)
            if result.records.isEmpty {
                syncMessage = result.total > 0
                    ? "云端共有 \(result.total) 条记录，但都不是这辆车（VIN）的保养履历。"
                    : "云端暂无保养履历记录。"
            } else {
                let merged = store.mergeCloud(result.records, vin: car.vin)
                records = merged.records
                refreshReminders()
                var parts = ["已同步 \(result.records.count) 条云端履历"]
                if merged.added > 0 { parts.append("新增 \(merged.added) 条") }
                if merged.updated > 0 { parts.append("更新 \(merged.updated) 条") }
                let ignored = max(0, result.total - result.records.count)
                if ignored > 0 { parts.append("已忽略其他车辆 \(ignored) 条") }
                syncMessage = parts.joined(separator: " · ") + "（\(Date().formatted(date: .omitted, time: .shortened))）"
            }
        } catch {
            syncError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    // MARK: - 下次保养提醒

    private func reminderInfo() -> (title: String, detail: String, urgent: Bool, known: Bool) {
        guard let latest = records.first else {
            return ("暂无保养记录", "添加第一条记录后自动计算下次保养提醒", false, false)
        }
        let nextKm = latest.suggestedNextKm
        let nextDate = latest.suggestedNextDate
        let currentKm = MaintenanceRecord.parseKm(model.snapshot.odometerKm)
        let calendar = Calendar(identifier: .gregorian)
        let now = Date()

        var parts: [String] = []
        var urgent = false

        if let nextKm {
            if let currentKm {
                let remainKm = nextKm - currentKm
                if remainKm <= 0 {
                    parts.append("已超过建议保养里程 \(abs(remainKm)) km（建议 \(nextKm) km）")
                    urgent = true
                } else if remainKm <= 500 {
                    parts.append("距建议保养里程还剩 \(remainKm) km（建议 \(nextKm) km）")
                    urgent = true
                } else {
                    parts.append("下次保养里程 \(nextKm) km · 还剩 \(remainKm) km")
                }
            } else {
                parts.append("下次保养里程 \(nextKm) km（当前里程未上报）")
            }
        }

        if let nextDate {
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: nextDate)).day ?? 0
            let dateText = nextDate.formatted(date: .abbreviated, time: .omitted)
            if days < 0 {
                parts.append("已超过建议保养日期 \(abs(days)) 天（\(dateText)）")
                urgent = true
            } else if days == 0 {
                parts.append("今天到期（\(dateText)）")
                urgent = true
            } else if days <= 30 {
                parts.append("距建议保养日期还有 \(days) 天（\(dateText)）")
                urgent = true
            } else {
                parts.append("下次保养日期 \(dateText) · 还有 \(days) 天")
            }
        }

        if parts.isEmpty {
            return ("暂无下次保养建议", "编辑最近一条记录，填写下次保养日期或里程", false, true)
        }
        return (urgent ? "需要关注保养计划" : "下次保养计划", parts.joined(separator: "\n"), urgent, true)
    }

    private func reminderCard(theme: StudioTheme) -> some View {
        let info = reminderInfo()
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                GlassIconTile(icon: info.urgent ? "exclamationmark.triangle.fill" : "wrench.and.screwdriver.fill",
                              tint: info.urgent ? theme.statusWarn : theme.accent, theme: theme, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(info.title)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(theme.primaryText)
                    Text(records.first.map { "最近保养 · " + $0.date.formatted(date: .abbreviated, time: .omitted) } ?? "保养提醒")
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                }
                Spacer(minLength: 0)
            }
            Text(info.detail)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(info.urgent ? theme.statusWarn : theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Text("可在「我的 → 偏好与工具」开启本机提醒，保养到期前 3 天、到期当天与里程临近时通过通知中心提示。")
                .font(.caption2)
                .foregroundStyle(theme.tertiaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(theme, radius: 26, tint: info.urgent ? theme.statusWarn : theme.accent)
    }

    // MARK: - 统计

    private var totalCostText: String {
        let total = records.compactMap(\.costValue).reduce(0, +)
        guard total > 0 else { return "—" }
        return String(format: "¥%.0f", total)
    }

    // MARK: - 云端同步

    private func cloudSyncCard(theme: StudioTheme) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                Task { await syncFromCloud() }
            } label: {
                HStack(spacing: 10) {
                    GlassIconTile(icon: "icloud.and.arrow.down", tint: theme.accent, theme: theme, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(syncing ? "正在读取保养履历…" : "从云端同步保养履历")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(theme.primaryText)
                        Text("读取奇瑞汽车 App 账号下的维保结算记录，自动合并重复项")
                            .font(.caption2)
                            .foregroundStyle(theme.secondaryText)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    if syncing {
                        ProgressView().tint(theme.accent)
                    } else {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(theme.secondaryText)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(syncing || model.isBusy)

            if let syncMessage {
                Text(syncMessage)
                    .font(.caption2)
                    .foregroundStyle(theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let syncError {
                Text(syncError)
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(theme, radius: 24)
    }

    private func summaryCard(theme: StudioTheme) -> some View {
        HStack(spacing: 0) {
            statColumn(value: "\(records.count)", unit: "次保养", theme: theme)
            statDivider(theme: theme)
            statColumn(value: totalCostText, unit: "累计花费", theme: theme)
            statDivider(theme: theme)
            statColumn(value: records.first?.odometerText ?? "—", unit: "最近保养里程", theme: theme)
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 8)
        .glassCard(theme, radius: 24)
    }

    private func statColumn(value: String, unit: String, theme: StudioTheme) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(unit)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(theme.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }

    private func statDivider(theme: StudioTheme) -> some View {
        Rectangle()
            .fill(theme.divider)
            .frame(width: 1, height: 30)
    }

    // MARK: - 记录列表

    private func emptyCard(theme: StudioTheme) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(theme.accent.opacity(0.8))
            Text("还没有保养记录")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.primaryText)
            Text("点击右上角 + 手动记录，或使用上方「从云端同步保养履历」。")
                .font(.caption)
                .foregroundStyle(theme.secondaryText)
            Button {
                editingRecord = nil
                showNewRecord = true
            } label: {
                Label("添加第一条记录", systemImage: "plus.circle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(theme.accent)
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 16)
        .glassCard(theme, radius: 24)
    }

    private func recordCard(_ record: MaintenanceRecord, theme: StudioTheme) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(record.date.formatted(date: .abbreviated, time: .omitted))
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(theme.primaryText)
                if record.isFromCloud {
                    Text("云端")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(theme.accent.opacity(0.14), in: Capsule())
                }
                Spacer(minLength: 4)
                if let cost = record.costValue {
                    Text(String(format: "¥%.0f", cost))
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(theme.accent)
                }
            }
            HStack(spacing: 6) {
                Label(record.odometerText, systemImage: "gauge.with.needle")
                if !record.shop.isEmpty {
                    Text("·")
                    Text(record.shop).lineLimit(1)
                }
            }
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(theme.secondaryText)

            if !record.items.isEmpty {
                itemChips(record.items, theme: theme)
            }

            if !record.note.isEmpty {
                Text(record.note)
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if record.nextDueDate != nil || record.nextDueKm != nil {
                HStack(spacing: 6) {
                    Image(systemName: "calendar.badge.clock")
                    Text(nextPlanText(record))
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.secondaryText)
            }

            HStack(spacing: 14) {
                Button {
                    editingRecord = record
                } label: {
                    Label("编辑", systemImage: "pencil")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(theme.accent)
                }
                Button {
                    pendingDelete = record
                } label: {
                    Label("删除", systemImage: "trash")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.red.opacity(0.85))
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 2)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(theme, radius: 24)
    }

    private func itemChips(_ items: [String], theme: StudioTheme) -> some View {
        let shown = Array(items.prefix(4))
        let extra = items.count - shown.count
        return HStack(spacing: 6) {
            ForEach(shown, id: \.self) { item in
                Text(item)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.primaryText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(theme.accent.opacity(0.14), in: Capsule())
                    .lineLimit(1)
            }
            if extra > 0 {
                Text("+\(extra)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.secondaryText)
            }
        }
    }

    private func nextPlanText(_ record: MaintenanceRecord) -> String {
        var parts: [String] = []
        if let date = record.nextDueDate { parts.append(date.formatted(date: .abbreviated, time: .omitted)) }
        if let km = record.nextDueKm { parts.append("\(km) km") }
        return "下次保养：" + parts.joined(separator: " / ")
    }
}

// MARK: - 编辑表单

private struct MaintenanceEditorSheet: View {
    let car: Vehicle
    let existing: MaintenanceRecord?
    let onSave: (MaintenanceRecord) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var date: Date
    @State private var odometerText: String
    @State private var items: [String]
    @State private var customItem: String
    @State private var cost: String
    @State private var shop: String
    @State private var note: String
    @State private var hasNextDate: Bool
    @State private var nextDate: Date
    @State private var hasNextKm: Bool
    @State private var nextKmText: String

    init(car: Vehicle, existing: MaintenanceRecord?, onSave: @escaping (MaintenanceRecord) -> Void) {
        self.car = car
        self.existing = existing
        self.onSave = onSave
        let record = existing
        let baseDate = record?.date ?? Date()
        let calendar = Calendar(identifier: .gregorian)
        _date = State(initialValue: baseDate)
        _odometerText = State(initialValue: record?.odometerKm.map { String($0) } ?? "")
        _items = State(initialValue: record?.items ?? [])
        _customItem = State(initialValue: "")
        _cost = State(initialValue: record?.cost ?? "")
        _shop = State(initialValue: record?.shop ?? "")
        _note = State(initialValue: record?.note ?? "")
        _hasNextDate = State(initialValue: record?.nextDueDate != nil)
        _nextDate = State(initialValue: record?.nextDueDate ?? calendar.date(byAdding: .month, value: 6, to: baseDate) ?? baseDate)
        _hasNextKm = State(initialValue: record?.nextDueKm != nil)
        _nextKmText = State(initialValue: record?.nextDueKm.map { String($0) } ?? (record?.odometerKm.map { String($0 + 5000) } ?? ""))
    }

    var body: some View {
        let theme = StudioTheme(scheme: colorScheme)
        NavigationStack {
            Form {
                Section("基本信息") {
                    DatePicker("保养日期", selection: $date, in: ...Date(), displayedComponents: .date)
                    TextField("里程（km）", text: $odometerText)
                        .keyboardType(.numberPad)
                    TextField("花费（元）", text: $cost)
                        .keyboardType(.decimalPad)
                    TextField("门店 / 服务站", text: $shop)
                }

                Section("保养项目") {
                    itemPicker(theme: theme)
                    if !items.isEmpty {
                        selectedItems(theme: theme)
                    }
                    HStack(spacing: 8) {
                        TextField("自定义项目", text: $customItem)
                        Button("添加") { addCustomItem() }
                            .disabled(customItem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                Section("下次保养提醒（可选）") {
                    Toggle("设置下次保养日期", isOn: $hasNextDate)
                    if hasNextDate {
                        DatePicker("下次保养日期", selection: $nextDate, displayedComponents: .date)
                    }
                    Toggle("设置下次保养里程", isOn: $hasNextKm)
                    if hasNextKm {
                        TextField("下次保养里程（km）", text: $nextKmText)
                            .keyboardType(.numberPad)
                    }
                }

                Section("备注") {
                    TextField("其他要记录的内容", text: $note, axis: .vertical)
                        .lineLimit(2...5)
                }
            }
            .navigationTitle(existing == nil ? "添加保养记录" : "编辑保养记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { saveAndClose() }
                        .fontWeight(.semibold)
                }
            }
            .tint(theme.accent)
        }
    }

    private func itemPicker(theme: StudioTheme) -> some View {
        let columns = [GridItem(.adaptive(minimum: 76), spacing: 8)]
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
            ForEach(MaintenanceRecord.presets, id: \.self) { preset in
                let selected = items.contains(preset)
                Button {
                    toggle(preset)
                } label: {
                    Text(preset)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(selected ? Color.white : theme.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(selected ? theme.accent : theme.tileSurface, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
    }

    private func selectedItems(theme: StudioTheme) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(items, id: \.self) { item in
                    HStack(spacing: 4) {
                        Text(item).font(.system(size: 12, weight: .medium))
                        Button {
                            items.removeAll { $0 == item }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12))
                        }
                        .buttonStyle(.plain)
                    }
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(theme.accent.opacity(0.14), in: Capsule())
                }
            }
        }
    }

    private func toggle(_ item: String) {
        if let index = items.firstIndex(of: item) {
            items.remove(at: index)
        } else {
            items.append(item)
        }
    }

    private func addCustomItem() {
        let text = customItem.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !items.contains(text) else { return }
        items.append(text)
        customItem = ""
    }

    private func saveAndClose() {
        let trimmedShop = shop.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCost = cost.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        var record = existing ?? MaintenanceRecord(date: date)
        record.date = date
        record.odometerKm = MaintenanceRecord.parseKm(odometerText)
        record.items = items
        record.cost = trimmedCost
        record.shop = trimmedShop
        record.note = trimmedNote
        record.nextDueDate = hasNextDate ? nextDate : nil
        record.nextDueKm = hasNextKm ? MaintenanceRecord.parseKm(nextKmText) : nil
        onSave(record)
        dismiss()
    }
}
