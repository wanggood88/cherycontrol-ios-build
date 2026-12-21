import SwiftUI

// MARK: - Cockpit HUD (深色科技座舱风格，兼容浅色冰蓝主题)

struct HudPalette {
    let isDark: Bool
    let bgTop: Color
    let bgBottom: Color
    let glowPrimary: Color
    let glowSecondary: Color
    let grid: Color
    let panel: Color
    let panelStrong: Color
    let stroke: Color
    let text: Color
    let subtext: Color
    let faint: Color
    let accent: Color
    let accent2: Color
    let good: Color
    let warn: Color

    init(theme: StudioTheme) {
        isDark = theme.isDark
        if theme.isDark {
            bgTop = Color(red: 0.020, green: 0.031, blue: 0.062)
            bgBottom = Color(red: 0.006, green: 0.009, blue: 0.020)
            glowPrimary = Color(red: 0.12, green: 0.74, blue: 1.0)
            glowSecondary = Color(red: 0.32, green: 0.30, blue: 1.0)
            grid = Color(red: 0.24, green: 0.74, blue: 1.0)
            panel = Color.white.opacity(0.045)
            panelStrong = Color.white.opacity(0.075)
            stroke = Color.white.opacity(0.14)
            text = Color.white
            subtext = Color.white.opacity(0.62)
            faint = Color.white.opacity(0.36)
            accent = Color(red: 0.24, green: 0.86, blue: 1.0)
            accent2 = Color(red: 0.36, green: 0.50, blue: 1.0)
            good = Color(red: 0.20, green: 0.92, blue: 0.66)
            warn = Color(red: 1.0, green: 0.64, blue: 0.18)
        } else {
            bgTop = Color(red: 0.947, green: 0.965, blue: 0.992)
            bgBottom = Color(red: 0.878, green: 0.910, blue: 0.962)
            glowPrimary = Color(red: 0.18, green: 0.56, blue: 1.0)
            glowSecondary = Color(red: 0.32, green: 0.42, blue: 0.96)
            grid = Color(red: 0.08, green: 0.30, blue: 0.62)
            panel = Color.white.opacity(0.60)
            panelStrong = Color.white.opacity(0.82)
            stroke = Color(red: 0.08, green: 0.20, blue: 0.38).opacity(0.18)
            text = Color(red: 0.045, green: 0.075, blue: 0.14)
            subtext = Color(red: 0.16, green: 0.24, blue: 0.38).opacity(0.80)
            faint = Color(red: 0.16, green: 0.24, blue: 0.38).opacity(0.48)
            accent = Color(red: 0.0, green: 0.42, blue: 0.96)
            accent2 = Color(red: 0.18, green: 0.56, blue: 1.0)
            good = Color(red: 0.0, green: 0.62, blue: 0.42)
            warn = Color(red: 0.93, green: 0.47, blue: 0.02)
        }
    }

