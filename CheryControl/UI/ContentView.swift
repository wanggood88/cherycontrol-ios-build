import CheryVehicleSDK
import MapKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Adaptive Studio Theme (iOS 26 Liquid Glass inspired)

struct StudioTheme {
    let scheme: ColorScheme

    var isDark: Bool { scheme == .dark }

    private var skin: SkinColors {
        SkinStore.shared.current.colors(isDark: isDark)
    }

    var background: Color { skin.background }

    /// 极光背景主色与辅色
    var aurora: Color { skin.aurora }

    var auroraSecondary: Color { skin.auroraSecondary }

    /// 不透明卡片底色（用于暂未玻璃化的页面）
    var dockSurface: Color {
        isDark ? Color(red: 0.086, green: 0.094, blue: 0.125) : Color.white
    }

    var tileSurface: Color {
        isDark ? Color.white.opacity(0.065) : Color(red: 0.929, green: 0.941, blue: 0.965)
    }

    var pillSurface: Color {
        isDark ? Color.white.opacity(0.085) : Color.white.opacity(0.92)
    }

    var primaryText: Color {
        isDark ? .white : Color(red: 0.055, green: 0.063, blue: 0.094)
    }

    var secondaryText: Color {
        isDark ? Color.white.opacity(0.62) : Color.black.opacity(0.52)
    }

    var tertiaryText: Color {
        isDark ? Color.white.opacity(0.36) : Color.black.opacity(0.32)
    }

    var divider: Color {
        isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.06)
    }

    /// 玻璃描边：左上高光 → 右下淡出
    var glassBorder: LinearGradient {
        LinearGradient(
            colors: isDark
                ? [Color.white.opacity(0.26), Color.white.opacity(0.06)]
                : [Color.white.opacity(1.0), Color.white.opacity(0.38), Color.black.opacity(0.05)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var borderGradient: LinearGradient { glassBorder }

    var cardShadow: Color {
        isDark ? Color.clear : Color.black.opacity(0.07)
    }

    var glassShadow: Color {
        isDark ? Color.black.opacity(0.42) : Color.black.opacity(0.10)
    }

    var accent: Color { skin.accent }

    var accentGradient: LinearGradient {
        LinearGradient(
            colors: [skin.accentGradientStart, skin.accentGradientEnd],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var statusReady: Color { skin.statusReady }

    var statusWarn: Color { skin.statusWarn }

    var carImageName: String {
        isDark ? "StudioSUV" : "StudioSUVLight"
    }
}

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var quickActions = HomeQuickActionCoordinator.shared
    @State private var homeQuickAction: PreparedHomeQuickAction?
    private var installedIdentity: String {
        SupporterPresentationPolicy.identity(version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "", build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "")
    }
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = StudioTheme(scheme: colorScheme)
        Group {
            if model.loggedIn {
                MainTabView()
            } else {
                LoginView()
            }
        }
        .tint(theme.accent)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                model.requestAutomaticRefresh()
            }
        }
        .onReceive(quickActions.$pendingType) { type in
            guard type != nil, let entry = quickActions.take() else { return }
            Task {
                if let car = await model.prepareHomeQuickAction(entry), !Task.isCancelled {
                    homeQuickAction = PreparedHomeQuickAction(entry: entry, vehicle: car)
                }
            }
        }
        .confirmationDialog(
            homeQuickAction.map { "执行桌面快捷操作「\($0.entry.title)」？" } ?? "确认桌面快捷操作",
            isPresented: Binding(
                get: { homeQuickAction != nil },
                set: { if !$0 { homeQuickAction = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let request = homeQuickAction {
                Button("确认执行", role: request.entry.action?.isHighRisk == true ? .destructive : nil) {
                    homeQuickAction = nil
                    Task { await model.executeHomeQuickAction(request.entry, vehicleID: request.vehicle.controlID) }
                }
            }
            Button("取消", role: .cancel) { homeQuickAction = nil }
        } message: {
            if let request = homeQuickAction {
                Text("\(request.vehicle.name) · VIN 尾号 \(request.vehicle.shortVIN)")
            }
        }
        .alert(
            model.showsBiometricReloginPrompt ? "登录已失效" : "提示",
            isPresented: Binding(
                get: { model.alertMessage != nil },
                set: { if !$0 { model.dismissAlert() } }
            )
        ) {
            if model.showsBiometricReloginPrompt {
                Button("使用\(model.biometricName)登录") { model.reloginWithBiometricsFromPrompt() }
                Button("稍后再说", role: .cancel) { model.dismissAlert() }
            } else {
                Button("知道了") { model.dismissAlert() }
            }
        } message: {
            Text(model.alertMessage ?? "")
        }
    }
}

private struct PreparedHomeQuickAction {
    let entry: HomeQuickAction
    let vehicle: Vehicle
}

// MARK: - 3-Tab Shell (爱车 / 车辆 / 我的)

struct MainTabView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var skinStore = SkinStore.shared
    @State private var selection: AppTab = .garage
    @State private var tabToast: AppTab?
    @State private var toastSerial = 0

    var body: some View {
        let theme = StudioTheme(scheme: colorScheme)
        ZStack(alignment: .bottom) {
            TabView(selection: $selection) {
                GarageView()
                    .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 64) }
                    .tag(AppTab.garage)
                    .toolbar(.hidden, for: .tabBar)

                VehicleTabView()
                    .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 64) }
                    .tag(AppTab.vehicle)
                    .toolbar(.hidden, for: .tabBar)

                ProfileTabView()
                    .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 64) }
                    .tag(AppTab.profile)
                    .toolbar(.hidden, for: .tabBar)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .tint(theme.accent)
            .id(skinStore.current.rawValue)

            StudioFloatingTabBar(selection: $selection, theme: theme)
        }
        .overlay(alignment: .top) {
            if let tab = tabToast {
                tabToastView(tab, theme: theme)
                    .padding(.top, 8)
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
                    .allowsHitTesting(false)
            }
        }
        .onChange(of: selection) { _, next in
            showTabToast(next)
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    /// 切换标签（点击或左右滑动）后短暂显示当前标签名字，随后自动淡出。
    private func showTabToast(_ tab: AppTab) {
        toastSerial += 1
        let serial = toastSerial
        withAnimation(.snappy(duration: 0.24)) { tabToast = tab }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_300_000_000)
            guard serial == toastSerial else { return }
            withAnimation(.easeOut(duration: 0.32)) { tabToast = nil }
        }
    }

    private func tabToastView(_ tab: AppTab, theme: StudioTheme) -> some View {
        HStack(spacing: 7) {
            Image(systemName: tab.icon)
                .font(.system(size: 14, weight: .semibold))
            Text(tab.title)
                .font(.system(size: 16, weight: .bold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .frame(height: 42)
        .background(Capsule(style: .continuous).fill(theme.accentGradient))
        .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.3), lineWidth: 1))
        .shadow(color: theme.accent.opacity(0.45), radius: 18, x: 0, y: 8)
    }
}

// MARK: - Login

