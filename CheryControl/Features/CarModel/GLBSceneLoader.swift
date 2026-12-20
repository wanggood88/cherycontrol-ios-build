import Foundation
import SceneKit
import UIKit
import simd

enum GLBLoadError: LocalizedError {
    case invalidFile(String)
    case unsupported(String)

    var errorDescription: String? {
        switch self {
        case .invalidFile(let reason): return "模型文件无效：\(reason)"
        case .unsupported(let reason): return "暂不支持：\(reason)"
        }
    }
}

/// 轻量 glTF 2.0 二进制（GLB）加载器：GLB → SCNScene。
/// 支持：POSITION / NORMAL / TEXCOORD_0、三角形图元、uint8/16/32 索引、
/// baseColorFactor / baseColorTexture / metallic / roughness、doubleSided、alphaMode。
/// 忽略 Draco、meshopt、动画、蒙皮、相机、灯光。
enum GLBSceneLoader {
    static func loadScene(from url: URL) throws -> SCNScene {
        let data = try Data(contentsOf: url)
        return try loadScene(from: data)
    }

    static func loadScene(from data: Data) throws -> SCNScene {
        let parser = try GLBParser(data: data)
        return try parser.buildScene()
    }
}

// MARK: - Low-level readers

private func readU16(_ data: Data, _ offset: Int) -> UInt16 {
    let i = data.startIndex + offset
    return UInt16(data[i]) | (UInt16(data[i + 1]) << 8)
}

private func readU32(_ data: Data, _ offset: Int) -> UInt32 {
    let i = data.startIndex + offset
    return UInt32(data[i])
        | (UInt32(data[i + 1]) << 8)
        | (UInt32(data[i + 2]) << 16)
        | (UInt32(data[i + 3]) << 24)
}

private func readFloat(_ data: Data, _ offset: Int) -> Float {
    Float(bitPattern: readU32(data, offset))
}

// MARK: - glTF JSON model (subset)

private struct GLTFDocument: Decodable {
    let scene: Int?
    let scenes: [GLTFScene]?
    let nodes: [GLTFNode]?
    let meshes: [GLTFMesh]?
    let materials: [GLTFMaterial]?
    let accessors: [GLTFAccessor]?
    let bufferViews: [GLTFBufferView]?
    let textures: [GLTFTexture]?
    let images: [GLTFImage]?
    let extensionsRequired: [String]?
}

private struct GLTFScene: Decodable {
    let nodes: [Int]?
}

private struct GLTFNode: Decodable {
    let name: String?
    let children: [Int]?
    let mesh: Int?
    let matrix: [Double]?
    let translation: [Double]?
    let rotation: [Double]?
    let scale: [Double]?
}

private struct GLTFMesh: Decodable {
    let primitives: [GLTFPrimitive]
}

private struct GLTFPrimitive: Decodable {
    let attributes: [String: Int]
    let indices: Int?
    let material: Int?
    let mode: Int?
}

private struct GLTFAccessor: Decodable {
    let bufferView: Int?
    let byteOffset: Int?
    let componentType: Int
    let normalized: Bool?
    let count: Int
    let type: String
}

private struct GLTFBufferView: Decodable {
    let buffer: Int
    let byteOffset: Int?
    let byteLength: Int
    let byteStride: Int?
}

private struct GLTFTexture: Decodable {
    let source: Int?
    let sampler: Int?
}

private struct GLTFImage: Decodable {
    let uri: String?
    let mimeType: String?
    let bufferView: Int?
}

private struct GLTFMaterial: Decodable {
    let name: String?
    let doubleSided: Bool?
    let alphaMode: String?
    let alphaCutoff: Double?
    let pbrMetallicRoughness: PBR?

    struct PBR: Decodable {
        let baseColorFactor: [Double]?
        let baseColorTexture: GLTFTextureInfo?
        let metallicFactor: Double?
        let roughnessFactor: Double?
        let metallicRoughnessTexture: GLTFTextureInfo?
    }

    struct GLTFTextureInfo: Decodable {
        let index: Int
        let texCoord: Int?
    }
}

// MARK: - Parser / Scene builder

private struct GLBParser {
    let doc: GLTFDocument
    let bin: Data