    var accentGradient: LinearGradient {
        LinearGradient(colors: [accent, accent2], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

struct CockpitLayout {
    let isLandscape: Bool

    init(size: CGSize) {
        isLandscape = size.width > size.height * 1.15
    }
}

// MARK: - 全屏科技背景

struct HudBackdrop: View {
    let palette: HudPalette

    var body: some View {
        ZStack {
            LinearGradient(colors: [palette.bgTop, palette.bgBottom], startPoint: .top, endPoint: .bottom)
            RadialGradient(
                colors: [palette.glowPrimary.opacity(palette.isDark ? 0.24 : 0.16), .clear],
                center: UnitPoint(x: 0.5, y: 0.30),
                startRadius: 10,
                endRadius: 430
            )
            RadialGradient(
                colors: [palette.glowSecondary.opacity(palette.isDark ? 0.22 : 0.10), .clear],
                center: UnitPoint(x: 0.94, y: 0.04),
                startRadius: 10,
                endRadius: 320
            )
            HudGridCanvas(color: palette.grid)
                .opacity(palette.isDark ? 0.55 : 0.34)
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.30),
                            .init(color: .black.opacity(0.75), location: 0.58),
                            .init(color: .black, location: 0.80),
                            .init(color: .black.opacity(0.45), location: 1.0),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            LinearGradient(
                colors: [.clear, Color.black.opacity(palette.isDark ? 0.32 : 0.0)],
                startPoint: .center,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

private struct HudGridCanvas: View {
    let color: Color

    var body: some View {
        Canvas { context, size in
            guard size.width > 1, size.height > 1 else { return }
            let horizon = size.height * 0.60
            var gridPath = Path()

            let rows = 13
            for i in 1...rows {
                let t = CGFloat(i) / CGFloat(rows)
                let curve = t * t
                let y = horizon + (size.height - horizon) * curve
                gridPath.move(to: CGPoint(x: 0, y: y))
                gridPath.addLine(to: CGPoint(x: size.width, y: y))
            }

            let vanish = CGPoint(x: size.width / 2, y: horizon - size.height * 0.20)
            let cols = 14
            for i in 0...cols {
                let t = CGFloat(i) / CGFloat(cols)
                let bottomX = size.width * (t * 1.7 - 0.35)
                gridPath.move(to: vanish)
                gridPath.addLine(to: CGPoint(x: bottomX, y: size.height))
            }
            context.stroke(gridPath, with: .color(color.opacity(0.34)), lineWidth: 0.6)

            var horizonPath = Path()
            horizonPath.move(to: CGPoint(x: 0, y: horizon))
            horizonPath.addLine(to: CGPoint(x: size.width, y: horizon))
            context.stroke(horizonPath, with: .color(color.opacity(0.32)), lineWidth: 1)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - HUD 玻璃面板

struct HudPanelModifier: ViewModifier {
    let palette: HudPalette
    var radius: CGFloat = 20
    var highlighted: Bool = false

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(palette.panel)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(palette.isDark ? 0.08 : 0.45),
                                        Color.white.opacity(0.0),
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: highlighted
                                ? [palette.accent.opacity(0.85), palette.accent.opacity(0.20)]
                                : [palette.stroke, palette.stroke.opacity(0.35)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: highlighted ? 1.2 : 0.9
                    )
            )
            .shadow(
                color: palette.isDark
                    ? Color.black.opacity(0.35)
                    : Color(red: 0.1, green: 0.2, blue: 0.4).opacity(0.10),
                radius: 14,
                x: 0,
                y: 8
            )
    }
}

extension View {
    func hudPanel(_ palette: HudPalette, radius: CGFloat = 20, highlighted: Bool = false) -> some View {
        modifier(HudPanelModifier(palette: palette, radius: radius, highlighted: highlighted))
    }
}

// MARK: - 车模舞台装饰（光晕底座 / 四角取景框）

struct HudPedestal: View {
    let palette: HudPalette

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                Ellipse()
                    .fill(
                        RadialGradient(
                            colors: [palette.accent.opacity(palette.isDark ? 0.24 : 0.16), .clear],
                            center: .center,
                            startRadius: 4,
                            endRadius: w * 0.40
                        )
                    )
                    .frame(width: w * 0.94, height: h * 0.56)
                    .position(x: w / 2, y: h * 0.56)
                    .blur(radius: 10)

                Ellipse()
                    .stroke(palette.accent.opacity(palette.isDark ? 0.32 : 0.26), lineWidth: 1)
                    .frame(width: w * 0.72, height: h * 0.20)
                    .position(x: w / 2, y: h * 0.72)

                Ellipse()
                    .stroke(
                        palette.accent.opacity(palette.isDark ? 0.16 : 0.12),
                        style: StrokeStyle(lineWidth: 1, dash: [3, 6])
                    )
                    .frame(width: w * 0.90, height: h * 0.26)
                    .position(x: w / 2, y: h * 0.72)
            }
        }
        .allowsHitTesting(false)
    }
}

struct HudCornerBrackets: View {
    let color: Color
    var length: CGFloat = 16
    var lineWidth: CGFloat = 1.6

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let l = min(length, min(w, h) * 0.22)
            Path { p in
                p.move(to: CGPoint(x: 0, y: l))
                p.addLine(to: CGPoint(x: 0, y: 0))
                p.addLine(to: CGPoint(x: l, y: 0))

                p.move(to: CGPoint(x: w - l, y: 0))
                p.addLine(to: CGPoint(x: w, y: 0))
                p.addLine(to: CGPoint(x: w, y: l))

                p.move(to: CGPoint(x: 0, y: h - l))
                p.addLine(to: CGPoint(x: 0, y: h))
                p.addLine(to: CGPoint(x: l, y: h))

                p.move(to: CGPoint(x: w - l, y: h))
                p.addLine(to: CGPoint(x: w, y: h))
                p.addLine(to: CGPoint(x: w, y: h - l))
            }
            .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
        }
        .allowsHitTesting(false)
    }
}

struct HudStageOverlay: View {
    let palette: HudPalette

    var body: some View {
        ZStack {
            HudCornerBrackets(color: palette.accent.opacity(palette.isDark ? 0.62 : 0.55))
                .padding(.horizontal, 2)
                .padding(.vertical, 6)
            VStack {
                HStack(spacing: 5) {
                    Circle()
                        .fill(palette.good)
                        .frame(width: 5, height: 5)
                    Text("LIVE · 3D VIEW")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .tracking(1.1)
                    Spacer(minLength: 4)
                    Text("360° · 拖动旋转")
                        .font(.system(size: 9, weight: .medium))
                }
                .foregroundStyle(palette.faint)
                .padding(.horizontal, 14)
                .padding(.top, 10)
                Spacer(minLength: 0)
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - 车况数据条

struct HudTelemetryStrip: View {
    let slots: [TelemetrySlotConfig]
    let car: Vehicle
    let snapshot: VehicleSnapshot
    let palette: HudPalette
    let theme: StudioTheme

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(slots.enumerated()), id: \.element.id) { index, slot in
                if index > 0 {
                    Rectangle()
                        .fill(palette.stroke.opacity(0.75))
                        .frame(width: 1, height: 34)
                }
                HudTelemetryCell(slot: slot, car: car, snapshot: snapshot, palette: palette, theme: theme)
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 4)
        .hudPanel(palette, radius: 20)
    }
}

private struct HudTelemetryCell: View {
    let slot: TelemetrySlotConfig
    let car: Vehicle
    let snapshot: VehicleSnapshot
    let palette: HudPalette
    let theme: StudioTheme

    var body: some View {
        let resolved = TelemetryFieldResolver.resolve(slot: slot, car: car, snapshot: snapshot, theme: theme)
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                if let dot = resolved.statusDotColor {
                    Circle()
                        .fill(dot)
                        .frame(width: 5, height: 5)
                }
                Text(resolved.bottomLabel)
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.4)
                    .foregroundStyle(palette.subtext)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            Text(resolved.value)
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(palette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.60)
            if let pct = resolved.progressPercent {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(palette.stroke.opacity(0.55))
                        Capsule()
                            .fill(palette.accentGradient)
                            .frame(width: max(0, geo.size.width * min(1, max(0, pct / 100))))
                    }
                }
                .frame(height: 3)
            } else {
                Rectangle()
                    .fill(palette.accent.opacity(0.45))
                    .frame(width: 18, height: 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(resolved.accessibilityLabel)
        .accessibilityValue(resolved.accessibilityValue)
    }
}

// MARK: - TPMS 胎压监测面板（按真实车轮位置 2×2 布局）

struct HudTyrePanel: View {
    let tyres: [TyreReading]
    let palette: HudPalette
    @AppStorage("chery.tyreUnit") private var unitRaw = TyrePressureUnit.bar.rawValue
    @AppStorage("chery.showTyreTemperature") private var showTemperature = true

    private var unit: TyrePressureUnit { TyrePressureUnit(rawValue: unitRaw) ?? .bar }

    private var hasAnyData: Bool {
        tyres.contains { $0.pressureKPa != nil || $0.warning != nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                Image(systemName: "gauge.with.dots.needle.33percent")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.accent)
                Text("TPMS 胎压监测")
                    .font(.system(size: 12, weight: .bold))
                    .tracking(0.3)
                    .foregroundStyle(palette.text)
                Spacer(minLength: 4)
                Text(unit.rawValue.uppercased() + (showTemperature ? " · ℃" : ""))
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.faint)
            }

            HStack(alignment: .center, spacing: 8) {
                VStack(spacing: 8) {
                    tyreCell(id: "frontLeft", fallback: "左前")
                    tyreCell(id: "backLeft", fallback: "左后")
                }
                CarTopGlyph(tyres: tyres, palette: palette)
                VStack(spacing: 8) {
                    tyreCell(id: "frontRight", fallback: "右前")
                    tyreCell(id: "backRight", fallback: "右后")
                }
            }

            if !hasAnyData {
                Text("车辆本次未上报胎压，下次刷新后自动显示。")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(palette.faint)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(14)
        .hudPanel(palette, radius: 22)
    }

    private func tyreCell(id: String, fallback: String) -> some View {
        HudTyreCell(
            tyre: tyres.first(where: { $0.id == id }),
            fallbackTitle: fallback,
            unit: unit,
            showTemperature: showTemperature,
            palette: palette
        )
    }
}

private struct HudTyreCell: View {
    let tyre: TyreReading?
    let fallbackTitle: String
    let unit: TyrePressureUnit
    let showTemperature: Bool
    let palette: HudPalette

    private var isLow: Bool {
        if tyre?.warning == true { return true }
        if let kpa = tyre?.pressureKPa, kpa < 200 { return true }
        return false
    }

    private var hasReading: Bool { tyre?.pressureKPa != nil || tyre?.warning != nil }

    private var statusColor: Color {
        guard let tyre else { return palette.faint }
        if !tyre.hasData && tyre.warning == nil { return palette.faint }
        return isLow ? palette.warn : palette.good
    }

    private var valueText: String {
        if let tyre, tyre.pressureKPa != nil {
            return tyre.pressureText(unit: unit)
        }
        if let warning = tyre?.warning {
            return warning ? "低压" : "正常"
        }
        return "—"
    }

    private var label: String {
        if let title = tyre?.title, !title.isEmpty { return title }
        return fallbackTitle
    }

    private var valueColor: Color {
        isLow ? palette.warn : palette.text
    }

    private var borderColor: Color {
        isLow ? palette.warn.opacity(0.55) : palette.stroke.opacity(0.8)
    }

    private var temperatureValue: String {
        tyre?.temperatureText ?? "— ℃"
    }

    private var accessibilityText: String {
        var text = valueText + " " + unit.rawValue
        if showTemperature {
            text += "，胎温 " + (tyre?.temperatureText ?? "未知")
        }
        return text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            titleRow
            valueRow
            metaRow
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cellBackground)
        .overlay(cellBorder)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label + "胎压")
        .accessibilityValue(accessibilityText)
    }