struct LoginView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var phone = ""
    @State private var password = ""
    @State private var smsCode = ""
    @State private var imageCode = ""
    @State private var useSMS = false

    private var biometryIcon: String {
        model.biometricName == "触控 ID" ? "touchid" : "faceid"
    }

    private var canSubmit: Bool {
        guard !model.isBusy, !model.biometricBusy, phone.count == 11 else { return false }
        return useSMS ? smsCode.count >= 4 : !password.isEmpty
    }

    var body: some View {
        let theme = StudioTheme(scheme: colorScheme)
        ZStack {
            StudioBackdrop(theme: theme)
            ScrollView {
                VStack(spacing: 20) {
                    hero(theme: theme)
                    channelPicker(theme: theme)
                    modePicker(theme: theme)
                    credentialsCard(theme: theme)
                    if let hint = model.smsHint {
                        Text(hint)
                            .font(.caption)
                            .foregroundStyle(theme.accent)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                    }
                    actions(theme: theme)
                    Text("登录后可在「我的 → 偏好与工具」开启\(model.biometricName)登录：保存本机登录凭据，账号在其他设备登录把本机顶下线或退出登录后，可在登录页用\(model.biometricName)快速重新登录。")
                        .font(.caption2)
                        .foregroundStyle(theme.secondaryText)
                        .multilineTextAlignment(.center)
                    Text("非官方独立客户端 · 凭证安全保存在本机钥匙串。")
                        .font(.caption2)
                        .foregroundStyle(theme.tertiaryText)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 22)
                .padding(.top, 28)
                .padding(.bottom, 36)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .sheet(item: Binding(get: { model.pendingSMSChallenge }, set: { if $0 == nil { model.cancelSMSChallenge() } }), onDismiss: { model.cancelSMSChallenge() }) { request in
            SliderCaptchaView(session: request.session) { result in
                Task { await model.completeSMSChallenge(request, result: result, currentPhone: phone) }
            }
        }
        .onChange(of: phone) { _, _ in model.cancelSMSChallenge() }
        .onChange(of: useSMS) { _, enabled in
            if !enabled { model.cancelSMSChallenge() }
        }
        .onAppear { prefillSavedPhone() }
        .onChange(of: model.biometricSavedPhone) { _, _ in prefillSavedPhone() }
        .onChange(of: model.provider) { _, _ in prefillSavedPhone() }
        .onDisappear { model.cancelSMSChallenge() }
    }

    private func prefillSavedPhone() {
        if phone.isEmpty, let saved = model.biometricSavedPhone { phone = saved }
    }

    private func hero(theme: StudioTheme) -> some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(theme.accentGradient)
                    .frame(width: 78, height: 78)
                    .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Color.white.opacity(0.4), lineWidth: 1))
                    .shadow(color: theme.accent.opacity(0.45), radius: 20, x: 0, y: 10)
                Image(systemName: "car.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.white)
            }
            VStack(spacing: 5) {
                Text("奇控")
                    .font(.system(size: 32, weight: .heavy, design: .rounded))
                    .foregroundStyle(theme.primaryText)
                Text("连接你的爱车 · 随时掌握车况与远程控制")
                    .font(.subheadline)
                    .foregroundStyle(theme.secondaryText)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private func channelPicker(theme: StudioTheme) -> some View {
        HStack(spacing: 4) {
            ForEach(VehicleProvider.allCases, id: \.self) { provider in
                let active = model.provider == provider
                Button {
                    Task { await model.switchProvider(provider) }
                } label: {
                    Text(provider.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(active ? .white : theme.secondaryText)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background {
                            if active {
                                Capsule(style: .continuous)
                                    .fill(theme.accentGradient)
                                    .shadow(color: theme.accent.opacity(0.35), radius: 8, x: 0, y: 3)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(model.isBusy)
            }
        }
        .padding(4)
        .glassPill(theme)
    }

    private func modePicker(theme: StudioTheme) -> some View {
        HStack(spacing: 4) {
            modeButton(title: "密码登录", active: !useSMS, theme: theme) { useSMS = false }
            modeButton(title: "短信验证码", active: useSMS, theme: theme) { useSMS = true }
        }
        .padding(4)
        .background(theme.tileSurface, in: Capsule(style: .continuous))
        .overlay(Capsule(style: .continuous).strokeBorder(theme.borderGradient, lineWidth: 0.8))
    }

    private func modeButton(title: String, active: Bool, theme: StudioTheme, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(active ? theme.primaryText : theme.secondaryText)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background {
                    if active {
                        Capsule(style: .continuous)
                            .fill(theme.isDark ? Color.white.opacity(0.14) : Color.white)
                            .shadow(color: theme.cardShadow, radius: 6, x: 0, y: 2)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func credentialsCard(theme: StudioTheme) -> some View {
        VStack(spacing: 0) {
            fieldRow(icon: "iphone", theme: theme) {
                TextField("11 位手机号", text: $phone)
                    .accessibilityIdentifier("loginPhone")
                    .keyboardType(.phonePad)
                    .textContentType(.username)
                    .font(.system(size: 16, weight: .medium))
            }
            rowDivider(theme: theme)
            if useSMS {
                if model.provider == .qq {
                    fieldRow(icon: "photo", theme: theme) {
                        TextField("图形验证码", text: $imageCode)
                            .font(.system(size: 16, weight: .medium))
                        Button("获取图片") {
                            Task { await model.requestQQImage(phone: phone) }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.accent)
                        .disabled(phone.count != 11 || model.isBusy)
                    }
                    if let b64 = model.qqImageBase64,
                       let data = Data(base64Encoded: b64),
                       let uiImage = UIImage(data: data) {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFit()
                            .frame(height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .padding(.horizontal, 16)
                            .padding(.bottom, 10)
                    }
                    rowDivider(theme: theme)
                }
                fieldRow(icon: "message", theme: theme) {
                    TextField("短信验证码", text: $smsCode)
                        .keyboardType(.numberPad)
                        .font(.system(size: 16, weight: .medium))
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        let remaining = model.smsCooldownSeconds
                        Button(remaining > 0 ? "\(remaining)s" : "发送验证码") {
                            Task { await model.requestSMSCode(phone: phone, imageCode: imageCode) }
                        }
                        .accessibilityIdentifier("loginSendSMS")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(remaining > 0 ? theme.tertiaryText : theme.accent)
                        .disabled(phone.count != 11 || remaining > 0 || model.isBusy)
                    }
                    .fixedSize()
                }
            } else {
                fieldRow(icon: "lock", theme: theme) {
                    SecureField("账号密码", text: $password)
                        .textContentType(.password)
                        .font(.system(size: 16, weight: .medium))
                }
            }
        }
        .glassCard(theme, radius: 26)
    }

    private func fieldRow<Content: View>(icon: String, theme: StudioTheme, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.secondaryText)
                .frame(width: 20)
            content()
                .foregroundStyle(theme.primaryText)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
    }

    private func rowDivider(theme: StudioTheme) -> some View {
        Divider().overlay(theme.divider).padding(.leading, 48)
    }

    private func actions(theme: StudioTheme) -> some View {
        VStack(spacing: 12) {
            if model.biometricLoginAvailable {
                VStack(spacing: 8) {
                    Button {
                        Task { await model.loginWithBiometrics() }
                    } label: {
                        HStack(spacing: 8) {
                            if model.biometricBusy {
                                ProgressView().tint(theme.accent)
                            } else {
                                Image(systemName: biometryIcon)
                                    .font(.system(size: 18, weight: .semibold))
                            }
                            Text(model.biometricBusy ? "正在验证\(model.biometricName)…" : "使用\(model.biometricName)登录")
                                .font(.system(size: 16, weight: .semibold))
                        }
                        .foregroundStyle(theme.accent)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .glassPill(theme)
                    }
                    .buttonStyle(StudioPressStyle())
                    .disabled(model.biometricBusy || model.isBusy)
                    .accessibilityIdentifier("loginBiometricButton")

                    if let phone = model.biometricSavedPhone {
                        Text("已保存账号 \(BiometricCredential.masked(phone)) · 被顶下线或退出后可直接验证登录")
                            .font(.caption2)
                            .foregroundStyle(theme.secondaryText)
                            .multilineTextAlignment(.center)
                    }
                    if let error = model.biometricError, !error.isEmpty {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            StudioPrimaryButton(
                title: model.isBusy ? "正在登录…" : "登录",
                icon: model.isBusy ? nil : "arrow.right",
                theme: theme,
                isLoading: model.isBusy,
                enabled: canSubmit
            ) {
                let pwd = password
                password = ""
                Task {
                    if useSMS {
                        await model.loginSMS(phone: phone, code: smsCode)
                    } else {
                        await model.login(phone: phone, password: pwd)
                    }
                }
            }
            Button {
                model.enterDemo()
            } label: {
                Label("体验演示车辆", systemImage: "play.circle")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.primaryText)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .glassPill(theme)
            }
            .buttonStyle(StudioPressStyle())
            .disabled(model.isBusy)
        }
    }
}

// MARK: - Tab 1: Garage Console

struct GarageView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("chery.colorScheme") private var colorSchemeMode = "system"
    @AppStorage("chery.holdEngineControl") private var holdEngineControl = true
    @AppStorage("chery.holdUnlockControl") private var holdUnlockControl = true
    @AppStorage("chery.tyreUnit") private var tyreUnitRaw = TyrePressureUnit.bar.rawValue
    @ObservedObject private var macroStore = VehicleMacroStore.shared
    @ObservedObject private var homeTopLayout = HomeTopLayoutStore.shared
    @State private var pendingConfirm: VehicleAction?
    @State private var pendingMacro: VehicleMacro?
    @State private var editingMacro: VehicleMacro?
    @State private var showingNewMacro = false
    @State private var showHomeTopLayout = false
    @State private var showClimate = false
    @State private var closureOperation: String?
    @State private var showLocation = false
    @State private var showTripHistory = false
    @State private var moduleOrder: [HomeModule] = HomeModuleOrderStore.load()
    @State private var draggingModule: HomeModule?
    @State private var moduleEditMode = false
    @AppStorage("chery.theftAlarmLastSet") private var theftAlarmLastSet = ""
    #if BLUETOOTH_KEYS_ENABLED
    @State private var showBluetoothKey = false
    #endif

    private let gridColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
    ]

    var body: some View {
        let theme = StudioTheme(scheme: colorScheme)
        let palette = HudPalette(theme: theme)
        GeometryReader { geo in
            let layout = CockpitLayout(size: geo.size)
            ZStack(alignment: .top) {
                HudBackdrop(palette: palette)
                if let car = model.selected {
                    if layout.isLandscape {
                        landscapeCockpit(car: car, theme: theme, palette: palette, size: geo.size)
                    } else {
                        portraitCockpit(car: car, theme: theme, palette: palette, size: geo.size)
                    }
                } else {
                    emptyCockpit(palette: palette)
                }
                hudBanner(theme: theme, compact: layout.isLandscape)
            }
        }
        .animation(.snappy(duration: 0.25), value: model.banner)
        .onAppear { model.requestAutomaticRefresh() }
        .onChange(of: moduleOrder) { _, next in HomeModuleOrderStore.save(next) }
        .task(id: model.selected?.vin ?? "") {
            guard let car = model.selected, !car.vin.isEmpty else { return }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await ParkingBackdropStore.shared.refreshIfNeeded(vin: car.vin, model: model)
        }
        .confirmationDialog(closureOperation == "tailgate" ? "尾门控制" : "天窗控制", isPresented: Binding(get: { closureOperation != nil }, set: { if !$0 { closureOperation = nil } }), titleVisibility: .visible) {
            if closureOperation == "tailgate", let car = model.selected {
                if model.permissions(for: car).allows("basic:tailgateOpen", vehicle: car) {
                    Button("打开尾门") { closureOperation = nil; trigger(.tailgateOpen) }
                }
                if model.permissions(for: car).allows("basic:tailgateClose", vehicle: car) {
                    Button("关闭尾门") { closureOperation = nil; trigger(.tailgateClose) }
                }
            } else if let car = model.selected {
                Button("打开天窗") { closureOperation = nil; sendSunroof("1", title: "打开天窗", car: car) }
                Button("天窗通风") { closureOperation = nil; sendSunroof("2", title: "天窗通风", car: car) }
                Button("关闭天窗") { closureOperation = nil; sendSunroof("0", title: "关闭天窗", car: car) }
            }
            Button("取消", role: .cancel) { closureOperation = nil }
        } message: { Text("仅适用于车辆具备对应硬件及远控权限的情况；尾门解锁不等于电动开闭。") }

        .confirmationDialog(
            pendingConfirm.map { "确认\($0.title)？" } ?? "确认操作",
            isPresented: Binding(
                get: { pendingConfirm != nil },
                set: { if !$0 { pendingConfirm = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let action = pendingConfirm {
                Button("确认\(action.title)", role: action == .engineStart || action == .unlock ? .destructive : nil) {
                    pendingConfirm = nil
                    Task { await model.perform(action, airTemp: model.airTemperature) }
                }
            }
            Button("取消", role: .cancel) { pendingConfirm = nil }
        } message: {
            if let action = pendingConfirm {
                Text(model.isDemo ? "演示模式：仅模拟更新界面状态。" : action.confirmHint(for: model.selected))
            }
        }
        .confirmationDialog(
            pendingMacro.map { "执行「\($0.name)」？" } ?? "确认执行组合",
            isPresented: Binding(
                get: { pendingMacro != nil },
                set: { if !$0 { pendingMacro = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let macro = pendingMacro {
                Button("按顺序执行（\(macro.steps.count) 步）") {
                    pendingMacro = nil
                    macroStore.run(macro, model: model)
                }
                Button("编辑此组合") {
                    editingMacro = macro
                    pendingMacro = nil
                }
            }
            Button("取消", role: .cancel) { pendingMacro = nil }
        } message: {
            if let macro = pendingMacro {
                Text("将依次执行：\(macro.summary)\n若任一步骤失败或未确认，会自动停止后续步骤。")
            }
        }
        .sheet(isPresented: $showingNewMacro) {
            MacroEditorSheet(existing: nil)
        }
        .sheet(item: $editingMacro) { macro in
            MacroEditorSheet(existing: macro)
        }
        .sheet(isPresented: $showClimate) {
            ClimateSheet()
                .environmentObject(model)
                .presentationDetents([.medium])
        }
        .sheet(isPresented: $showTripHistory) {
            NavigationStack {
                if let car = model.selected {
                    TripHistoryView(car: car)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("关闭") { showTripHistory = false }
                            }
                        }
                }
            }
            .environmentObject(model)
        }
        .sheet(isPresented: $showLocation) {
            LocationSheet()
                .environmentObject(model)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showHomeTopLayout) {
            NavigationStack {
                HomeTopLayoutSettingsView()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("完成") { showHomeTopLayout = false }
                        }
                    }
            }
            .environmentObject(model)
        }
        #if BLUETOOTH_KEYS_ENABLED
        .sheet(isPresented: $showBluetoothKey) {
            NavigationStack {
                SelfKeyView()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("关闭") { showBluetoothKey = false }
                        }
                    }
            }
            .environmentObject(model)
        }
        #endif
    }

    // MARK: - 单一座舱页（自动适配横竖屏）

    private func portraitCockpit(car: Vehicle, theme: StudioTheme, palette: HudPalette, size: CGSize) -> some View {
        let stageHeight = min(max(size.height * 0.42, 264), 356)
        return ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 12) {
                hudTopBar(car: car, palette: palette)
                hudTelemetry(car: car, theme: theme, palette: palette)
                hudNotices(car: car, theme: theme, palette: palette)
                hudStage(car: car, theme: theme, palette: palette, maxHeight: stageHeight, widthFill: 1.0, heightFill: 0.98)
                    .frame(height: stageHeight)
                reorderableModules(car: car, theme: theme, palette: palette, compact: false)
                hudMacrosRow(palette: palette)
                hudFooter(palette: palette)
            }
            .padding(.horizontal, 16)
            .padding(.top, 2)
            .padding(.bottom, 18)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await model.refresh() }
    }

    private func landscapeCockpit(car: Vehicle, theme: StudioTheme, palette: HudPalette, size: CGSize) -> some View {
        let rightWidth = max(292, min(size.width * 0.43, 420))
        return VStack(spacing: 6) {
            hudTopBar(car: car, palette: palette)
                .padding(.horizontal, 16)
                .padding(.top, 2)
            HStack(alignment: .top, spacing: 12) {
                hudStage(car: car, theme: theme, palette: palette, maxHeight: nil)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 10) {
                        hudTelemetry(car: car, theme: theme, palette: palette)
                        hudNotices(car: car, theme: theme, palette: palette)
                        reorderableModules(car: car, theme: theme, palette: palette, compact: true)
                        hudMacrosRow(palette: palette)
                        hudFooter(palette: palette)
                    }
                    .padding(.bottom, 14)
                }
                .frame(width: rightWidth)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 6)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: - 可拖动排序的座舱模块（车辆控制 / 胎压 / 车辆安全）

    @ViewBuilder
    private func homeModuleView(_ module: HomeModule, car: Vehicle, theme: StudioTheme, palette: HudPalette, compact: Bool) -> some View {
        switch module {
        case .control:
            hudControlDeck(car: car, theme: theme, palette: palette, compact: compact)
        case .tyres:
            HudTyrePanel(tyres: model.snapshot.tyres, palette: palette)
        case .safety:
            safetyPanel(car: car, palette: palette)
        }
    }

    @ViewBuilder
    private func reorderableModules(car: Vehicle, theme: StudioTheme, palette: HudPalette, compact: Bool) -> some View {
        VStack(spacing: compact ? 10 : 12) {
            ForEach(moduleOrder) { module in
                VStack(spacing: 6) {
                    if moduleEditMode {
                        moduleDragHandle(module, palette: palette)
                    }
                    homeModuleView(module, car: car, theme: theme, palette: palette, compact: compact)
                }
                .onDrop(of: [UTType.text], delegate: HomeModuleDropDelegate(item: module, order: $moduleOrder, dragging: $draggingModule))
            }
        }
        .animation(.snappy(duration: 0.25), value: moduleOrder)
        .animation(.snappy(duration: 0.2), value: moduleEditMode)
        .onDrop(of: [UTType.text], delegate: HomeModuleEndDropDelegate(dragging: $draggingModule))
    }

    /// 排序模式下的拖动手柄。只有横条可拖动，模块里的车控按钮（长按启动发动机、长按解锁）不再被拖动手势抢占。
    private func moduleDragHandle(_ module: HomeModule, palette: HudPalette) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 12, weight: .bold))
            Text(module.title)
                .font(.system(size: 11, weight: .semibold))
            Spacer(minLength: 4)
            Text("按住横条拖动")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(palette.faint)
            Image(systemName: "arrow.up.arrow.down")
                .font(.system(size: 10, weight: .semibold))
        }
        .foregroundStyle(palette.accent)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(palette.accent.opacity(palette.isDark ? 0.14 : 0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(palette.accent.opacity(0.35), lineWidth: 0.9)
        )
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onDrag {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            draggingModule = module
            return NSItemProvider(object: module.rawValue as NSString)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("拖动调整\(module.title)顺序")
        .accessibilityHint("按住横条拖动")
    }

    private func emptyCockpit(palette: HudPalette) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "car.2.fill")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(palette.accent.opacity(0.75))
            Text("暂无绑定车辆")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(palette.text)
            Text("点击右上角刷新，或检查官方 App 绑定状态。")
                .font(.caption)
                .foregroundStyle(palette.subtext)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 顶栏

    private func hudTopBar(car: Vehicle, palette: HudPalette) -> some View {
        HStack(spacing: 6) {
            Menu {
                ForEach(model.vehicles) { item in
                    Button {
                        model.selectVehicle(item)
                    } label: {
                        Label("\(item.name) · \(item.shortVIN)", systemImage: item.controlID == car.controlID ? "checkmark" : "car")
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(palette.accent.opacity(0.16))
                            .frame(width: 28, height: 28)
                        Image(systemName: "car.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.accent)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(car.name)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(palette.text)
                            .lineLimit(1)
                        HStack(spacing: 4) {
                            Circle()
                                .fill(palette.good)
                                .frame(width: 5, height: 5)
                            Text(model.isDemo ? "演示模式" : "在线 · " + car.platformLabel)
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(palette.subtext)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: 106, alignment: .leading)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(palette.faint)
                }
                .padding(.leading, 6)
                .padding(.trailing, 10)
                .frame(height: 40)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(palette.panel))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(palette.stroke, lineWidth: 0.9))
            }
            .disabled(model.isBusy)
            .accessibilityLabel("切换车辆，当前 \(car.name)")

            Spacer(minLength: 4)

            hudIconButton("clock.arrow.circlepath", palette: palette, label: "历史行程") { showTripHistory = true }
            hudIconButton("arrow.clockwise", palette: palette, label: "刷新车况") { Task { await model.refresh() } }
                .disabled(model.isBusy)
        }
    }

    private func hudIconButton(_ icon: String, palette: HudPalette, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(palette.text.opacity(0.92))
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(palette.panel))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(palette.stroke, lineWidth: 0.9))
        }
        .buttonStyle(StudioPressStyle())
        .accessibilityLabel(label)
    }

    // MARK: - 车况区

    private func hudTelemetry(car: Vehicle, theme: StudioTheme, palette: HudPalette) -> some View {
        HudTelemetryStrip(slots: homeTopLayout.config.slots, car: car, snapshot: model.snapshot, palette: palette, theme: theme)
            .onLongPressGesture(minimumDuration: 0.45) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                showHomeTopLayout = true
            }
            .accessibilityHint("长按自定义首页数据栏位")
    }

    @ViewBuilder
    private func hudNotices(car: Vehicle, theme: StudioTheme, palette: HudPalette) -> some View {
        HStack(spacing: 6) {
            Image(systemName: model.isDemo ? "play.circle" : "cloud")
            Text(model.isDemo ? "演示车况" : (model.snapshot.freshnessNotice ?? "云端车况 · 按车辆上报时间显示"))
            Spacer(minLength: 0)
        }
        .font(.system(size: 10.5, weight: .medium))
        .foregroundStyle(palette.faint)
        .padding(.horizontal, 4)

        #if BLUETOOTH_KEYS_ENABLED
        #if DEBUG
        HomeKeyConnectionNotice(vin: car.vin, theme: theme) { showBluetoothKey = true }
        #else
        if !model.isDemo {
            HomeKeyConnectionNotice(vin: car.vin, theme: theme) { showBluetoothKey = true }
        }
        #endif
        #endif

        if model.snapshot.hasElectricEnergy && !car.isPureElectric {
            HybridElectricStrip(snapshot: model.snapshot, theme: theme)
        } else if car.isPureElectric && (model.snapshot.electricRangeCltcKm != "—" || model.snapshot.electricRangeWltcKm != "—") {
            HStack(spacing: 12) {
                if model.snapshot.electricRangeCltcKm != "—" {
                    Text("CLTC \(model.snapshot.electricRangeCltcKm) km")
                }
                if model.snapshot.electricRangeWltcKm != "—" {
                    Text("WLTC \(model.snapshot.electricRangeWltcKm) km")
                }
            }
            .font(.system(size: 10.5, weight: .medium, design: .rounded))
            .foregroundStyle(palette.faint)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
        }

        let closure = VehicleClosureStatus(snapshot: model.snapshot)
        if closure.hasUnclosed {
            HStack(spacing: 8) {
                Label(closure.title, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(palette.warn)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(palette.warn.opacity(0.14), in: Capsule())
                    .overlay(Capsule().strokeBorder(palette.warn.opacity(0.36), lineWidth: 0.8))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 2)
        }
    }

    // MARK: - 3D 车模舞台（横屏占满左栏，不被控制区遮挡）

    private func hudStage(
        car: Vehicle,
        theme: StudioTheme,
        palette: HudPalette,
        maxHeight: CGFloat?,
        widthFill: CGFloat = 0.78,
        heightFill: CGFloat = 0.72
    ) -> some View {
        ZStack {
            ParkingBackdropView(vin: car.vin, palette: palette)
            HudPedestal(palette: palette)
            Studio3DCarView(
                car: car,
                snapshot: model.snapshot,
                vin: car.vin,
                vehicleName: car.name,
                theme: theme,
                tyres: model.snapshot.tyres,
                isFlashing: model.activeAction == .findCar,
                isEngineRunning: model.snapshot.isEngineRunning == true,
                isLocked: model.snapshot.isLocked,
                updatedAt: model.snapshot.updatedAt,
                maxHeight: maxHeight ?? .infinity,
                showsBadges: false,
                widthFill: widthFill,
                heightFill: heightFill
            )
            .padding(.horizontal, 8)
            HudStageOverlay(palette: palette)
        }
        .frame(maxWidth: .infinity)
        .frame(maxHeight: maxHeight ?? .infinity)
    }

    // MARK: - 控制区

    private func hudControlDeck(car: Vehicle, theme: StudioTheme, palette: HudPalette, compact: Bool) -> some View {
        let heroSize: CGFloat = compact ? 66 : 76
        let sideSize: CGFloat = compact ? 48 : 54
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)
        return VStack(spacing: compact ? 8 : 12) {
            HStack(alignment: .top, spacing: 0) {
                Spacer(minLength: 0)
                HudOrbButton(
                    title: "闪灯鸣笛",
                    icon: "speaker.wave.3.fill",
                    palette: palette,
                    accent: palette.accent,
                    size: sideSize,
                    isLoading: model.activeAction == .findCar,
                    disabled: controlsDisabled
                ) {
                    trigger(.findCar)
                }
                Spacer(minLength: 0)
                if car.prefersClimateHomeControl {
                    let airOn = model.snapshot.isAirOn == true
                    HudOrbButton(
                        title: airOn ? "关闭空调" : "开启空调",
                        icon: "fan.fill",
                        palette: palette,
                        accent: palette.accent,
                        size: heroSize,
                        isActive: airOn,
                        isLoading: model.activeAction == .airOn || model.activeAction == .airOff,
                        disabled: controlsDisabled
                    ) {
                        showClimate = true
                    }
                } else {
                    let running = model.snapshot.isEngineRunning == true
                    let engineNeedsHold = holdEngineControl && !model.confirmAllActions
                    HudOrbButton(
                        title: running ? "熄火" : "启动车辆",
                        icon: "power",
                        palette: palette,
                        accent: palette.good,
                        size: heroSize,
                        isActive: running,
                        isLoading: model.activeAction == .engineStart || model.activeAction == .engineStop,
                        disabled: controlsDisabled,
                        requiresHold: engineNeedsHold
                    ) {
                        trigger(running ? .engineStop : .engineStart, skipConfirm: engineNeedsHold)
                    }
                }
                Spacer(minLength: 0)
                let isLocked = model.snapshot.isLocked
                let unlockNeedsHold = isLocked == true && holdUnlockControl && !model.confirmAllActions
                HudOrbButton(
                    title: isLocked == true ? "解锁" : "上锁",
                    icon: isLocked == true ? "lock.open.fill" : "lock.fill",
                    palette: palette,
                    accent: palette.warn,
                    size: sideSize,
                    isActive: isLocked == false,
                    isLoading: model.activeAction == .lock || model.activeAction == .unlock,
                    disabled: controlsDisabled,
                    requiresHold: unlockNeedsHold
                ) {
                    trigger(isLocked == true ? .unlock : .lock, skipConfirm: unlockNeedsHold)
                }
                Spacer(minLength: 0)
            }

            LazyVGrid(columns: columns, spacing: 8) {
                HudActionChip(title: "行程记录", icon: "clock.arrow.circlepath", palette: palette) {
                    showTripHistory = true
                }
                HudActionChip(
                    title: model.snapshot.isAirOn == true ? "空调 \(model.airTemperature)°" : "空调",
                    icon: "fan.fill",
                    palette: palette,
                    isActive: model.snapshot.isAirOn == true,
                    isLoading: model.activeAction == .airOn || model.activeAction == .airOff,
                    disabled: controlsDisabled,
                    isSpinning: model.snapshot.isAirOn == true
                ) {
                    showClimate = true
                }
                HudActionChip(
                    title: "车窗通风",
                    icon: "wind",
                    palette: palette,
                    isActive: model.snapshot.windowState == "通风中",
                    isLoading: model.activeAction == .windowVent,
                    disabled: controlsDisabled
                ) {
                    trigger(.windowVent)
                }
                HudActionChip(
                    title: "关车窗",
                    icon: "arrow.up.to.line",
                    palette: palette,
                    isLoading: model.activeAction == .windowClose,
                    disabled: controlsDisabled
                ) {
                    trigger(.windowClose)
                }

                let permissions = model.permissions(for: car)
                if permissions.allows("basic:tailgateOpen", vehicle: car) || permissions.allows("basic:tailgateClose", vehicle: car) {
                    HudActionChip(
                        title: car.isZhiyun && permissions.tailgateOpen != true && permissions.tailgateClose != true ? "后备箱解锁" : "尾门开关",
                        icon: "car.rear",
                        palette: palette,
                        isLoading: model.activeAction == .tailgateOpen,
                        disabled: controlsDisabled
                    ) {
                        if car.isZhiyun && permissions.tailgateOpen != true && permissions.tailgateClose != true {
                            sendConfigured(title: "后备箱解锁", action: "zhiyun:trunkUnlock", params: [:], for: car)
                        } else {
                            closureOperation = "tailgate"
                        }
                    }
                }
                if permissions.allows(car.isZhiyun ? "zhiyun:sunroofOpen" : "sunroof", vehicle: car) {
                    HudActionChip(title: "天窗控制", icon: "sun.max", palette: palette, disabled: controlsDisabled) {
                        closureOperation = "sunroof"
                    }
                }
                HudActionChip(title: "车辆位置", icon: "location.fill", palette: palette, disabled: model.isBusy) {
                    showLocation = true
                }
            }
        }
        .padding(compact ? 12 : 14)
        .hudPanel(palette, radius: 26)
    }

    // MARK: - 一键场景 / 底部入口

    @ViewBuilder
    private func hudMacrosRow(palette: HudPalette) -> some View {
        if !macroStore.macros.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(macroStore.macros) { macro in
                        let isRunningThis = macroStore.runningMacroID == macro.id
                        Button {
                            if isRunningThis {
                                macroStore.cancelRunning()
                            } else {
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                pendingMacro = macro
                            }
                        } label: {
                            HStack(spacing: 6) {
                                if isRunningThis {
                                    ProgressView().controlSize(.mini).tint(palette.accent)
                                } else {
                                    Image(systemName: macro.icon)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(palette.accent)
                                }
                                Text(isRunningThis ? "停止" : macro.name)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(palette.text)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(isRunningThis ? palette.accent.opacity(0.18) : palette.panel))
                            .overlay(Capsule().strokeBorder(isRunningThis ? palette.accent.opacity(0.7) : palette.stroke, lineWidth: 0.9))
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                pendingMacro = macro
                            } label: {
                                Label("立即执行", systemImage: "play.fill")
                            }
                            Button {
                                editingMacro = macro
                            } label: {
                                Label("编辑组合", systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                macroStore.delete(macro.id)
                            } label: {
                                Label("删除组合", systemImage: "trash")
                            }
                        }
                        .disabled((controlsDisabled && !isRunningThis) || (macroStore.runningMacroID != nil && !isRunningThis))
                    }
                    Button {
                        showingNewMacro = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(palette.subtext)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(palette.panel))
                            .overlay(Circle().strokeBorder(palette.stroke, lineWidth: 0.9))
                    }
                    .accessibilityLabel("新建一键场景")
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 2)
            }
        }
    }

    private func hudFooter(palette: HudPalette) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Button {
                    showTripHistory = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 11, weight: .semibold))
                        Text("历史行程")
                            .font(.system(size: 11.5, weight: .semibold))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8, weight: .bold))
                    }
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(palette.accent.opacity(palette.isDark ? 0.12 : 0.10)))
                    .overlay(Capsule().strokeBorder(palette.accent.opacity(0.35), lineWidth: 0.8))
                }
                .buttonStyle(StudioPressStyle())
                Spacer(minLength: 0)
                Text(model.isDemo ? "DEMO MODE" : "CHERY · LINK")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .tracking(1.1)
                    .foregroundStyle(palette.faint)
            }
            .padding(.horizontal, 2)
            Button {
                withAnimation(.snappy(duration: 0.2)) {
                    moduleEditMode.toggle()
                    if !moduleEditMode { draggingModule = nil }
                }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: moduleEditMode ? "checkmark.circle.fill" : "hand.draw.fill")
                    Text(moduleEditMode ? "完成排序 · 按住模块上方横条拖动" : "调整模块顺序")
                }
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(moduleEditMode ? palette.accent : palette.faint)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    Capsule().fill(moduleEditMode ? palette.accent.opacity(palette.isDark ? 0.14 : 0.10) : Color.clear)
                )
                .overlay(
                    Capsule().strokeBorder(moduleEditMode ? palette.accent.opacity(0.4) : palette.stroke.opacity(0.7), lineWidth: 0.8)
                )
            }
            .buttonStyle(StudioPressStyle())
            .accessibilityLabel(moduleEditMode ? "完成模块排序" : "调整模块顺序")
        }
    }

    @ViewBuilder
    private func hudBanner(theme: StudioTheme, compact: Bool) -> some View {
        if model.banner != .idle {
            FloatingToast(
                banner: model.banner,
                theme: theme,
                onQuery: { Task { await model.checkPendingReceipt() } },
                onDismiss: { Task { await model.dismissPendingCommand() } },
                onDismissTransient: { model.dismissTransientBanner() }
            )
            .padding(.top, compact ? 48 : 58)
            .padding(.horizontal, 18)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }


    @ViewBuilder
    private func telemetrySection(car: Vehicle, theme: StudioTheme) -> some View {
        TelemetryPillBar(
            car: car,
            snapshot: model.snapshot,
            theme: theme,
            slots: homeTopLayout.config.slots
        )
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .onLongPressGesture(minimumDuration: 0.45) {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            showHomeTopLayout = true
        }

        HStack(spacing: 6) {
            Image(systemName: model.isDemo ? "play.circle" : "cloud")
            Text(model.isDemo ? "演示车况" : (model.snapshot.freshnessNotice ?? "云端车况 · 按车辆上报时间显示"))
            Spacer(minLength: 0)
        }
        .font(.caption2)
        .foregroundStyle(theme.secondaryText)
        .padding(.horizontal, 18)
        .padding(.top, 4)
        #if BLUETOOTH_KEYS_ENABLED
        #if DEBUG
        HomeKeyConnectionNotice(vin: car.vin, theme: theme) {
            showBluetoothKey = true
        }
        .padding(.horizontal, 18)
        .padding(.top, 4)
        #else
        if !model.isDemo {
            HomeKeyConnectionNotice(vin: car.vin, theme: theme) {
                showBluetoothKey = true
            }
            .padding(.horizontal, 18)
            .padding(.top, 4)
        }
        #endif
        #endif

        // Hybrid electric strip OR EV CLTC/WLTC detail strip
        if model.snapshot.hasElectricEnergy && !car.isPureElectric {
            HybridElectricStrip(snapshot: model.snapshot, theme: theme)
                .padding(.horizontal, 18)
                .padding(.top, 6)
        } else if car.isPureElectric && (model.snapshot.electricRangeCltcKm != "—" || model.snapshot.electricRangeWltcKm != "—") {
            HStack(spacing: 12) {
                if model.snapshot.electricRangeCltcKm != "—" {
                    Text("CLTC \(model.snapshot.electricRangeCltcKm) km")
                }
                if model.snapshot.electricRangeWltcKm != "—" {
                    Text("WLTC \(model.snapshot.electricRangeWltcKm) km")
                }
            }
            .font(.system(size: 10.5, weight: .medium, design: .rounded))
            .foregroundStyle(theme.secondaryText)
            .padding(.top, 4)
        }

        // Closure warning badge if present
        let closure = VehicleClosureStatus(snapshot: model.snapshot)
        if closure.hasUnclosed {
            HStack(spacing: 8) {
                Label(closure.title, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(theme.statusWarn)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(theme.statusWarn.opacity(0.14), in: Capsule())
            }
            .padding(.horizontal, 18)
            .padding(.top, 5)
        }
    }

    @ViewBuilder
    private func carStageSection(car: Vehicle, theme: StudioTheme) -> some View {
        Studio3DCarView(
            car: car,
            snapshot: model.snapshot,
            vin: car.vin,
            vehicleName: car.name,
            theme: theme,
            tyres: model.snapshot.tyres,
            isFlashing: model.activeAction == .findCar,
            isEngineRunning: model.snapshot.isEngineRunning == true,
            isLocked: model.snapshot.isLocked,
            updatedAt: model.snapshot.updatedAt,
            onCustomizeBadges: { showHomeTopLayout = true }
        )
    }

    private func sendSunroof(_ value: String, title: String, car: Vehicle) {
        if car.isZhiyun {
            let action = value == "0" ? "zhiyun:sunroofClose" : value == "2" ? "zhiyun:sunroofVent" : "zhiyun:sunroofOpen"
            sendConfigured(title: title, action: action, params: [:], for: car)
            return
        }
        let type = car.sunroofType ?? "0"
        sendConfigured(title: title, action: "sunroof", params: ["skylightType": .string(type), "controlType": .string(value)], for: car)
    }

    private var controlsDisabled: Bool {
        model.isBusy || (!model.isDemo && (model.pendingTicket != nil || model.selected?.supportsRemoteControl != true))
    }

    private func ambientAuraColor(theme: StudioTheme) -> Color {
        if model.activeAction == .findCar { return .white }
        if model.snapshot.isEngineRunning == true { return theme.statusReady }
        if model.snapshot.isAirOn == true { return theme.accent }
        if model.snapshot.isLocked == false { return theme.statusWarn }
        return theme.accent
    }

    private func topBar(theme: StudioTheme) -> some View {
        HStack(spacing: 9) {
            if model.vehicles.count > 1, let car = model.selected {
                Menu {
                    ForEach(model.vehicles) { item in
                        Button {
                            model.selectVehicle(item)
                        } label: {
                            HStack {
                                Text("\(item.name) · \(item.shortVIN)")
                                if item == car { Image(systemName: "checkmark") }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "car.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(theme.accent)
                        Text(car.name)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(theme.primaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(theme.secondaryText)
                    }
                    .padding(.horizontal, 13)
                    .frame(height: 38)
                    .glassPill(theme)
                }
                .disabled(model.isBusy)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "car.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.accent)
                    Text(model.selected?.name ?? "奇控")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(1)
                }
                .padding(.horizontal, 13)
                .frame(height: 38)
                .glassPill(theme)
            }

            if model.isDemo {
                Text("DEMO")
                    .font(.system(size: 10, weight: .heavy))
                    .tracking(1)
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(theme.accent.opacity(0.14), in: Capsule())
            }

            Spacer(minLength: 0)

            #if BLUETOOTH_KEYS_ENABLED
            BluetoothKeyStatusButton(theme: theme) {
                showBluetoothKey = true
            }
            #endif

            topBarIcon("clock.arrow.circlepath", theme: theme) { showTripHistory = true }

            topBarIcon(theme.isDark ? "sun.max" : "moon.stars", theme: theme) {
                colorSchemeMode = theme.isDark ? "light" : "dark"
            }

            topBarIcon("arrow.clockwise", theme: theme) {
                Task { await model.refresh() }
            }
            .disabled(model.isBusy)
        }
    }

    private func topBarIcon(_ icon: String, theme: StudioTheme, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.primaryText.opacity(0.9))
                .frame(width: 38, height: 38)
                .glassPill(theme)
        }
    }

    private func trigger(_ action: VehicleAction, skipConfirm: Bool = false) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        if model.confirmAllActions && !skipConfirm {
            pendingConfirm = action
        } else {
            Task { await model.perform(action, airTemp: model.airTemperature) }
        }
    }

    private func safetyPanel(car: Vehicle, palette: HudPalette) -> some View {
        let canCloseTailgate = model.permissions(for: car).allows("basic:tailgateClose", vehicle: car)
        let canCloseSunroof = model.permissions(for: car).allows("sunroof", vehicle: car)
        let supportsTheft = ControlLibrary.allows("theft_remind", vehicle: car)
        return HudSafetyPanel(
            snapshot: model.snapshot,
            palette: palette,
            canCloseTailgate: canCloseTailgate,
            canCloseSunroof: canCloseSunroof,
            isBusy: model.isBusy,
            theftAlarmLastSet: theftAlarmLastSet,
            supportsTheftRemind: supportsTheft,
            onLock: { trigger(.lock) },
            onCloseWindows: { trigger(.windowClose) },
            onCloseSunroof: { sendSunroof("0", title: "关闭天窗", car: car) },
            onTailgate: { trigger(.tailgateClose) },
            onTheftToggle: { on in
                let value = on ? "1" : "0"
                theftAlarmLastSet = value
                sendConfigured(title: "防盗提醒", action: "theft_remind", params: ["theftAlarmSwitch": .string(value)], for: car)
            }
        )
    }

    private func sendConfigured(title: String, action: String, params: [String: JSON], for car: Vehicle) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let control = ConfiguredControl(title: title, action: action, parameters: params)
        Task { await model.performConfigured(control, expectedVehicleID: car.controlID) }
    }
}