    init(data: Data) throws {
        guard data.count >= 20,
              data[data.startIndex] == 0x67,
              data[data.startIndex + 1] == 0x6C,
              data[data.startIndex + 2] == 0x54,
              data[data.startIndex + 3] == 0x46 else {
            throw GLBLoadError.invalidFile("文件头不是 glTF")
        }
        let version = readU32(data, 4)
        guard version == 2 else { throw GLBLoadError.invalidFile("仅支持 glTF 2.0") }
        let declaredLength = Int(readU32(data, 8))
        guard declaredLength >= 20, declaredLength <= data.count else {
            throw GLBLoadError.invalidFile("文件长度不正确（可能下载不完整）")
        }

        var offset = 12
        var jsonChunk: Data?
        var binChunk = Data()
        while offset + 8 <= declaredLength {
            let chunkLength = Int(readU32(data, offset))
            let chunkType = readU32(data, offset + 4)
            let start = offset + 8
            let end = start + chunkLength
            guard chunkLength >= 0, end <= declaredLength else {
                throw GLBLoadError.invalidFile("分块长度越界")
            }
            let chunk = data.subdata(in: (data.startIndex + start)..<(data.startIndex + end))
            if chunkType == 0x4E4F534A {
                jsonChunk = chunk
            } else if chunkType == 0x004E4942 {
                binChunk = chunk
            }
            offset = end
        }
        guard let json = jsonChunk else { throw GLBLoadError.invalidFile("缺少 JSON 分块") }

        let document: GLTFDocument
        do {
            document = try JSONDecoder().decode(GLTFDocument.self, from: json)
        } catch {
            throw GLBLoadError.invalidFile("JSON 解析失败")
        }
        if let required = document.extensionsRequired, !required.isEmpty {
            let supported: Set<String> = [
                "KHR_materials_clearcoat", "KHR_materials_specular",
                "KHR_materials_ior", "KHR_texture_transform"
            ]
            let blocked = required.filter { !supported.contains($0) }
            if !blocked.isEmpty {
                throw GLBLoadError.unsupported("模型使用了压缩或未知扩展：" + blocked.joined(separator: "、"))
            }
        }
        self.doc = document
        self.bin = binChunk
    }

    // MARK: Accessor readers

    private func readFloats(accessor index: Int, components: Int) throws -> [Float] {
        guard let accessors = doc.accessors, index >= 0, index < accessors.count else {
            throw GLBLoadError.invalidFile("访问器索引错误")
        }
        let acc = accessors[index]
        guard acc.componentType == 5126 else {
            throw GLBLoadError.unsupported("顶点属性不是 32 位浮点格式")
        }
        guard let viewIndex = acc.bufferView,
              let views = doc.bufferViews, viewIndex >= 0, viewIndex < views.count else {
            throw GLBLoadError.unsupported("顶点数据未内嵌在 GLB 中")
        }
        let view = views[viewIndex]
        guard view.buffer == 0 else {
            throw GLBLoadError.unsupported("不支持的缓冲区编号")
        }
        let elementSize = components * 4
        let stride = view.byteStride ?? elementSize
        let start = (view.byteOffset ?? 0) + (acc.byteOffset ?? 0)
        guard acc.count > 0, start >= 0, stride >= elementSize,
              start + (acc.count - 1) * stride + elementSize <= bin.count else {
            throw GLBLoadError.invalidFile("顶点数据越界")
        }
        var result = [Float](repeating: 0, count: acc.count * components)
        for i in 0..<acc.count {
            let base = start + i * stride
            for c in 0..<components {
                result[i * components + c] = readFloat(bin, base + c * 4)
            }
        }
        return result
    }

    private func readIndices(accessor index: Int) throws -> [UInt32] {
        guard let accessors = doc.accessors, index >= 0, index < accessors.count else {
            throw GLBLoadError.invalidFile("索引访问器错误")
        }
        let acc = accessors[index]
        guard let viewIndex = acc.bufferView,
              let views = doc.bufferViews, viewIndex >= 0, viewIndex < views.count else {
            throw GLBLoadError.unsupported("索引数据未内嵌在 GLB 中")
        }
        let view = views[viewIndex]
        guard view.buffer == 0 else { throw GLBLoadError.unsupported("不支持的缓冲区编号") }
        let componentSize: Int
        switch acc.componentType {
        case 5121: componentSize = 1
        case 5123: componentSize = 2
        case 5125: componentSize = 4
        default: throw GLBLoadError.unsupported("索引格式不支持")
        }
        let stride = view.byteStride ?? componentSize
        let start = (view.byteOffset ?? 0) + (acc.byteOffset ?? 0)
        guard acc.count > 0, stride >= componentSize,
              start + (acc.count - 1) * stride + componentSize <= bin.count else {
            throw GLBLoadError.invalidFile("索引数据越界")
        }
        var result = [UInt32](repeating: 0, count: acc.count)
        for i in 0..<acc.count {
            let base = start + i * stride
            switch acc.componentType {
            case 5121: result[i] = UInt32(bin[bin.startIndex + base])
            case 5123: result[i] = UInt32(readU16(bin, base))
            default: result[i] = readU32(bin, base)
            }
        }
        return result
    }

