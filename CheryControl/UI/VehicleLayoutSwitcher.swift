import SwiftUI

/// Layout selection is per vehicle. Switching only changes presentation, never commands or DIY storage.
struct VehicleLayoutSwitcher<Classic: View, DIY: View>: View {
    @AppStorage private var selection: String
    private let classic: Classic
    private let diy: DIY
    init(car: Vehicle, @ViewBuilder classic: () -> Classic, @ViewBuilder diy: () -> DIY) {
        _selection = AppStorage(wrappedValue: "diy", "chery.homeControlLayout." + car.platform + "." + car.controlID)
        self.classic = classic(); self.diy = diy()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("首页布局", selection: $selection) {
                Text("经典控制").tag("classic")
                Text("旧版功能区").tag("diy")
            }.pickerStyle(.segmented).accessibilityLabel("切换首页布局")
            if selection == "classic" { classic } else { diy }
        }
    }
}