#if BLUETOOTH_KEYS_ENABLED
private struct BluetoothKeyStatusButton: View {
    let theme: StudioTheme
    let action: () -> Void
    @ObservedObject private var channel = SelfKeyChannel.shared
    @State private var pulse = false

    private var isConnected: Bool { channel.isConnectionVerified }
    private var isConnecting: Bool { !isConnected && channel.running }
    private var isDaemon: Bool { !isConnected && !isConnecting && channel.daemonRunning }

    private var tint: Color {
        if isConnected { return theme.statusReady }
        if isConnecting || isDaemon { return theme.accent }
        return theme.tertiaryText
    }

    private var accessibilityStatus: String {
        if isConnected { return "已连接" }
        if isConnecting { return "连接中" }
        if isDaemon { return "自动守护中" }
        return "未连接"
    }

    var body: some View {
        Button(action: action) {
            ZStack {
                if isConnecting {
                    Circle()
                        .stroke(tint.opacity(pulse ? 0.0 : 0.72), lineWidth: 1.8)
                        .frame(width: 34, height: 34)
                        .scaleEffect(pulse ? 1.42 : 1.0)
                } else if isDaemon {
                    Circle()
                        .stroke(tint.opacity(pulse ? 0.45 : 0.14), lineWidth: 1.4)
                        .frame(width: 38, height: 38)
                }

                Image(systemName: isConnected ? "key.radiowaves.forward.fill" : "key.horizontal.fill")
                    .font(.system(size: 13.5, weight: isConnected || isConnecting ? .semibold : .medium))
                    .foregroundStyle(isConnected || isConnecting || isDaemon ? tint : theme.primaryText.opacity(0.86))
                    .frame(width: 34, height: 34)
                    .background(
                        (isConnected || isConnecting || isDaemon)
                            ? AnyShapeStyle(tint.opacity(isConnected ? (theme.isDark ? 0.24 : 0.18) : (theme.isDark ? 0.16 : 0.12)))
                            : AnyShapeStyle(theme.pillSurface),
                        in: Circle()
                    )
                    .overlay(
                        Circle().stroke(
                            (isConnected || isConnecting || isDaemon)
                                ? AnyShapeStyle(tint.opacity(isConnected ? 0.85 : 0.6))
                                : AnyShapeStyle(theme.borderGradient),
                            lineWidth: isConnected ? 1.5 : 1.1
                        )
                    )
                    .overlay(alignment: .topTrailing) {
                        Circle()
                            .fill(isConnected || isConnecting || isDaemon ? tint : theme.tertiaryText.opacity(0.75))
                            .frame(width: 8, height: 8)
                            .overlay(Circle().stroke(theme.background, lineWidth: 1.5))
                            .offset(x: 0, y: 0)
                    }
                    .shadow(
                        color: isConnected ? tint.opacity(0.45) : (isConnecting ? tint.opacity(0.28) : theme.cardShadow),
                        radius: isConnected ? 9 : 6,
                        y: isConnected ? 0 : 2
                    )
            }
            .frame(width: 34, height: 34)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("蓝牙钥匙")
        .accessibilityValue(accessibilityStatus)
        .onAppear { updateAnimation() }
        .onChange(of: isConnecting) { _, _ in updateAnimation() }
        .onChange(of: isDaemon) { _, _ in updateAnimation() }
    }

    private func updateAnimation() {
        pulse = false
        if isConnecting {
            withAnimation(.easeOut(duration: 1.15).repeatForever(autoreverses: false)) {
                pulse = true
            }
        } else if isDaemon {
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }
}
#endif

// MARK: - Tab 2: Vehicle Tools & Extended Controls

struct VehicleTabView: View {
    var onClose: (() -> Void)? = nil
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var photoStore = VehiclePhotoStore.shared
    @ObservedObject private var macroStore = VehicleMacroStore.shared
    @State private var showLocation = false
    @State private var showPhotoCalibrator = false
    @State private var editingMacro: VehicleMacro?
    @State private var showingNewMacro = false

    private let twoColumns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        let theme = StudioTheme(scheme: colorScheme)
        NavigationStack {
            ZStack(alignment: .top) {
                StudioBackdrop(theme: theme)

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if let car = model.selected {
                            // Vehicle Summary Card
                            HStack(spacing: 14) {
                                Group {
                                    if let custom = photoStore.customImage(for: car.vin) {
                                        Image(uiImage: custom)
                                            .resizable()
                                            .scaledToFit()
                                    } else {
                                        Image(theme.carImageName)
                                            .resizable()
                                            .scaledToFit()
                                    }
                                }
                                .frame(width: 104, height: 58)
                                .background(theme.isDark ? Color.white.opacity(0.05) : Color.white.opacity(0.65), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.glassBorder, lineWidth: 1))

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(car.name)
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundStyle(theme.primaryText)
                                    Text("VIN ···· \(car.shortVIN)  ·  \(car.platformLabel)")
                                        .font(.caption)
                                        .foregroundStyle(theme.secondaryText)
                                }
                                Spacer()
                            }
                            .padding(14)
                            .glassCard(theme, radius: 26)

                            // 历史行程入口
                            NavigationLink {
                                TripHistoryView(car: car)
                            } label: {
                                HStack(spacing: 14) {
                                    GlassIconTile(icon: "clock.arrow.circlepath", tint: theme.accent, theme: theme, size: 42)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("历史行程")
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundStyle(theme.primaryText)
                                        Text("按日期查看行程里程、时长与轨迹")
                                            .font(.caption)
                                            .foregroundStyle(theme.secondaryText)
                                    }
                                    Spacer(minLength: 6)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(theme.tertiaryText)
                                }
                                .padding(14)
                                .glassCard(theme, radius: 24, tint: theme.accent)
                            }
                            .buttonStyle(StudioPressStyle())

                            if car.isJetour && !model.isDemo {
                                NavigationLink { JetourControlSettingsView(car: car) } label: {
                                    Label("捷途车控密码", systemImage: "lock.shield")
                                        .frame(maxWidth: .infinity, alignment: .leading).padding(14)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 14)
                                .glassCard(theme, radius: 22)
                            }

                            // One-Tap Scene Macros Card
                            HStack {
                                Text("一键组合场景")
                                    .font(.system(size: 17, weight: .bold))
                                    .foregroundStyle(theme.primaryText)
                                Spacer()
                                if macroStore.macros.isEmpty {
                                    Button("恢复默认") {
                                        macroStore.resetDefaults()
                                    }
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(theme.secondaryText)
                                    .padding(.trailing, 8)
                                }
                                Button {
                                    showingNewMacro = true
                                } label: {
                                    Label("新建", systemImage: "plus")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(theme.accent)
                                }
                            }
                            .padding(.horizontal, 4)

                            VStack(spacing: 0) {
                                if macroStore.macros.isEmpty {
                                    Text("暂无一键组合，点击右上角「新建」或「恢复默认」。")
                                        .font(.caption)
                                        .foregroundStyle(theme.secondaryText)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 20)
                                }
                                ForEach(Array(macroStore.macros.enumerated()), id: \.element.id) { index, macro in
                                    let isRunning = macroStore.runningMacroID == macro.id
                                    HStack(spacing: 12) {
                                        Button {
                                            if isRunning { macroStore.cancelRunning() }
                                            else { macroStore.run(macro, model: model) }
                                        } label: {
                                            HStack(spacing: 12) {
                                                ZStack {
                                                    RoundedRectangle(cornerRadius: 8)
                                                        .fill(theme.accent.opacity(0.15))
                                                        .frame(width: 32, height: 32)
                                                    if isRunning {
                                                        ProgressView().controlSize(.mini).tint(theme.accent)
                                                    } else {
                                                        Image(systemName: macro.icon)
                                                            .font(.system(size: 14, weight: .semibold))
                                                            .foregroundStyle(theme.accent)
                                                    }
                                                }
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(macro.name)
                                                        .font(.subheadline.weight(.medium))
                                                        .foregroundStyle(theme.primaryText)
                                                    Text(macro.summary)
                                                        .font(.caption2)
                                                        .foregroundStyle(theme.secondaryText)
                                                        .lineLimit(1)
                                                }
                                                Spacer()
                                            }
                                            .contentShape(Rectangle())
                                        }
                                        .disabled(model.isBusy && !isRunning)

                                        HStack(spacing: 8) {
                                            Button {
                                                editingMacro = macro
                                            } label: {
                                                Image(systemName: "pencil")
                                                    .font(.caption.weight(.semibold))
                                                    .foregroundStyle(theme.secondaryText)
                                                    .frame(width: 28, height: 28)
                                                    .background(theme.tileSurface, in: Circle())
                                            }
                                            Button {
                                                withAnimation { macroStore.delete(macro.id) }
                                            } label: {
                                                Image(systemName: "trash")
                                                    .font(.caption.weight(.semibold))
                                                    .foregroundStyle(.red)
                                                    .frame(width: 28, height: 28)
                                                    .background(Color.red.opacity(0.12), in: Circle())
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 12)

                                    if index < macroStore.macros.count - 1 {
                                        Divider().overlay(theme.divider).padding(.leading, 58)
                                    }
                                }
                            }
                            .glassCard(theme, radius: 24)

                            // Comfort 2x2 Grid
                            StudioSectionHeader(title: "舒适与车身", theme: theme)

                            LazyVGrid(columns: twoColumns, spacing: 12) {
                                StudioFeatureTile(
                                    title: "座椅加热",
                                    subtitle: car.isSTSP ? "主驾 · 低档" : "主驾 · 10 分钟",
                                    icon: "flame.fill",
                                    tint: theme.statusWarn,
                                    theme: theme,
                                    disabled: model.isBusy
                                ) {
                                    send(title: "座椅加热", action: "seat", params: seatQuickParams(for: car, heated: true), for: car)
                                }

                                StudioFeatureTile(
                                    title: "座椅通风",
                                    subtitle: car.isSTSP ? "主驾 · 低档" : "主驾 · 10 分钟",
                                    icon: "snowflake",
                                    tint: theme.accent,
                                    theme: theme,
                                    disabled: model.isBusy
                                ) {
                                    send(title: "座椅通风", action: "seat", params: seatQuickParams(for: car, heated: false), for: car)
                                }

                                StudioFeatureTile(
                                    title: "前挡除霜",
                                    subtitle: "加热 · 10 分钟",
                                    icon: "windshield.front.and.heat.waves",
                                    tint: theme.accent,
                                    theme: theme,
                                    disabled: model.isBusy
                                ) {
                                    send(title: "前挡风除霜", action: "front_windshield", params: ["frontWindshieldHeat": .string("1"), "times": .number(10)], for: car)
                                }

                                StudioFeatureTile(
                                    title: "一键降窗",
                                    subtitle: "透气散热",
                                    icon: "arrow.down.to.line",
                                    tint: theme.statusReady,
                                    theme: theme,
                                    disabled: model.isBusy
                                ) {
                                    Task { await model.perform(.windowOpen) }
                                }
                            }

                            // Tools & Extensions
                            StudioSectionHeader(title: "扩展与连接", theme: theme)

                            VStack(spacing: 0) {
                                Button {
                                    showLocation = true
                                } label: {
                                    StudioNavRow(
                                        icon: "location.fill",
                                        iconBg: theme.accent,
                                        title: "车辆位置",
                                        subtitle: "查看最近上报停放位置",
                                        theme: theme
                                    )
                                }

                                Divider().overlay(theme.divider).padding(.leading, 58)

                                Button {
                                    showPhotoCalibrator = true
                                } label: {
                                    StudioNavRow(
                                        icon: "photo.badge.plus",
                                        iconBg: theme.accent,
                                        title: "自定义爱车照片",
                                        subtitle: "从相册换车图（未选 3D 模型时显示）",
                                        theme: theme
                                    )
                                }

                                Divider().overlay(theme.divider).padding(.leading, 58)

                                NavigationLink {
                                    MaintenanceView(car: car)
                                } label: {
                                    StudioNavRow(
                                        icon: "wrench.and.screwdriver.fill",
                                        iconBg: theme.accent,
                                        title: "保养记录",
                                        subtitle: "记录保养项目、里程、花费与下次提醒",
                                        theme: theme
                                    )
                                }

                                Divider().overlay(theme.divider).padding(.leading, 58)

                                NavigationLink {
                                    CloudCapabilityView(car: car)
                                } label: {
                                    StudioNavRow(
                                        icon: "cloud.fill",
                                        iconBg: theme.accent,
                                        title: "云端能力探测",
                                        subtitle: "拉取云端权限与数据，查看当前车辆支持的功能",
                                        theme: theme
                                    )
                                }

                                Divider().overlay(theme.divider).padding(.leading, 58)

                                if car.isQQ {
                                    NavigationLink {
                                        QQChargingView(car: car)
                                    } label: {
                                        StudioNavRow(
                                            icon: "bolt.badge.clock.fill",
                                            iconBg: theme.statusReady,
                                            title: "预约充电",
                                            subtitle: "管理每日定时充电计划",
                                            theme: theme
                                        )
                                    }

                                    Divider().overlay(theme.divider).padding(.leading, 58)
                                }

                                NavigationLink {
                                    ControlAreaView(car: car)
                                } label: {
                                    StudioNavRow(
                                        icon: "slider.horizontal.3",
                                        iconBg: theme.statusWarn,
                                        title: "全部车控与自定义",
                                        subtitle: "自由编排主页快捷控制卡片",
                                        theme: theme
                                    )
                                }
                            }
                            .glassCard(theme, radius: 24)
                        } else {
                            ContentUnavailableView("暂无绑定车辆", systemImage: "car.2")
                                .padding(.top, 60)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                }

                if model.banner != .idle {
                    FloatingToast(
                        banner: model.banner,
                        theme: theme,
                        onQuery: { Task { await model.checkPendingReceipt() } },
                        onDismiss: { Task { await model.dismissPendingCommand() } },
                        onDismissTransient: { model.dismissTransientBanner() }
                    )
                    .padding(.top, 8)
                    .padding(.horizontal, 18)
                }
            }
            .navigationTitle("车辆")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if let onClose {
                        Button { onClose() } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .accessibilityLabel("关闭")
                    }
                }
            }
            .sheet(isPresented: $showLocation) {
                LocationSheet()
                    .environmentObject(model)
                    .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showPhotoCalibrator) {
                if let car = model.selected {
                    VehiclePhotoCalibratorView(vin: car.vin, vehicleName: car.name, tyres: model.snapshot.tyres)
                }
            }
            .sheet(isPresented: $showingNewMacro) {
                MacroEditorSheet(existing: nil)
            }
            .sheet(item: $editingMacro) { macro in
                MacroEditorSheet(existing: macro)
            }
        }
    }

    /// 座椅快捷参数：主驾低档。STSP 不支持时长参数，仅 NTSP/DTSP 附带 10 分钟。
    private func seatQuickParams(for car: Vehicle, heated: Bool) -> [String: JSON] {
        let key = heated ? "mSeatHeating" : "mSeatAiry"
        var params: [String: JSON] = [key: .string("1")]
        if !car.isSTSP { params["times"] = .number(10) }
        return params
    }

    private func send(title: String, action: String, params: [String: JSON], for car: Vehicle) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let control = ConfiguredControl(title: title, action: action, parameters: params)
        Task { await model.performConfigured(control, expectedVehicleID: car.controlID) }
    }
}