    // MARK: Texture loading

    private func loadImage(textureIndex: Int, cache: inout [Int: UIImage]) -> UIImage? {
        if let cached = cache[textureIndex] { return cached }
        guard let textures = doc.textures, textureIndex >= 0, textureIndex < textures.count,
              let source = textures[textureIndex].source,
              let images = doc.images, source >= 0, source < images.count else {
            return nil
        }
        let image = images[source]
        var result: UIImage?
        if let viewIndex = image.bufferView,
           let views = doc.bufferViews, viewIndex >= 0, viewIndex < views.count {
            let view = views[viewIndex]
            let start = view.byteOffset ?? 0
            let length = view.byteLength
            if start >= 0, length > 0, start + length <= bin.count {
                let data = bin.subdata(in: (bin.startIndex + start)..<(bin.startIndex + start + length))
                result = UIImage(data: data)
            }
        } else if let uri = image.uri, uri.hasPrefix("data:"), let comma = uri.firstIndex(of: ",") {
            let payload = String(uri[uri.index(after: comma)...])
            if let data = Data(base64Encoded: payload) {
                result = UIImage(data: data)
            }
        }
        cache[textureIndex] = result
        return result
    }

    // MARK: Materials

    private func makeMaterial(_ index: Int, textures: inout [Int: UIImage]) throws -> SCNMaterial {
        let material = SCNMaterial()
        material.name = "default"
        material.lightingModel = .physicallyBased
        material.diffuse.contents = UIColor(white: 0.78, alpha: 1)
        material.metalness.contents = NSNumber(value: 0.05)
        material.roughness.contents = NSNumber(value: 0.65)

        guard let materials = doc.materials, index >= 0, index < materials.count else {
            return material
        }
        let source = materials[index]
        material.name = source.name ?? "material-\(index)"
        material.isDoubleSided = source.doubleSided ?? false

        if let pbr = source.pbrMetallicRoughness {
            if let factor = pbr.baseColorFactor, factor.count >= 3 {
                material.diffuse.contents = UIColor(
                    red: linearToSRGB(factor[0]),
                    green: linearToSRGB(factor[1]),
                    blue: linearToSRGB(factor[2]),
                    alpha: factor.count >= 4 ? CGFloat(max(0, min(1, factor[3]))) : 1
                )
            }
            if let textureInfo = pbr.baseColorTexture,
               let image = loadImage(textureIndex: textureInfo.index, textures: &textures) {
                material.diffuse.contents = image
            }
            let baseMetal = pbr.metallicFactor ?? 1.0
            let baseRough = pbr.roughnessFactor ?? 1.0
            if pbr.metallicRoughnessTexture != nil {
                // 本加载器不解码 ORM 贴图；用温和的近似值，避免 glTF 默认 metallic=1 让模型发黑。
                material.metalness.contents = NSNumber(value: min(max(baseMetal, 0), 0.12))
                material.roughness.contents = NSNumber(value: min(max(baseRough * 0.65, 0.45), 1))
            } else {
                material.metalness.contents = NSNumber(value: min(max(baseMetal, 0), 1))
                material.roughness.contents = NSNumber(value: min(max(baseRough, 0.05), 1))
            }
        }

        if let alphaMode = source.alphaMode {
            switch alphaMode {
            case "BLEND":
                material.transparencyMode = .aOne
                material.writesToDepthBuffer = false
            case "MASK":
                material.transparencyMode = .aOne
            default:
                break
            }
        }
        return material
    }

    // MARK: Geometry

