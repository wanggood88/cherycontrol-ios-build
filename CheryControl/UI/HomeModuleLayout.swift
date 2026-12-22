import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// 首页座舱可拖动排序的模块。
enum HomeModule: String, CaseIterable, Identifiable {
    case control
    case tyres
    case safety

    var id: String { rawValue }

    var title: String {
        switch self {
        case .control: return "车辆控制"
        case .tyres: return "TPMS 胎压监测"
        case .safety: return "车辆安全"
        }
    }
}

/// 模块顺序持久化：默认「车辆控制」紧跟 3D 车模，其后依次为胎压、车辆安全。
enum HomeModuleOrderStore {
    static let key = "chery.homeModules.v1"
    static let defaultOrder: [HomeModule] = [.control, .tyres, .safety]

    static func load(from defaults: UserDefaults = .standard) -> [HomeModule] {
        guard let raw = defaults.string(forKey: key), !raw.isEmpty else { return defaultOrder }
        let saved = raw.split(separator: ",").compactMap { HomeModule(rawValue: String($0)) }
        var result: [HomeModule] = []
        for item in saved where !result.contains(item) { result.append(item) }
        for item in defaultOrder where !result.contains(item) { result.append(item) }
        return result.isEmpty ? defaultOrder : result
    }

    static func save(_ order: [HomeModule], to defaults: UserDefaults = .standard) {
        defaults.set(order.map(\.rawValue).joined(separator: ","), forKey: key)
    }
}

/// 长按模块拖动到另一模块位置时实时交换顺序。
struct HomeModuleDropDelegate: DropDelegate {
    let item: HomeModule
    @Binding var order: [HomeModule]
    @Binding var dragging: HomeModule?

    func validateDrop(info: DropInfo) -> Bool {
        dragging != nil && dragging != item
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func dropEntered(info: DropInfo) {
        guard let dragging, dragging != item,
              let from = order.firstIndex(of: dragging),
              let to = order.firstIndex(of: item) else { return }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
            order.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }
}

/// 拖到模块间隙或末尾时结束拖动并清理状态。
struct HomeModuleEndDropDelegate: DropDelegate {
    @Binding var dragging: HomeModule?

    func validateDrop(info: DropInfo) -> Bool {
        dragging != nil
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }
}