// MARK: - Tab 3: Profile & Appearance Settings

struct ProfileTabView: View {
    var onClose: (() -> Void)? = nil
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("chery.colorScheme") private var colorSchemeMode = "system"
    @ObservedObject private var skinStore = SkinStore.shared
    @ObservedObject private var reminders = LocalReminderCenter.shared
    @AppStorage("chery.vehicleControlAuthentication") private var controlAuthentication = true
    @State private var authenticationError: String?
    @State private var changingAuthentication = false
    @AppStorage("chery.holdEngineControl") private var holdEngineControl = true
    @AppStorage("chery.holdUnlockControl") private var holdUnlockControl = true
    @AppStorage("chery.tyreUnit") private var tyreUnitRaw = TyrePressureUnit.bar.rawValue
    @AppStorage("chery.showTyreTemperature") private var showTyreTemperature = true
    @AppStorage("chery.show3DModel") private var show3DModel = true
    @AppStorage("chery.ownerNickname") private var ownerNickname = ""
    @State private var editingNickname = false
    @State private var nicknameDraft = ""
    @State private var showCarModelGallery = false
    @State private var showCreatorCenter = false
    @State private var creatorCenterNotice: String?

    // MARK: - 本机提醒设置

    @ViewBuilder
    private func localReminderRows(theme: StudioTheme) -> some View {
        let masterBinding = Binding<Bool>(
            get: { reminders.masterEnabled },
            set: { next in
                Task { await reminders.setMasterEnabled(next, car: model.selected, snapshot: model.snapshot) }
            }
        )
        let maintenanceBinding = Binding<Bool>(
            get: { reminders.maintenanceEnabled },
            set: { next in Task { await reminders.setMaintenanceEnabled(next) } }
        )
        let vehicleBinding = Binding<Bool>(
            get: { reminders.vehicleEnabled },
            set: { next in Task { await reminders.setVehicleEnabled(next) } }
        )
        VStack(alignment: .leading, spacing: 8) {
            Toggle("本机提醒（保养 · 车况）", isOn: masterBinding)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(theme.primaryText)
            if reminders.masterEnabled {
                Toggle("保养到期提醒", isOn: maintenanceBinding)
                    .font(.subheadline)
                    .foregroundStyle(theme.primaryText)
                Toggle("车况异常提醒（未锁车 / 车窗 / 胎压）", isOn: vehicleBinding)
                    .font(.subheadline)
                    .foregroundStyle(theme.primaryText)
            }
            Text("开启后：保养到期前 3 天与到期当天 9:00 提醒；里程临近或超过建议保养里程 500 km 内提醒；车况刷新发现未锁车、车窗未关或胎压低于 200 kPa 时提醒。全部在本机计算，不上传云端。")
                .font(.caption2)
                .foregroundStyle(theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            if let message = reminders.message {
                Text(message)
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(reminders.statusText)
                .font(.caption2)
                .foregroundStyle(reminders.isDenied ? .orange : theme.tertiaryText)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    // MARK: - 皮肤选择

    private func skinCard(_ skin: AppSkin, theme: StudioTheme) -> some View {
        let selected = skinStore.current == skin
        return Button {
            guard skinStore.current != skin else { return }
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            withAnimation(.snappy(duration: 0.28)) { skinStore.current = skin }
        } label: {
            skinCardLabel(skin, selected: selected, theme: theme)
        }
        .buttonStyle(StudioPressStyle())
        .accessibilityLabel("皮肤 " + skin.title)
        .accessibilityAddTraits(selected ? AccessibilityTraits.isSelected : AccessibilityTraits())
    }

    private func skinCardLabel(_ skin: AppSkin, selected: Bool, theme: StudioTheme) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            skinPreviewStrip(skin)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(skin.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                    Text(skin.subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(theme.secondaryText)
                }
                Spacer(minLength: 2)
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.accent)
                }
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(skinCardBackground(selected: selected, theme: theme))
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func skinPreviewStrip(_ skin: AppSkin) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(skin.previewColors.enumerated()), id: \.offset) { pair in
                Rectangle().fill(pair.element)
            }
        }
        .frame(height: 22)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6)
        )
    }

    private func skinCardBackground(selected: Bool, theme: StudioTheme) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return shape
            .fill(selected ? theme.accent.opacity(0.14) : theme.tileSurface)
            .overlay(shape.strokeBorder(selected ? theme.accent : Color.clear, lineWidth: 1.4))
    }

    private var checkinSubtitle: String {
        var parts: [String] = []
        if let name = model.checkinDisplayName, !name.isEmpty { parts.append(name) }
        if let points = model.checkinPoints, !points.isEmpty { parts.append("积分 " + points) }
        return parts.isEmpty ? "奇瑞汽车 App 账号每日签到" : parts.joined(separator: " · ")
    }

    /// 供 3D 车模按车型自动匹配使用：优先官方车名，其次用户别名/显示名。
    private var galleryVehicleNames: [String] {
        guard let vehicle = model.selected else { return [] }
        var names: [String] = []
        for name in [vehicle.cloudName, vehicle.name] where !name.isEmpty && !names.contains(name) {
            names.append(name)
        }
        return names
    }

    var body: some View {
        let theme = StudioTheme(scheme: colorScheme)
        NavigationStack {
            ZStack {
                StudioBackdrop(theme: theme)

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        // Owner Hero Card (with editable nickname)
                        HStack(spacing: 14) {
                            ZStack {
                                Circle()
                                    .fill(theme.accentGradient)
                                    .frame(width: 58, height: 58)
                                    .overlay(Circle().strokeBorder(Color.white.opacity(0.45), lineWidth: 1.2))
                                    .shadow(color: theme.accent.opacity(0.35), radius: 12, x: 0, y: 6)
                                Image(systemName: "person.fill")
                                    .font(.system(size: 24, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text(ownerNickname.isEmpty ? (model.selected?.name ?? "奇控") : ownerNickname)
                                    .font(.system(size: 21, weight: .bold))
                                    .foregroundStyle(theme.primaryText)
                                    .lineLimit(1)
                                Text(model.isDemo ? "本地演示 · \(model.provider.title) · \(model.vehicles.count) 台车" : "\(model.provider.title) · \(model.vehicles.count) 台绑定车辆")
                                    .font(.caption)
                                    .foregroundStyle(theme.secondaryText)
                            }
                            Spacer()
                            Button {
                                nicknameDraft = ownerNickname
                                editingNickname = true
                            } label: {
                                Image(systemName: "pencil")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(theme.primaryText)
                                    .frame(width: 36, height: 36)
                                    .glassPill(theme)
                            }
                        }
                        .padding(16)
                        .glassCard(theme, radius: 28, tint: theme.accent)

                        // Daily Check-in Card（登录真实账号即显示；仅奇瑞汽车 App 通道可签到）
                        if model.showsDailyCheckinCard {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 12) {
                                    GlassIconTile(icon: "calendar.badge.checkmark", tint: theme.statusWarn, theme: theme, size: 42)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("每日签到")
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundStyle(theme.primaryText)
                                        Text(model.supportsDailyCheckin ? checkinSubtitle : "奇瑞汽车 App 账号每日签到")
                                            .font(.caption2)
                                            .foregroundStyle(theme.secondaryText)
                                    }
                                    Spacer()
                                    if model.supportsDailyCheckin {
                                        Button {
                                            Task { await model.performDailyCheckin() }
                                        } label: {
                                            if model.checkinLoading {
                                                ProgressView()
                                                    .frame(width: 66)
                                            } else {
                                                Text("立即签到")
                                                    .font(.system(size: 13, weight: .semibold))
                                                    .foregroundStyle(.white)
                                                    .padding(.horizontal, 16)
                                                    .frame(height: 36)
                                                    .background(Capsule(style: .continuous).fill(theme.accentGradient))
                                                    .shadow(color: theme.accent.opacity(0.35), radius: 8, x: 0, y: 4)
                                            }
                                        }
                                        .disabled(model.checkinLoading || model.isBusy)
                                    } else {
                                        Text("当前通道不可用")
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(theme.secondaryText)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(theme.tileSurface, in: Capsule())
                                    }
                                }
                                if let reason = model.checkinUnavailableReason {
                                    Text(reason)
                                        .font(.caption2)
                                        .foregroundStyle(theme.secondaryText)
                                        .fixedSize(horizontal: false, vertical: true)
                                    if model.provider != .chery {
                                        Button {
                                            Task { await model.switchProvider(.chery) }
                                        } label: {
                                            Label("切换到奇瑞汽车并登录", systemImage: "arrow.left.arrow.right")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(theme.accent)
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 7)
                                                .background(theme.tileSurface, in: Capsule())
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(model.isBusy)
                                    }
                                } else if let message = model.checkinMessage, !message.isEmpty {
                                    Text(message)
                                        .font(.caption2)
                                        .foregroundStyle(model.checkinSucceeded ? theme.statusReady : theme.statusWarn)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(16)
                            .glassCard(theme, radius: 24)
                        }

                        // 创作者中心（奇瑞汽车 App 官方 H5）
                        if model.showsCreatorCenterCard {
                            Button {
                                if model.supportsCreatorCenter {
                                    showCreatorCenter = true
                                } else {
                                    creatorCenterNotice = model.creatorCenterUnavailableReason
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    GlassIconTile(icon: "pencil.and.outline", tint: theme.accent, theme: theme, size: 42)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("创作者中心")
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundStyle(theme.primaryText)
                                        Text(model.supportsCreatorCenter ? "创作收益 · 创作活动 · 数据中心 · 创作学堂" : "奇瑞汽车 App 账号专享")
                                            .font(.caption2)
                                            .foregroundStyle(theme.secondaryText)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(theme.secondaryText)
                                }
                                .padding(16)
                                .glassCard(theme, radius: 24)
                            }
                            .buttonStyle(.plain)
                        }

                        // 3D Model Showcase Card（按车型匹配云端车模与车漆 + 离线内置模型）
                        Button {
                            showCarModelGallery = true
                        } label: {
                            HStack(spacing: 12) {
                                GlassIconTile(icon: "cube.transparent", tint: theme.accent, theme: theme, size: 42)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("3D 车模与车漆")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(theme.primaryText)
                                    Text("按车型自动匹配 · 云端模型可按需下载 · 内置挖掘机/塔吊")
                                        .font(.caption2)
                                        .foregroundStyle(theme.secondaryText)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(theme.secondaryText)
                            }
                            .padding(16)
                            .glassCard(theme, radius: 24)
                        }
                        .buttonStyle(.plain)

                        // Service Protocol Switcher Card
                        VStack(alignment: .leading, spacing: 10) {
                            Label("车控协议 / 服务通道", systemImage: "network")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(theme.primaryText)
                            Picker("服务通道", selection: Binding(
                                get: { model.provider },
                                set: { next in Task { await model.switchProvider(next) } }
                            )) {
                                ForEach(VehicleProvider.allCases, id: \.self) { provider in
                                    Text(provider.title).tag(provider)
                                }
                            }
                            .pickerStyle(.segmented)
                            .disabled(model.isBusy)
                            Text("切换服务会保留各自登录态；有未确认指令时需先处理。")
                                .font(.caption2)
                                .foregroundStyle(theme.secondaryText)
                        }
                        .padding(16)
                        .glassCard(theme, radius: 24)

                        // Appearance Card
                        VStack(alignment: .leading, spacing: 12) {
                            Label("外观主题", systemImage: "circle.lefthalf.filled")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(theme.primaryText)
                            Picker("浅色 / 深色模式", selection: $colorSchemeMode) {
                                Text("跟随系统").tag("system")
                                Text("浅色").tag("light")
                                Text("深色").tag("dark")
                            }
                            .pickerStyle(.segmented)

                            Divider().overlay(theme.divider)

                            Text("配色皮肤")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(theme.secondaryText)

                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                                ForEach(AppSkin.allCases) { skin in
                                    skinCard(skin, theme: theme)
                                }
                            }
                        }
                        .padding(16)
                        .glassCard(theme, radius: 24)

                        // Bound Vehicles Card
                        if !model.vehicles.isEmpty {
                            StudioSectionHeader(title: "我的车辆", theme: theme)

                            VStack(spacing: 0) {
                                ForEach(Array(model.vehicles.enumerated()), id: \.element.id) { index, car in
                                    HStack(spacing: 12) {
                                        Button {
                                            model.selectVehicle(car)
                                        } label: {
                                            HStack(spacing: 12) {
                                                Image(systemName: "car.fill")
                                                    .foregroundStyle(car == model.selected ? theme.accent : theme.secondaryText)
                                                    .frame(width: 24)
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(car.name)
                                                        .font(.subheadline.weight(.medium))
                                                        .foregroundStyle(theme.primaryText)
                                                    Text("\(car.vin) · \(car.platformLabel)" + (car.powertrainLabel.map { " · \($0)" } ?? ""))
                                                        .font(.caption2.monospaced())
                                                        .foregroundStyle(theme.secondaryText)
                                                }
                                                Spacer()
                                                if car == model.selected {
                                                    Image(systemName: "checkmark.circle.fill")
                                                        .foregroundStyle(theme.accent)
                                                }
                                            }
                                        }
                                        NavigationLink {
                                            VehicleAliasEditor(car: car)
                                        } label: {
                                            Image(systemName: "pencil.circle")
                                                .foregroundStyle(theme.secondaryText)
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 13)
                                    if index < model.vehicles.count - 1 {
                                        Divider().overlay(theme.divider).padding(.leading, 52)
                                    }
                                }
                            }
                            .glassCard(theme, radius: 24)
                        }

                        // Preferences & Diagnostics
                        StudioSectionHeader(title: "偏好与工具", theme: theme)

                        VStack(spacing: 0) {
                            HStack {
                                Text("启动 / 熄火")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(theme.primaryText)
                                Spacer()
                                Picker("启动方式", selection: $holdEngineControl) {
                                    Text("长按").tag(true)
                                    Text("点按").tag(false)
                                }
                                .pickerStyle(.segmented)
                                .frame(width: 130)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 11)

                            Divider().overlay(theme.divider).padding(.leading, 16)

                            HStack {
                                Text("解锁车门")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(theme.primaryText)
                                Spacer()
                                Picker("解锁方式", selection: $holdUnlockControl) {
                                    Text("长按").tag(true)
                                    Text("点按").tag(false)
                                }
                                .pickerStyle(.segmented)
                                .frame(width: 130)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 11)

                            Divider().overlay(theme.divider).padding(.leading, 16)

                            HStack {
                                Text("胎压单位")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(theme.primaryText)
                                Spacer()
                                Picker("胎压单位", selection: $tyreUnitRaw) {
                                    Text("bar").tag(TyrePressureUnit.bar.rawValue)
                                    Text("kPa").tag(TyrePressureUnit.kPa.rawValue)
                                }
                                .pickerStyle(.segmented)
                                .frame(width: 130)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 11)

                            Divider().overlay(theme.divider).padding(.leading, 16)

                            Toggle("显示胎温", isOn: $showTyreTemperature)
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 11)
                            Divider().overlay(theme.divider).padding(.leading, 16)

                            VStack(alignment: .leading, spacing: 4) {
                                Toggle("显示 3D 车模", isOn: $show3DModel)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(theme.primaryText)
                                Text("关闭后主页以 2D 车图显示，可随时重新开启。")
                                    .font(.caption2)
                                    .foregroundStyle(theme.secondaryText)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 11)
                            Divider().overlay(theme.divider).padding(.leading, 16)

                            VStack(alignment: .leading, spacing: 6) {
                                Toggle("面容 / 设备密码二次验证", isOn: Binding(get: { controlAuthentication }, set: { value in
                                    guard !changingAuthentication else { return }
                                    changingAuthentication = true
                                    Task {
                                        defer { changingAuthentication = false }
                                        do {
                                            try await VehicleControlAuthentication.verify()
                                            controlAuthentication = value
                                        } catch { authenticationError = error.localizedDescription }
                                    }
                                }))
                                .disabled(changingAuthentication)
                                Text("默认开启；每次发送车控前验证身份，支持面容 ID、触控 ID 或设备密码。更改此设置也需要验证。")
                                    .font(.caption2).foregroundStyle(theme.secondaryText)
                                if let authenticationError { Text(authenticationError).font(.caption2).foregroundStyle(.orange) }
                                Toggle("所有车控前均弹窗确认", isOn: $model.confirmAllActions)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(theme.primaryText)
                                Text("开启后每次操作都会弹窗确认；关闭时按上方设置的「长按 / 点按」方式直接执行。")
                                    .font(.caption2)
                                    .foregroundStyle(theme.secondaryText)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)

                            Divider().overlay(theme.divider).padding(.leading, 16)

                            if model.provider == .chery {
                                VStack(alignment: .leading, spacing: 4) {
                                    Toggle("\(model.biometricName)登录", isOn: Binding(
                                        get: { model.biometricLoginEnabled && model.biometricChannelSupported },
                                        set: { next in Task { await model.setBiometricLogin(next) } }
                                    ))
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(theme.primaryText)
                                    .disabled(model.biometricBusy || model.isBusy || (!model.supportsBiometricLogin && !(model.biometricLoginEnabled && model.biometricChannelSupported)))
                                    Text(model.supportsBiometricLogin
                                         ? "开启时会先验证\(model.biometricName)，并把当前账号密码保存到本机钥匙串。账号在其他设备登录、本机被顶下线或退出登录后，可在登录页用\(model.biometricName)验证并自动重新登录。关闭也需要验证，并会清除已保存的凭据。"
                                         : "\(model.biometricName)登录仅支持「奇瑞汽车」App 账号密码登录通道，请切换到该通道并登录后开启。")
                                        .font(.caption2)
                                        .foregroundStyle(theme.secondaryText)
                                    if let error = model.biometricError, !model.biometricPasswordPrompt {
                                        Text(error).font(.caption2).foregroundStyle(.orange)
                                    }
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 11)

                                Divider().overlay(theme.divider).padding(.leading, 58)
                            }

                            localReminderRows(theme: theme)

                            Divider().overlay(theme.divider).padding(.leading, 58)

                            NavigationLink {
                                HomeQuickActionsSettingsView()
                            } label: {
                                StudioNavRow(
                                    icon: "app.badge",
                                    iconBg: theme.statusWarn,
                                    title: "长按 App 图标操作",
                                    subtitle: "配置桌面长按快捷车控菜单",
                                    theme: theme
                                )
                            }

                            Divider().overlay(theme.divider).padding(.leading, 58)

                            NavigationLink {
                                DiagnosticView()
                            } label: {
                                StudioNavRow(
                                    icon: "exclamationmark.bubble",
                                    iconBg: theme.accent,
                                    title: "问题反馈",
                                    subtitle: "遇到问题时查看和导出记录",
                                    theme: theme
                                )
                            }

                            Divider().overlay(theme.divider).padding(.leading, 58)

                            #if BLUETOOTH_KEYS_ENABLED
                            // 日常只保留一个钥匙入口，由页面按本机状态引导领取或连接。
                            NavigationLink {
                                SelfKeyView()
                            } label: {
                                StudioNavRow(
                                    icon: "key.horizontal.fill",
                                    iconBg: theme.statusReady,
                                    title: "数字钥匙",
                                    subtitle: "连接车辆 · 配对与连接状态",
                                    theme: theme
                                )
                            }

                            Divider().overlay(theme.divider).padding(.leading, 58)
                            #endif

                            NavigationLink {
                                WidgetHelpView()
                            } label: {
                                StudioNavRow(
                                    icon: "square.grid.2x2.fill",
                                    iconBg: theme.accent,
                                    title: "桌面小组件",
                                    subtitle: "添加桌面车控组件、填写 VIN 与结果通知",
                                    theme: theme
                                )
                            }

                            Divider().overlay(theme.divider).padding(.leading, 58)

                            NavigationLink {
                                HomeTopLayoutSettingsView()
                            } label: {
                                StudioNavRow(
                                    icon: "rectangle.3.group",
                                    iconBg: Color(red: 0.35, green: 0.56, blue: 0.98),
                                    title: "首页顶部自定义",
                                    subtitle: "上下位置 · 车况栏位标题与绑定字段",
                                    theme: theme
                                )
                            }

                        }
                        .glassCard(theme, radius: 24)

                        // Logout Card
                        Button {
                            model.logout()
                        } label: {
                            Text(model.isDemo ? "退出演示" : "退出登录")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.red)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 15)
                                .glassCard(theme, radius: 24)
                        }
                        .padding(.top, 4)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
                }
            }
            .navigationTitle("我的")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if let onClose {
                        Button { onClose() } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .accessibilityLabel("关闭")
                    }
                }
            }
            .alert("修改昵称", isPresented: $editingNickname) {
                TextField("输入车主昵称", text: $nicknameDraft)
                Button("保存") {
                    ownerNickname = nicknameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("留空将默认显示当前车辆名称。")
            }
            .fullScreenCover(isPresented: $showCarModelGallery) {
                CarModelGalleryView(
                    vehicleNames: galleryVehicleNames,
                    vehicleKey: model.selected?.vin ?? "default"
                )
            }
            .navigationDestination(isPresented: $showCreatorCenter) {
                CreatorCenterView()
            }
            .alert("创作者中心", isPresented: Binding(
                get: { creatorCenterNotice != nil },
                set: { if !$0 { creatorCenterNotice = nil } }
            )) {
                Button("好", role: .cancel) { creatorCenterNotice = nil }
            } message: {
                Text(creatorCenterNotice ?? "")
            }
            .sheet(isPresented: Binding(
                get: { model.biometricPasswordPrompt },
                set: { if !$0 { model.cancelBiometricSetup() } }
            )) {
                BiometricSetupSheet()
                    .environmentObject(model)
                    .presentationDetents([.medium])
            }
            .task { await model.loadCheckinProfile() }
        }
    }
}