    private func makeGeometry(
        _ primitive: GLTFPrimitive,
        world: SCNMatrix4,
        bounds: inout Bounds3,
        textures: inout [Int: UIImage]
    ) throws -> SCNGeometry? {
        if let mode = primitive.mode, mode != 4 { return nil }
        guard let positionIndex = primitive.attributes["POSITION"] else { return nil }
        let positions = try readFloats(accessor: positionIndex, components: 3)
        let vertexCount = positions.count / 3
        guard vertexCount > 0 else { return nil }
        for i in 0..<vertexCount {
            let point = SIMD3<Float>(positions[i * 3], positions[i * 3 + 1], positions[i * 3 + 2])
            bounds.expand(transformPoint(point, world))
        }

        var sources: [SCNGeometrySource] = []
        let positionData = positions.withUnsafeBufferPointer { Data(buffer: $0) }
        sources.append(SCNGeometrySource(
            data: positionData, semantic: .vertex, vectorCount: vertexCount,
            usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4,
            dataOffset: 0, dataStride: 12
        ))

        if let normalIndex = primitive.attributes["NORMAL"] {
            let normals = try readFloats(accessor: normalIndex, components: 3)
            if normals.count == positions.count {
                let normalData = normals.withUnsafeBufferPointer { Data(buffer: $0) }
                sources.append(SCNGeometrySource(
                    data: normalData, semantic: .normal, vectorCount: vertexCount,
                    usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4,
                    dataOffset: 0, dataStride: 12
                ))
            }
        }

        if let texcoordIndex = primitive.attributes["TEXCOORD_0"] {
            var uvs = try readFloats(accessor: texcoordIndex, components: 2)
            if uvs.count == vertexCount * 2 {
                // glTF 纹理坐标原点在左上角，SceneKit 在左下角：翻转 V。
                for i in stride(from: 1, to: uvs.count, by: 2) {
                    uvs[i] = 1.0 - uvs[i]
                }
                let uvData = uvs.withUnsafeBufferPointer { Data(buffer: $0) }
                sources.append(SCNGeometrySource(
                    data: uvData, semantic: .texcoord, vectorCount: vertexCount,
                    usesFloatComponents: true, componentsPerVector: 2, bytesPerComponent: 4,
                    dataOffset: 0, dataStride: 8
                ))
            }
        }

        let indices: [UInt32]
        if let indexAccessor = primitive.indices {
            indices = try readIndices(accessor: indexAccessor)
        } else {
            indices = (0..<vertexCount).map { UInt32($0) }
        }
        guard indices.count >= 3, indices.count % 3 == 0 else { return nil }
        let indexData = indices.withUnsafeBufferPointer { Data(buffer: $0) }
        let element = SCNGeometryElement(
            data: indexData, primitiveType: .triangles,
            primitiveCount: indices.count / 3, bytesPerIndex: 4
        )
        let geometry = SCNGeometry(sources: sources, elements: [element])
        if let materialIndex = primitive.material {
            geometry.materials = [try makeMaterial(materialIndex, textures: &textures)]
        } else {
            var fallback = SCNMaterial()
            fallback.lightingModel = .physicallyBased
            fallback.diffuse.contents = UIColor(white: 0.78, alpha: 1)
            geometry.materials = [fallback]
        }
        return geometry
    }

    // MARK: Nodes

    private func localTransform(_ node: GLTFNode) -> SCNMatrix4 {
        if let matrix = node.matrix, matrix.count == 16 {
            let f = matrix.map { Float($0) }
            // glTF 为列主序、列向量约定；SceneKit 的行向量矩阵正好是其转置存储，直接按顺序映射。
            return SCNMatrix4(
                m11: f[0], m12: f[1], m13: f[2], m14: f[3],
                m21: f[4], m22: f[5], m23: f[6], m24: f[7],
                m31: f[8], m32: f[9], m33: f[10], m34: f[11],
                m41: f[12], m42: f[13], m43: f[14], m44: f[15]
            )
        }
        let temp = SCNNode()
        if let translation = node.translation, translation.count == 3 {
            temp.simdPosition = SIMD3<Float>(Float(translation[0]), Float(translation[1]), Float(translation[2]))
        }
        if let rotation = node.rotation, rotation.count == 4 {
            temp.simdOrientation = simd_quatf(
                ix: Float(rotation[0]), iy: Float(rotation[1]),
                iz: Float(rotation[2]), r: Float(rotation[3])
            )
        }
        if let scale = node.scale, scale.count == 3 {
            temp.simdScale = SIMD3<Float>(Float(scale[0]), Float(scale[1]), Float(scale[2]))
        }
        return temp.transform
    }

