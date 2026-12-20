import Combine
import Foundation
import SceneKit
import UIKit

/// 云端模型包 manifest（与《3D 车模开源实现方案》的数据契约一致）。
struct ModelPackManifest: Codable, Equatable {
    struct Fit: Codable, Equatable {
        let lengthMeters: Double?
        let rotationY: Double?
    }

    struct Paint: Codable, Equatable {
        struct Preset: Codable, Equatable, Identifiable {
            let id: String
            let name: String?
            let hex: String?
        }

        let materials: [String]?
        let presets: [Preset]?
    }

    struct License: Codable, Equatable {
        let name: String?
        let author: String?
        let url: String?
        let redistributable: Bool?
    }

    let schemaVersion: Int?
    let id: String?
    let name: String?
    let version: Int?
    let vehicleHints: [String]?
    let model: String?
    let thumbnail: String?
    let fit: Fit?
    let paint: Paint?
    let license: License?
}

/// 车漆调色板：从 manifest 的 paint.materials + paint.presets 生成。
struct CarPaintPalette: Equatable {
    struct Swatch: Identifiable, Equatable {
        let id: String
        let name: String
        let hex: String?
        let isOriginal: Bool
    }

    let packID: String
    let materials: [String]
    let swatches: [Swatch]

    init?(manifest: ModelPackManifest, packID: String) {
        guard let paint = manifest.paint else { return nil }
        let materials = (paint.materials ?? []).filter { !$0.isEmpty }
        guard !materials.isEmpty else { return nil }

        var swatches: [Swatch] = []
        var hasOriginal = false
        for preset in paint.presets ?? [] {
            let normalizedHex = preset.hex.flatMap { ThemeRGB(hex: $0) != nil ? $0 : nil }
            let isOriginal = preset.id.lowercased() == "original"
            if isOriginal { hasOriginal = true }
            swatches.append(Swatch(
                id: preset.id,
                name: preset.name?.isEmpty == false ? preset.name! : preset.id,
                hex: normalizedHex,
                isOriginal: isOriginal
            ))
        }
        if !hasOriginal {
            swatches.insert(Swatch(id: "original", name: "原色", hex: nil, isOriginal: true), at: 0)
        }
        guard !swatches.isEmpty else { return nil }

        self.packID = packID
        self.materials = materials
        self.swatches = swatches
    }

    var defaultSwatch: Swatch {
        swatches.first(where: { $0.isOriginal }) ?? swatches[0]
    }

    func swatch(id: String) -> Swatch? {
        swatches.first { $0.id == id }
    }
}

/// 按车辆（VIN / 默认）记住每个模型包选过的车漆。
final class CarPaintPreferenceStore: ObservableObject {
    static let shared = CarPaintPreferenceStore()

    private let defaultsKey = "chery.carModelPaintSelection.v1"
    private let defaults = UserDefaults.standard
    @Published private var cache: [String: String]

    private init() {
        cache = (defaults.dictionary(forKey: defaultsKey) as? [String: String]) ?? [:]
    }

    private func compositeKey(packID: String, vehicleKey: String) -> String {
        vehicleKey + "|" + packID
    }

    func swatchID(packID: String, vehicleKey: String) -> String? {
        cache[compositeKey(packID: packID, vehicleKey: vehicleKey)]
    }

    func save(swatchID: String, packID: String, vehicleKey: String) {
        var next = cache
        next[compositeKey(packID: packID, vehicleKey: vehicleKey)] = swatchID
        cache = next
        defaults.set(next, forKey: defaultsKey)
    }
}

/// 把车漆颜色应用到 SceneKit 场景里 manifest 指定的车身材质上；原色可恢复。
final class CarPaintApplier {
    private let materials: [SCNMaterial]
    private var originalColors: [ObjectIdentifier: UIColor] = [:]

    init?(scene: SCNScene, materialNames: [String]) {
        let names = Set(materialNames.map { $0.lowercased() })
        guard !names.isEmpty else { return nil }
        var found: [SCNMaterial] = []
        var seen = Set<ObjectIdentifier>()
        scene.rootNode.enumerateChildNodes { node, _ in
            guard let geometry = node.geometry else { return }
            for material in geometry.materials {
                guard let name = material.name?.lowercased(), names.contains(name) else { continue }
                let key = ObjectIdentifier(material)
                if seen.insert(key).inserted {
                    found.append(material)
                }
            }
        }
        guard !found.isEmpty else { return nil }
        materials = found
        for material in found {
            if let color = material.diffuse.contents as? UIColor {
                originalColors[ObjectIdentifier(material)] = color
            }
        }
    }

    /// hex 为 nil 时恢复模型原始材质色。
    func apply(hex: String?) {
        let color = hex.flatMap { UIColor(carPaintHex: $0) }
        for material in materials {
            if let color {
                material.diffuse.contents = color
            } else if let original = originalColors[ObjectIdentifier(material)] {
                material.diffuse.contents = original
            }
        }
    }
}

extension UIColor {
    /// 解析 manifest 里的 "#RRGGBB" / "RRGGBB" 车漆颜色（sRGB）。
    convenience init?(carPaintHex hex: String) {
        guard let rgb = ThemeRGB(hex: hex) else { return nil }
        self.init(red: CGFloat(rgb.red), green: CGFloat(rgb.green), blue: CGFloat(rgb.blue), alpha: 1)
    }
}