private struct BluetoothSymbolShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var p = Path()
        // Center spine
        p.move(to: CGPoint(x: w * 0.50, y: 0))
        p.addLine(to: CGPoint(x: w * 0.50, y: h))
        // Upper loop
        p.move(to: CGPoint(x: w * 0.50, y: 0))
        p.addLine(to: CGPoint(x: w * 0.95, y: h * 0.27))
        p.addLine(to: CGPoint(x: w * 0.08, y: h * 0.72))
        // Lower loop
        p.move(to: CGPoint(x: w * 0.50, y: h))
        p.addLine(to: CGPoint(x: w * 0.95, y: h * 0.73))
        p.addLine(to: CGPoint(x: w * 0.08, y: h * 0.28))
        return p
    }
}

private struct StudioFeatureTile: View {
    let title: String
    let subtitle: String
    let icon: String
    let tint: Color
    let theme: StudioTheme
    let disabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                GlassIconTile(icon: icon, tint: tint, theme: theme, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(theme.secondaryText)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(theme, radius: 24)
        }
        .buttonStyle(StudioPressStyle())
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
    }
}

struct StudioNavRow: View {
    let icon: String
    let iconBg: Color
    let title: String
    let subtitle: String
    let theme: StudioTheme

    var body: some View {
        HStack(spacing: 12) {
            GlassIconTile(icon: icon, tint: iconBg, theme: theme, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.primaryText)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(theme.tertiaryText)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

// MARK: - Telemetry Pill Bar

struct TelemetryPillBar: View {
    let car: Vehicle
    let snapshot: VehicleSnapshot
    let theme: StudioTheme
    var slots: [TelemetrySlotConfig] = HomeTopLayoutConfig.defaultSlots

    private var visibleSlots: [TelemetrySlotConfig] {
        HomeTopLayoutConfig.visibleSlots(slots, for: car)
    }

    var body: some View {
        let compact = visibleSlots.count >= 5
        HStack(spacing: 0) {
            ForEach(Array(visibleSlots.enumerated()), id: \.element.id) { idx, slot in
                if idx > 0 {
                    divider
                }
                let resolved = TelemetryFieldResolver.resolve(
                    slot: slot,
                    car: car,
                    snapshot: snapshot,
                    theme: theme
                )
                slotColumn(resolved, compact: compact)
            }
        }
        .padding(.vertical, 12)
        .glassCard(theme, radius: 24)
    }

    @ViewBuilder
    private func slotColumn(_ resolved: ResolvedTelemetrySlot, compact: Bool) -> some View {
        VStack(spacing: compact ? 3 : 4) {
            if let dotColor = resolved.statusDotColor {
                HStack(spacing: 4) {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 6, height: 6)
                    Text(resolved.value)
                        .font(.system(size: compact ? 12 : 13, weight: .semibold))
                        .foregroundStyle(resolved.valueColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                }
            } else if compact, !resolved.unitText.isEmpty, resolved.value != "—" {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(resolved.value)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(resolved.valueColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                    Text(resolved.unitText)
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            } else {
                Text(resolved.value)
                    .font(.system(size: compact ? 15 : 16, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(resolved.valueColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }

            if let pct = resolved.progressPercent {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(theme.divider)
                        Capsule()
                            .fill(pct > 20 ? theme.statusReady : theme.statusWarn)
                            .frame(width: max(0, geo.size.width * min(1, max(0, pct / 100))))
                    }
                }
                .frame(height: 3)
                .padding(.horizontal, compact ? 6 : 12)
            }

            Text(compact ? resolved.shortLabel : resolved.bottomLabel)
                .font(.system(size: compact ? 9.5 : 10))
                .foregroundStyle(theme.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, compact ? 2 : 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(resolved.accessibilityLabel)
        .accessibilityValue(resolved.accessibilityValue)
    }

    private var divider: some View {
        Rectangle()
            .fill(theme.divider)
            .frame(width: 1, height: 24)
    }
}

// MARK: - Studio 3D Car Stage

private struct StudioCarStage: View {
    let theme: StudioTheme
    let isFlashing: Bool
    let isEngineRunning: Bool
    let updatedAt: String

    var body: some View {
        VStack(spacing: 4) {
            Image(theme.carImageName)
                .resizable()
                .scaledToFit()
                .frame(maxHeight: 225)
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
                .brightness(isFlashing ? 0.08 : 0)
                .shadow(
                    color: isEngineRunning ? theme.statusReady.opacity(0.22) : .clear,
                    radius: 24,
                    y: 8
                )

            Text("更新于 \(updatedAt)")
                .font(.system(size: 10))
                .foregroundStyle(theme.tertiaryText)
        }
        .padding(.horizontal, 8)
    }
}

// MARK: - Dock Controls

private struct HybridElectricStrip: View {
    let snapshot: VehicleSnapshot
    let theme: StudioTheme

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 5) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(theme.accent)
                Text("电池 \(snapshot.batteryPercent)%")
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(theme.primaryText)
            }

            let pct = Double(snapshot.batteryPercent) ?? 0
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(theme.divider)
                    Capsule()
                        .fill(theme.accent)
                        .frame(width: max(0, geo.size.width * min(1, max(0, pct / 100))))
                }
            }
            .frame(height: 3.5)

            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text("纯电")
                    .font(.system(size: 10))
                    .foregroundStyle(theme.secondaryText)
                Text(snapshot.electricRangeKm)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(theme.primaryText)
                Text("km")
                    .font(.system(size: 9.5))
                    .foregroundStyle(theme.secondaryText)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(theme.pillSurface, in: Capsule())
        .overlay(Capsule().stroke(theme.borderGradient, lineWidth: 1))
    }
}

private struct DockHeroStartButton: View {
    let title: String
    var icon: String = "power"
    let theme: StudioTheme
    let isRunning: Bool
    let isLoading: Bool
    let disabled: Bool
    let requiresHold: Bool
    let action: () -> Void

    @State private var holdProgress: CGFloat = 0
    @State private var isPressing = false
    @State private var pulse = false
    @State private var timer: Timer?

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                // Breathing studio halo
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                (isRunning ? theme.statusReady : theme.accent).opacity(isPressing ? 0.30 : (isRunning ? 0.22 : 0.11)),
                                .clear
                            ],
                            center: .center,
                            startRadius: 24,
                            endRadius: 48
                        )
                    )
                    .frame(width: 92, height: 92)
                    .scaleEffect(isRunning && pulse ? 1.08 : 1.0)
                    .animation(isRunning ? .easeInOut(duration: 1.8).repeatForever(autoreverses: true) : .default, value: pulse)

                // Liquid glass outer ring
                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: 74, height: 74)
                    .overlay(Circle().fill(isRunning ? theme.statusReady.opacity(0.18) : theme.accent.opacity(0.10)))
                    .overlay(
                        Circle().stroke(
                            isRunning
                                ? AnyShapeStyle(theme.statusReady.opacity(0.8))
                                : AnyShapeStyle(theme.glassBorder),
                            lineWidth: 1.6
                        )
                    )
                    .shadow(color: isRunning ? theme.statusReady.opacity(0.35) : theme.accent.opacity(0.20), radius: 16, x: 0, y: 8)

                if holdProgress > 0 {
                    Circle()
                        .trim(from: 0, to: holdProgress)
                        .stroke(isRunning ? theme.statusWarn : theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .frame(width: 74, height: 74)
                        .rotationEffect(.degrees(-90))
                }

                if isLoading {
                    ProgressView().tint(theme.primaryText)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 26, weight: .medium))
                        .foregroundStyle(isRunning ? theme.statusReady : theme.primaryText)
                }
            }
            .scaleEffect(isPressing ? 0.93 : 1.0)
            .contentShape(Circle())
            .onAppear { pulse = true }
            .onTapGesture {
                guard !disabled, !requiresHold else { return }
                action()
            }
            .onLongPressGesture(minimumDuration: requiresHold ? 0.45 : 0.01, maximumDistance: 28, pressing: { pressing in
                guard !disabled, requiresHold else {
                    isPressing = pressing
                    return
                }
                isPressing = pressing
                if pressing {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    startHold()
                } else {
                    cancelHold()
                }
            }, perform: {
                guard !disabled, requiresHold else { return }
                cancelHold()
                UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                action()
            })

            VStack(spacing: 1) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isRunning ? theme.statusReady : theme.primaryText)
                if requiresHold {
                    Text("长按触发")
                        .font(.system(size: 9))
                        .foregroundStyle(theme.tertiaryText)
                }
            }
        }
        .opacity(disabled && !isLoading ? 0.45 : 1)
        .animation(.easeOut(duration: 0.15), value: isPressing)
    }

    private func startHold() {
        timer?.invalidate()
        holdProgress = 0
        let start = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 0.016, repeats: true) { t in
            let p = min(1.0, Date().timeIntervalSince(start) / 0.45)
            holdProgress = p
            if p >= 1.0 { t.invalidate() }
        }
    }

    private func cancelHold() {
        timer?.invalidate()
        timer = nil
        withAnimation(.easeOut(duration: 0.15)) { holdProgress = 0 }
    }
}