    private var titleRow: some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(palette.subtext)
            Spacer(minLength: 2)
            Circle()
                .fill(statusColor)
                .frame(width: 5, height: 5)
        }
    }

    private var valueRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(valueText)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.62)
            if tyre?.pressureKPa != nil {
                Text(unit.rawValue)
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundStyle(palette.faint)
            }
        }
    }

    @ViewBuilder
    private var metaRow: some View {
        HStack(spacing: 3) {
            if showTemperature {
                Text(temperatureValue)
                    .font(.system(size: 9, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(palette.faint)
            }
            Spacer(minLength: 0)
            if isLow {
                Text("偏低")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(palette.warn)
            }
        }
    }

    private var cellBackground: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(palette.panelStrong)
    }

    private var cellBorder: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(borderColor, lineWidth: 0.8)
    }
}

private struct CarTopGlyph: View {
    let tyres: [TyreReading]
    let palette: HudPalette

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                // 车身俯视轮廓
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(palette.panelStrong)
                    .frame(width: 26, height: 56)
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(palette.accent.opacity(0.5), lineWidth: 1)
                    )
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(palette.accent.opacity(0.32))
                    .frame(width: 17, height: 10)
                    .offset(y: -13)
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(palette.accent.opacity(0.16))
                    .frame(width: 15, height: 9)
                    .offset(y: 6)

                // 四个车轮状态点，与左右胎压卡片位置对应
                wheel("frontLeft").offset(x: -17, y: -17)
                wheel("frontRight").offset(x: 17, y: -17)
                wheel("backLeft").offset(x: -17, y: 17)
                wheel("backRight").offset(x: 17, y: 17)
            }
            .frame(width: 52, height: 62)

            Text("胎压")
                .font(.system(size: 8, weight: .semibold))
                .tracking(0.4)
                .foregroundStyle(palette.faint)
        }
        .frame(width: 56)
    }

    private func wheel(_ id: String) -> some View {
        let tyre = tyres.first(where: { $0.id == id })
        let low = tyre?.warning == true || ((tyre?.pressureKPa ?? 999) < 200 && tyre?.pressureKPa != nil)
        let color: Color = low ? palette.warn : (tyre?.hasData == true ? palette.good : palette.faint)
        return Capsule()
            .fill(color.opacity(0.9))
            .frame(width: 5, height: 12)
    }
}