    private func makeNode(
        _ index: Int,
        parentWorld: SCNMatrix4,
        bounds: inout Bounds3,
        textures: inout [Int: UIImage],
        depth: Int
    ) throws -> SCNNode {
        guard depth < 64,
              let nodes = doc.nodes, index >= 0, index < nodes.count else {
            throw GLBLoadError.invalidFile("节点层级错误")
        }
        let source = nodes[index]
        let node = SCNNode()
        node.name = source.name
        let local = localTransform(source)
        node.transform = local
        let world = SCNMatrix4Mult(parentWorld, local)

        if let meshIndex = source.mesh,
           let meshes = doc.meshes, meshIndex >= 0, meshIndex < meshes.count {
            for (primitiveIndex, primitive) in meshes[meshIndex].primitives.enumerated() {
                if let geometry = try makeGeometry(primitive, world: world, bounds: &bounds, textures: &textures) {
                    let child = SCNNode(geometry: geometry)
                    child.name = "\(source.name ?? "mesh\(meshIndex)")-primitive\(primitiveIndex)"
                    node.addChildNode(child)
                }
            }
        }
        if let children = source.children {
            for childIndex in children {
                node.addChildNode(try makeNode(
                    childIndex, parentWorld: world, bounds: &bounds, textures: &textures, depth: depth + 1
                ))
            }
        }
        return node
    }

    private func rootIndices() -> [Int] {
        if let scenes = doc.scenes, !scenes.isEmpty {
            let sceneIndex = doc.scene ?? 0
            if sceneIndex >= 0, sceneIndex < scenes.count, let nodes = scenes[sceneIndex].nodes {
                return nodes
            }
        }
        guard let nodes = doc.nodes else { return [] }
        var childIndices = Set<Int>()
        for node in nodes {
            for child in node.children ?? [] { childIndices.insert(child) }
        }
        return nodes.indices.filter { !childIndices.contains($0) }
    }

    // MARK: Scene assembly

    func buildScene() throws -> SCNScene {
        let scene = SCNScene()
        let content = SCNNode()
        content.name = "model-content"
        var bounds = Bounds3()
        var textures: [Int: UIImage] = [:]

        for index in rootIndices() {
            let node = try makeNode(
                index, parentWorld: SCNMatrix4Identity, bounds: &bounds, textures: &textures, depth: 0
            )
            content.addChildNode(node)
        }
        guard content.childNodes.count > 0, bounds.isValid else {
            throw GLBLoadError.invalidFile("模型中没有可显示的几何体")
        }

        // 归一化：缩放到最大边长为 1，并把包围盒中心移到原点，方便相机环绕。
        let center = (bounds.min + bounds.max) * 0.5
        let size = bounds.max - bounds.min
        let maxDimension = max(size.x, max(size.y, size.z))
        let scale: Float = maxDimension > 0.0001 ? 1.0 / maxDimension : 1.0

        let wrapper = SCNNode()
        wrapper.name = "model-wrapper"
        wrapper.simdScale = SIMD3<Float>(repeating: scale)
        content.simdPosition = SIMD3<Float>(-center.x, -center.y, -center.z)
        wrapper.addChildNode(content)
        scene.rootNode.addChildNode(wrapper)
        return scene
    }
}

// MARK: - Helpers

private struct Bounds3 {
    var min = SIMD3<Float>(repeating: Float.greatestFiniteMagnitude)
    var max = SIMD3<Float>(repeating: -Float.greatestFiniteMagnitude)
    var isValid = false

    mutating func expand(_ point: SIMD3<Float>) {
        min.x = Swift.min(min.x, point.x)
        min.y = Swift.min(min.y, point.y)
        min.z = Swift.min(min.z, point.z)
        max.x = Swift.max(max.x, point.x)
        max.y = Swift.max(max.y, point.y)
        max.z = Swift.max(max.z, point.z)
        isValid = true
    }
}

/// SceneKit 矩阵采用行向量约定（平移位于 m41/m42/m43）。
private func transformPoint(_ point: SIMD3<Float>, _ matrix: SCNMatrix4) -> SIMD3<Float> {
    let x = point.x * matrix.m11 + point.y * matrix.m21 + point.z * matrix.m31 + matrix.m41
    let y = point.x * matrix.m12 + point.y * matrix.m22 + point.z * matrix.m32 + matrix.m42
    let z = point.x * matrix.m13 + point.y * matrix.m23 + point.z * matrix.m33 + matrix.m43
    return SIMD3<Float>(x, y, z)
}

/// glTF 的 baseColorFactor 为线性空间数值，转成 UIColor 使用的 sRGB。
private func linearToSRGB(_ value: Double) -> CGFloat {
    let c = max(0, min(1, value))
    let converted = c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1.0 / 2.4) - 0.055
    return CGFloat(max(0, min(1, converted)))
}