private struct DockCircleButton: View {
    let title: String
    let icon: String
    let size: CGFloat
    let theme: StudioTheme
    let isActive: Bool
    let isLoading: Bool
    let disabled: Bool
    var requiresHold: Bool = false
    let action: () -> Void

    @State private var holdProgress: CGFloat = 0
    @State private var isPressing = false
    @State private var timer: Timer?

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: size, height: size)
                    .overlay(Circle().fill(isActive ? theme.statusWarn.opacity(0.16) : Color.white.opacity(theme.isDark ? 0.04 : 0.30)))
                    .overlay(
                        Circle().stroke(
                            isActive ? AnyShapeStyle(theme.statusWarn.opacity(0.7)) : AnyShapeStyle(theme.glassBorder),
                            lineWidth: 1
                        )
                    )
                    .shadow(color: theme.glassShadow, radius: 8, x: 0, y: 4)

                if holdProgress > 0 {
                    Circle()
                        .trim(from: 0, to: holdProgress)
                        .stroke(theme.statusWarn, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .frame(width: size, height: size)
                        .rotationEffect(.degrees(-90))
                }

                if isLoading {
                    ProgressView().controlSize(.small).tint(theme.primaryText)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(isActive ? theme.statusWarn : theme.primaryText)
                }
            }
            .scaleEffect(isPressing ? 0.93 : 1.0)
            .contentShape(Circle())
            .onTapGesture {
                guard !disabled, !requiresHold else { return }
                action()
            }
            .onLongPressGesture(minimumDuration: requiresHold ? 0.45 : 0.01, maximumDistance: 24, pressing: { pressing in
                guard !disabled, requiresHold else {
                    isPressing = pressing
                    return
                }
                isPressing = pressing
                if pressing { startHold() } else { cancelHold() }
            }, perform: {
                guard !disabled, requiresHold else { return }
                cancelHold()
                UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                action()
            })

            Text(requiresHold ? "\(title)(长按)" : title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(theme.secondaryText)
        }
        .opacity(disabled && !isLoading ? 0.45 : 1)
        .animation(.easeOut(duration: 0.15), value: isPressing)
    }

    private func startHold() {
        timer?.invalidate()
        holdProgress = 0
        let start = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 0.016, repeats: true) { t in
            let p = min(1.0, Date().timeIntervalSince(start) / 0.45)
            holdProgress = p
            if p >= 1.0 { t.invalidate() }
        }
    }

    private func cancelHold() {
        timer?.invalidate()
        timer = nil
        withAnimation(.easeOut(duration: 0.15)) { holdProgress = 0 }
    }
}

