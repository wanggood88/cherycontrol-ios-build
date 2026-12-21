import SwiftUI
import SceneKit

/// 主页「爱车」阶段的透明背景 3D 车模舞台：复用模型库同一套 GLB 场景与相机/布光，
/// 单指拖动可环绕观察、松手带惯性，并自动缓慢转台。
struct StudioCarModelSceneView: UIViewRepresentable {
    let scene: SCNScene
    let autoRotate: Bool
    var widthFill: CGFloat = 0.78
    var heightFill: CGFloat = 0.72

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SCNView {
        let view = StudioStageSCNView(frame: .zero)
        view.fitCoordinator = context.coordinator
        view.backgroundColor = .clear
        view.isOpaque = false
        view.allowsCameraControl = true
        view.defaultCameraController.interactionMode = .orbitTurntable
        view.defaultCameraController.inertiaEnabled = true
        view.autoenablesDefaultLighting = false
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 60
        view.isPlaying = true
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        if view.scene !== scene {
            view.scene = scene
            scene.background.contents = UIColor.clear
            if let camera = scene.rootNode.childNode(
                withName: CarModelSceneConfigurator.cameraNodeName,
                recursively: false
            ) {
                view.pointOfView = camera
                view.defaultCameraController.target = SCNVector3Zero
            }
            context.coordinator.lastFitKey = ""
        }
        context.coordinator.widthFill = widthFill
        context.coordinator.heightFill = heightFill
        context.coordinator.fitCameraIfNeeded(in: view)
        context.coordinator.setAutoRotate(autoRotate, in: scene)
    }

    final class Coordinator {
        private var autoRotate: Bool?
        var lastFitKey = ""
        var widthFill: CGFloat = 0.78
        var heightFill: CGFloat = 0.72

        /// 按视口宽高比与模型包围盒自动计算相机距离，让模型在舞台里占指定比例（横屏 78%/72%，竖屏放大到 90%/86%）。
        func fitCameraIfNeeded(in view: SCNView) {
            let size = view.bounds.size
            guard size.width > 1, size.height > 1,
                  let scene = view.scene,
                  let cameraNode = scene.rootNode.childNode(
                      withName: CarModelSceneConfigurator.cameraNodeName,
                      recursively: false
                  ),
                  let camera = cameraNode.camera,
                  let wrapper = scene.rootNode.childNode(
                      withName: CarModelSceneConfigurator.wrapperNodeName,
                      recursively: true
                  )
            else { return }

            let wf = Float(max(0.3, min(1.0, widthFill)))
            let hf = Float(max(0.3, min(1.0, heightFill)))
            let key = "\(ObjectIdentifier(scene).hashValue)-\(Int(size.width))x\(Int(size.height))-\(Int(wf * 100))-\(Int(hf * 100))"
            guard key != lastFitKey else { return }
            lastFitKey = key

            let box = wrapper.boundingBox
            let scale = wrapper.simdScale
            let width = Float(box.max.x - box.min.x) * scale.x
            let height = Float(box.max.y - box.min.y) * scale.y
            let depth = Float(box.max.z - box.min.z) * scale.z
            // 模型会自动绕 Y 轴旋转，水平方向按 XZ 外接圆直径估算最大投影宽度。
            let spinDiameter = sqrt(width * width + depth * depth)
            guard spinDiameter > 0.001 || height > 0.001 else { return }

            camera.projectionDirection = .vertical
            let fov = Float(camera.fieldOfView) * .pi / 180
            let tanHalf = max(tan(fov * 0.5), 0.01)
            let aspect = Float(size.width / size.height)
            let distanceForWidth = spinDiameter / (2 * tanHalf * max(aspect, 0.1) * wf)
            let distanceForHeight = height / (2 * tanHalf * hf)
            let distance = max(distanceForWidth, distanceForHeight, 0.6)
            // 略微俯视，保持与静态车图一致的舞台视角。
            cameraNode.position = SCNVector3(0, distance * 0.16, distance)
            cameraNode.look(at: SCNVector3Zero)
            view.pointOfView = cameraNode
            view.defaultCameraController.target = SCNVector3Zero
        }

        func setAutoRotate(_ enabled: Bool, in scene: SCNScene) {
            guard autoRotate != enabled else { return }
            autoRotate = enabled
            guard let wrapper = scene.rootNode.childNode(
                withName: CarModelSceneConfigurator.wrapperNodeName,
                recursively: true
            ) else { return }
            if enabled {
                if wrapper.action(forKey: "studio-auto-rotate") == nil {
                    let spin = SCNAction.repeatForever(
                        SCNAction.rotateBy(x: 0, y: CGFloat.pi * 2, z: 0, duration: 22)
                    )
                    wrapper.runAction(spin, forKey: "studio-auto-rotate")
                }
            } else {
                wrapper.removeAction(forKey: "studio-auto-rotate")
            }
        }
    }
}

/// 尺寸变化（首次布局 / 旋转屏幕 / 主题切换）时重新适配相机距离。
private final class StudioStageSCNView: SCNView {
    weak var fitCoordinator: StudioCarModelSceneView.Coordinator?

    override func layoutSubviews() {
        super.layoutSubviews()
        fitCoordinator?.fitCameraIfNeeded(in: self)
    }
}