// MARK: - 主控圆形按钮（带长按进度环）

struct HudOrbButton: View {
    let title: String
    let icon: String
    let palette: HudPalette
    let accent: Color
    let size: CGFloat
    var isActive: Bool = false
    var isLoading: Bool = false
    var disabled: Bool = false
    var requiresHold: Bool = false
    let action: () -> Void

    @State private var holdProgress: CGFloat = 0
    @State private var isPressing = false
    @State private var timer: Timer?

    var body: some View {
        VStack(spacing: 7) {
            orb
            label
        }
        .opacity(disabled && !isLoading ? 0.42 : 1)
        .animation(.easeOut(duration: 0.15), value: isPressing)
    }

    private var orb: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            (isActive ? accent : palette.accent).opacity(isPressing ? 0.34 : (isActive ? 0.24 : 0.10)),
                            .clear,
                        ],
                        center: .center,
                        startRadius: size * 0.28,
                        endRadius: size * 0.74
                    )
                )
                .frame(width: size * 1.56, height: size * 1.56)

            Circle()
                .stroke(palette.stroke.opacity(0.9), style: StrokeStyle(lineWidth: 1, dash: [2.5, 4.5]))
                .frame(width: size + 14, height: size + 14)

            Circle()
                .fill(.ultraThinMaterial)
                .overlay(Circle().fill(isActive ? accent.opacity(0.16) : palette.panel))
                .overlay(Circle().strokeBorder(isActive ? accent.opacity(0.88) : palette.stroke, lineWidth: isActive ? 1.6 : 1.0))
                .frame(width: size, height: size)
                .shadow(color: (isActive ? accent : palette.accent).opacity(isActive ? 0.38 : 0.14), radius: 14, x: 0, y: 6)

            if holdProgress > 0 {
                Circle()
                    .trim(from: 0, to: holdProgress)
                    .stroke(accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .frame(width: size + 7, height: size + 7)
                    .rotationEffect(.degrees(-90))
            }

            if isLoading {
                ProgressView().tint(palette.text)
            } else {
                Image(systemName: icon)
                    .font(.system(size: size * 0.34, weight: .semibold))
                    .foregroundStyle(isActive ? accent : palette.text)
            }
        }
        .frame(width: size + 16, height: size + 16)
        .scaleEffect(isPressing ? 0.94 : 1.0)
        .contentShape(Circle())
        .onTapGesture {
            guard !disabled, !requiresHold else { return }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        }
        .onLongPressGesture(minimumDuration: requiresHold ? 0.45 : 0.01, maximumDistance: 30, pressing: { pressing in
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
    }

    private var label: some View {
        VStack(spacing: 1) {
            Text(title)
                .font(.system(size: size >= 70 ? 12.5 : 11, weight: .semibold))
                .foregroundStyle(isActive ? accent : palette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if requiresHold {
                Text("长按触发")
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundStyle(palette.faint)
            }
        }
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

// MARK: - 快捷控制方格按钮

struct HudActionChip: View {
    let title: String
    let icon: String
    let palette: HudPalette
    var isActive: Bool = false
    var isLoading: Bool = false
    var disabled: Bool = false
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
                    palette.accent.opacity(0.22)
                        .frame(width: geo.size.width * holdProgress)
                }
            }

            VStack(spacing: 5) {
                Group {
                    if isLoading {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(palette.accent)
                            .frame(height: 18)
                    } else {
                        Image(systemName: icon)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(isActive ? palette.accent : palette.text.opacity(0.9))
                            .frame(height: 18)
                            .rotationEffect(.degrees(isSpinning && spin ? 360 : 0))
                            .animation(isSpinning ? .linear(duration: 2.4).repeatForever(autoreverses: false) : .default, value: spin)
                    }
                }
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(isActive ? palette.accent : palette.subtext)
                    .lineLimit(1)
                    .minimumScaleFactor(0.70)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
        }
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isActive ? palette.accent.opacity(palette.isDark ? 0.14 : 0.10) : palette.panel)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isActive ? palette.accent.opacity(0.65) : palette.stroke.opacity(0.75), lineWidth: 1)
        )
        .scaleEffect(isPressing ? 0.96 : 1.0)
        .opacity(disabled && !isLoading ? 0.42 : 1)
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onAppear {
            if isSpinning { spin = true }
        }
        .onChange(of: isSpinning) { _, on in
            spin = on
        }
        .onTapGesture {
            guard !disabled, !requiresHold else { return }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        }
        .onLongPressGesture(minimumDuration: requiresHold ? 0.45 : 0.01, maximumDistance: 26, pressing: { pressing in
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