private struct DockGridButton: View {
    let title: String
    let icon: String
    let theme: StudioTheme
    let isActive: Bool
    let isLoading: Bool
    let disabled: Bool
    var requiresHold: Bool = false
    var isSpinning: Bool = false
    let action: () -> Void

    @State private var isPressing = false
    @State private var holdProgress: CGFloat = 0
    @State private var spin = false
    @State private var timer: Timer?

    var body: some View {
        ZStack(alignment: .leading) {
            if holdProgress > 0 {
                GeometryReader { geo in
                    theme.accent.opacity(0.22)
                        .frame(width: geo.size.width * holdProgress)
                }
            }

            VStack(spacing: 6) {
                if isLoading {
                    ProgressView().controlSize(.small).tint(theme.accent).frame(height: 18)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(isActive ? theme.accent : theme.primaryText.opacity(0.9))
                        .frame(height: 18)
                        .rotationEffect(.degrees(isSpinning && spin ? 360 : 0))
                        .animation(isSpinning ? .linear(duration: 2.2).repeatForever(autoreverses: false) : .default, value: spin)
                }
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(isActive ? theme.accent : theme.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
        }
        .background(
            theme.isDark ? Color.white.opacity(0.06) : Color.white.opacity(0.60),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(isActive ? AnyShapeStyle(theme.accent.opacity(0.5)) : AnyShapeStyle(theme.borderGradient), lineWidth: 1)
        )
        .scaleEffect(isPressing ? 0.96 : 1.0)
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .opacity(disabled && !isLoading ? 0.45 : 1)
        .onAppear { spin = true }
        .onTapGesture {
            guard !disabled, !requiresHold else { return }
            action()
        }
        .onLongPressGesture(minimumDuration: requiresHold ? 0.45 : 0.01, maximumDistance: 24, pressing: { pressing in
            guard !disabled, requiresHold else {
                isPressing = pressing
                return
            }
            isPressing = pressing
            if pressing {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                startHold()
            } else {
                cancelHold()
            }
        }, perform: {
            guard !disabled, requiresHold else { return }
            cancelHold()
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
            action()
        })
        .animation(.easeOut(duration: 0.15), value: isPressing)
    }

    private func startHold() {
        timer?.invalidate()
        holdProgress = 0
        let start = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 0.016, repeats: true) { t in
            let p = min(1.0, Date().timeIntervalSince(start) / 0.45)
            holdProgress = p
            if p >= 1.0 { t.invalidate() }
        }
    }

    private func cancelHold() {
        timer?.invalidate()
        timer = nil
        withAnimation(.easeOut(duration: 0.15)) { holdProgress = 0 }
    }
}

private struct FloatingToast: View {
    let banner: CommandBannerState
    let theme: StudioTheme
    let onQuery: () -> Void
    let onDismiss: () -> Void
    var onDismissTransient: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            switch banner {
            case .idle:
                EmptyView()
            case .working(let text):
                ProgressView().controlSize(.small).tint(theme.accent)
                Text(text).font(.caption.weight(.medium))
            case .success(let text):
                Image(systemName: "checkmark.circle.fill").foregroundStyle(theme.statusReady)
                Text(text).font(.caption.weight(.medium))
            case .failure(let text):
                Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
                Text(text).font(.caption.weight(.medium)).lineLimit(2)
                Button("关闭") {
                    if let onDismissTransient { onDismissTransient() } else { onDismiss() }
                }
                .font(.caption2)
                .foregroundStyle(theme.secondaryText)
            case .pending(_, let text):
                Image(systemName: "clock.badge.exclamationmark").foregroundStyle(theme.statusWarn)
                Text(text).font(.caption).lineLimit(2)
                Button("查询", action: onQuery)
                    .font(.caption2.bold())
                    .buttonStyle(.bordered)
                Button("忽略", action: onDismiss)
                    .font(.caption2)
                    .foregroundStyle(theme.secondaryText)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .foregroundStyle(theme.primaryText)
        .glassPill(theme)
    }
}

// MARK: - Sheets

private struct ClimateSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    private var thermalColor: Color {
        let t = Double(model.airTemperature - 16) / 14.0
        if t < 0.4 { return Color(red: 0.35, green: 0.78, blue: 1.0) }
        if t > 0.65 { return Color(red: 0.98, green: 0.56, blue: 0.24) }
        return Color(red: 0.28, green: 0.84, blue: 0.65)
    }

