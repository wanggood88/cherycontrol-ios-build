import SwiftUI

/// The editor and home page intentionally share the exact same appearance rendering.
struct ControlTileCard: View {
    @Environment(\.appAccent) private var themeAccent
    let control: ConfiguredControl
    let appearance: ControlAreaAppearance
    var snapshot: VehicleSnapshot? = nil
    @Environment(\.dynamicTypeSize) private var dynamicType
    private var state: ControlTileState? { snapshot.map { ControlTileState(control: control, snapshot: $0) } }
    private var title: String { state?.title ?? control.title }
    private var icon: String { state?.icon ?? control.icon }
    var body: some View {
        VStack(alignment: appearance.centered ? .center : .leading, spacing: control.layoutSize().height <= 2 ? 4 : 10) {
            if control.layoutSize().width < 3 && !dynamicType.isAccessibilitySize {
                if appearance.showIcons { Image(systemName: icon).font(.system(size: 12)).foregroundStyle(themeAccent) }
                else { Text(String(title.prefix(1))).font(.system(size: 12)) }
            } else {
                if appearance.showIcons && control.layoutSize().height > 2 {
                    Image(systemName: icon).font(.title2).foregroundStyle(themeAccent)
                }
                Text(title).font(dynamicType.isAccessibilitySize ? .title3 : .system(size: appearance.fontSize, weight: .semibold)).foregroundStyle(.primary).lineLimit(2)
                if appearance.showHints && control.layoutSize().height > 2 {
                    Text(state?.hint ?? (control.opensQQChargeSchedule ? "点按打开预约设置" : control.supportsStateFollowing && control.followsVehicleState ? "跟随车况 · 点按切换" : control.basicAction != nil ? "点按确认操作" : "已保存参数 · 点按执行")).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                }
            }
        }.padding(control.layoutSize().width < 3 && !dynamicType.isAccessibilitySize ? 2 : appearance.padding).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: appearance.centered ? .center : .leading)
            .clipped()
            .background(state?.active == true ? themeAccent.opacity(0.13) : Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: appearance.cornerRadius))
            .overlay(RoundedRectangle(cornerRadius: appearance.cornerRadius).stroke(state?.active == true ? themeAccent.opacity(0.45) : Color.clear, lineWidth: 1))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue(state?.hint ?? "")
    }
}
