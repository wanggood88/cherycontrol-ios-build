import Combine
import Foundation

/// 内置 3D 模型目录（离线打包在 App 内）。
/// 目前为先行融合的工程机械模型：挖掘机、塔吊。
/// 后续可在此扩展为「内置 + 云端下载包」的混合目录。
struct BundledCarModel: Identifiable, Equatable {
    let id: String
    let title: String
    let subtitle: String
    let detail: String
    let iconName: String
    let resourceName: String
    let resourceExtension: String
    let attribution: String

    /// 在 App Bundle 中定位模型文件（兼容扁平化与保留子目录两种打包方式）。
    var resourceURL: URL? {
        let bundle = Bundle.main
        let fileName = resourceExtension.isEmpty ? resourceName : "\(resourceName).\(resourceExtension)"
        if let url = bundle.url(forResource: resourceName, withExtension: resourceExtension) { return url }
        for subdirectory in ["Resources", "Features/CarModel/Resources", "CarModel/Resources"] {
            if let url = bundle.url(forResource: resourceName, withExtension: resourceExtension, subdirectory: subdirectory) {
                return url
            }
        }
        if let urls = bundle.urls(forResourcesWithExtension: resourceExtension, subdirectory: nil),
           let url = urls.first(where: { $0.lastPathComponent == fileName }) {
            return url
        }
        if let urls = bundle.urls(forResourcesWithExtension: resourceExtension, subdirectory: "Resources"),
           let url = urls.first(where: { $0.lastPathComponent == fileName }) {
            return url
        }
        if let enumerator = FileManager.default.enumerator(at: bundle.bundleURL, includingPropertiesForKeys: nil) {
            for case let url as URL in enumerator where url.lastPathComponent == fileName {
                return url
            }
        }
        return nil
    }
}

enum CarModelCatalog {
    /// 挖掘机：Grab3D「Excavator (Light)」，CC0 1.0 公有领域。
    /// 来源：https://grab3d.com/models/vehicles/excavator
    static let excavator = BundledCarModel(
        id: "excavator",
        title: "挖掘机",
        subtitle: "履带式 · 2.1 万面",
        detail: "履带式挖掘机 · 约 20,891 个三角面 · 含 4 张内嵌贴图 · 离线内置",
        iconName: "hammer.fill",
        resourceName: "CarModelExcavator",
        resourceExtension: "glb",
        attribution: "模型：Excavator（Light）· 作者 Grab3D · 许可 CC0 1.0（公有领域，无需署名）· 来源 grab3d.com/models/vehicles/excavator · 展示时按包围盒自动缩放与居中"
    )

    /// 塔吊：Kieran Farr「Building construction crane」，CC BY 3.0。
    /// 来源：https://poly.pizza/m/cm5teXZ5Ctr
    static let towerCrane = BundledCarModel(
        id: "tower-crane",
        title: "塔吊",
        subtitle: "塔式起重机 · 3,092 面",
        detail: "建筑塔式起重机 · 3,092 个三角面 · 纯材质色 · 离线内置",
        iconName: "building.2.fill",
        resourceName: "CarModelTowerCrane",
        resourceExtension: "glb",
        attribution: "模型：Building construction crane · 作者 Kieran Farr · 许可 CC BY 3.0（https://creativecommons.org/licenses/by/3.0/）· 来源 poly.pizza/m/cm5teXZ5Ctr，经 Poly Pizza 分发；展示时按包围盒自动缩放与居中"
    )

    static let models: [BundledCarModel] = [excavator, towerCrane]
}

/// 按车辆（VIN / 默认）记住用户在模型库里选过的模型，下次打开直接使用。
/// 存的 key 与画廊 Selection.key 一致："bundled:<id>" / "cloud:<id>"。
final class CarModelSelectionStore: ObservableObject {
    static let shared = CarModelSelectionStore()

    private let defaultsKey = "chery.carModelSelection.v1"
    private let defaults = UserDefaults.standard
    @Published private var cache: [String: String]

    private init() {
        cache = (defaults.dictionary(forKey: defaultsKey) as? [String: String]) ?? [:]
    }

    func selectionKey(vehicleKey: String) -> String? {
        cache[vehicleKey]
    }

    func save(key: String, vehicleKey: String) {
        var next = cache
        next[vehicleKey] = key
        cache = next
        defaults.set(next, forKey: defaultsKey)
    }

    func clear(vehicleKey: String) {
        var next = cache
        next.removeValue(forKey: vehicleKey)
        cache = next
        defaults.set(next, forKey: defaultsKey)
    }
}