    var body: some View {
        let theme = StudioTheme(scheme: colorScheme)
        NavigationStack {
            ZStack {
                StudioBackdrop(theme: theme)

                RadialGradient(
                    colors: [thermalColor.opacity(0.18), .clear],
                    center: .top,
                    startRadius: 10,
                    endRadius: 240
                )
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 0.3), value: model.airTemperature)

                VStack(spacing: 20) {
                    // Temperature Readout + Stepper
                    VStack(spacing: 14) {
                        HStack(spacing: 28) {
                            Button {
                                if model.airTemperature > 16 {
                                    model.airTemperature -= 1
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                }
                            } label: {
                                Image(systemName: "minus")
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(theme.primaryText)
                                    .frame(width: 44, height: 44)
                                    .background(theme.tileSurface, in: Circle())
                                    .overlay(Circle().stroke(theme.borderGradient, lineWidth: 1))
                            }
                            .disabled(model.airTemperature <= 16)

                            Text("\(model.airTemperature)°C")
                                .font(.system(size: 52, weight: .light, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(thermalColor)
                                .frame(minWidth: 120)

                            Button {
                                if model.airTemperature < 30 {
                                    model.airTemperature += 1
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                }
                            } label: {
                                Image(systemName: "plus")
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(theme.primaryText)
                                    .frame(width: 44, height: 44)
                                    .background(theme.tileSurface, in: Circle())
                                    .overlay(Circle().stroke(theme.borderGradient, lineWidth: 1))
                            }
                            .disabled(model.airTemperature >= 30)
                        }

                        // Quick Thermal Presets
                        HStack(spacing: 8) {
                            presetPill("18° 极速制冷", temp: 18, theme: theme)
                            presetPill("24° 舒适", temp: 24, theme: theme)
                            presetPill("28° 暖风", temp: 28, theme: theme)
                        }
                    }
                    .padding(18)
                    .glassCard(theme, radius: 28, tint: thermalColor)

                    // Duration Selector
                    VStack(alignment: .leading, spacing: 10) {
                        Text("运行时长")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(theme.secondaryText)
                        HStack(spacing: 8) {
                            ForEach([5, 10, 15, 30], id: \.self) { mins in
                                Button {
                                    model.airMinutes = mins
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                } label: {
                                    Text("\(mins) 分")
                                        .font(.caption.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .background(model.airMinutes == mins ? thermalColor.opacity(0.2) : theme.tileSurface, in: RoundedRectangle(cornerRadius: 12))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12)
                                                .stroke(model.airMinutes == mins ? AnyShapeStyle(thermalColor.opacity(0.6)) : AnyShapeStyle(theme.borderGradient), lineWidth: 1)
                                        )
                                        .foregroundStyle(model.airMinutes == mins ? thermalColor : theme.primaryText)
                                }
                            }
                        }
                    }
                    .padding(16)
                    .glassCard(theme, radius: 24)

                    // Action Buttons
                    HStack(spacing: 12) {
                        Button {
                            dismiss()
                            Task { await model.perform(.airOff) }
                        } label: {
                            Text("关闭空调")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(theme.glassBorder, lineWidth: 1))
                                .foregroundStyle(.red)
                        }

                        Button {
                            dismiss()
                            Task { await model.perform(.airOn, airTemp: model.airTemperature, airMinutes: model.airMinutes) }
                        } label: {
                            Text("开启空调")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(
                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .fill(LinearGradient(colors: [thermalColor, thermalColor.opacity(0.78)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                )
                                .shadow(color: thermalColor.opacity(0.35), radius: 12, x: 0, y: 6)
                                .foregroundStyle(.white)
                        }
                    }

                    Spacer()
                }
                .padding(18)
            }
            .navigationTitle("空调控制")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("关闭") { dismiss() } }
        }
    }

    private func presetPill(_ title: String, temp: Int, theme: StudioTheme) -> some View {
        let active = model.airTemperature == temp
        return Button {
            model.airTemperature = temp
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        } label: {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(active ? thermalColor.opacity(0.18) : theme.tileSurface, in: Capsule())
                .overlay(Capsule().stroke(active ? AnyShapeStyle(thermalColor.opacity(0.6)) : AnyShapeStyle(theme.borderGradient), lineWidth: 1))
                .foregroundStyle(active ? thermalColor : theme.secondaryText)
        }
    }
}

private struct LocationSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @State private var coordinate: CLLocationCoordinate2D?
    @State private var loading = true

    var body: some View {
        let theme = StudioTheme(scheme: colorScheme)
        NavigationStack {
            Group {
                if loading {
                    ProgressView("正在获取车辆位置…")
                } else if let coordinate {
                    Map(initialPosition: .region(MKCoordinateRegion(
                        center: coordinate,
                        span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
                    ))) {
                        Marker(model.selected?.name ?? "爱车", systemImage: "car.fill", coordinate: coordinate)
                            .tint(theme.accent)
                    }
                    .ignoresSafeArea(edges: .bottom)
                } else {
                    ContentUnavailableView(
                        "暂无位置信息",
                        systemImage: "location.slash",
                        description: Text(model.locationError ?? "请确认车辆已开启定位上报。")
                    )
                }
            }
            .navigationTitle("车辆位置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("关闭") { dismiss() } }
            .task {
                coordinate = await model.fetchLocation()
                loading = false
            }
        }
    }
}

#if BLUETOOTH_KEYS_ENABLED
/// Read-only status. Remote controls keep their existing execution path.
private struct HomeKeyConnectionNotice: View {
    let vin: String
    let theme: StudioTheme
    let openKey: () -> Void
    @ObservedObject private var channel = SelfKeyChannel.shared

    var body: some View {
        if channel.vehicleVIN == vin && (channel.running || channel.daemonRunning) {
            Button(action: openKey) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: channel.isConnectionVerified
                          ? "key.radiowaves.forward.fill" : "antenna.radiowaves.left.and.right")
                        .foregroundStyle(channel.isConnectionVerified ? theme.statusReady : theme.accent)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(channel.userStatusTitle)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(theme.primaryText)
                        Text("近场钥匙连接 · 远程按钮仍使用网络")
                            .font(.caption2)
                            .foregroundStyle(theme.secondaryText)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(theme.secondaryText)
                }
                .padding(10)
                .background(theme.tileSurface, in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .accessibilityHint("查看数字钥匙连接进度")
        }
    }
}
#endif
