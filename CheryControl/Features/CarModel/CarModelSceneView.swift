import SwiftUI
import SceneKit

/// 为加载好的模型场景添加相机、三点灯光与背景色。
enum CarModelSceneConfigurator {
    static let cameraNodeName = "stage-camera"
    static let wrapperNodeName = "model-wrapper"
    static let defaultCameraPosition = SCNVector3(0, 0.34, 2.35)

    static func background(isDark: Bool) -> UIColor {
        isDark
            ? UIColor(red: 0.094, green: 0.106, blue: 0.125, alpha: 1)
            : UIColor(red: 0.945, green: 0.957, blue: 0.976, alpha: 1)
    }

    @MainActor
    static func decorate(scene: SCNScene, isDark: Bool) {
        let background = background(isDark: isDark)
        scene.background.contents = background

        // 相机（轨道转台模式由 SCNView.defaultCameraController 驱动）
        let cameraNode = SCNNode()
        cameraNode.name = cameraNodeName
        let camera = SCNCamera()
        camera.fieldOfView = 40
        camera.zNear = 0.01
        camera.zFar = 50
        camera.wantsHDR = false
        cameraNode.camera = camera
        cameraNode.position = defaultCameraPosition
        cameraNode.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(cameraNode)

        // 三点布光 + 环境光
        addLight(to: scene, name: "stage-ambient", type: .ambient, intensity: 420,
                 color: UIColor.white, euler: SCNVector3Zero)
        addLight(to: scene, name: "stage-key", type: .directional, intensity: 1000,
                 color: UIColor.white, euler: SCNVector3(-0.95, 0.75, 0))
        addLight(to: scene, name: "stage-fill", type: .directional, intensity: 420,
                 color: UIColor(red: 0.78, green: 0.86, blue: 1.0, alpha: 1),
                 euler: SCNVector3(0.35, -2.4, 0))
        addLight(to: scene, name: "stage-rim", type: .directional, intensity: 360,
                 color: UIColor.white, euler: SCNVector3(0.15, 2.7, 0))
    }

    private static func addLight(
        to scene: SCNScene, name: String, type: SCNLight.LightType,
        intensity: CGFloat, color: UIColor, euler: SCNVector3
    ) {
        let node = SCNNode()
        node.name = name
        let light = SCNLight()
        light.type = type
        light.intensity = intensity
        light.color = color
        node.light = light
        node.eulerAngles = euler
        scene.rootNode.addChildNode(node)
    }
}

/// SwiftUI 包装的 SceneKit 舞台：拖动旋转、双指缩放、双击复位（系统相机控制），
/// 并可通过参数切换自动旋转与重置视角。
struct CarModelSceneView: UIViewRepresentable {
    let scene: SCNScene?
    let isDark: Bool
    let autoRotate: Bool
    let resetToken: Int

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.allowsCameraControl = true
        view.defaultCameraController.interactionMode = .orbitTurntable
        view.defaultCameraController.inertiaEnabled = true
        view.autoenablesDefaultLighting = false
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 60
        view.isPlaying = true
        view.backgroundColor = CarModelSceneConfigurator.background(isDark: isDark)
        view.isAccessibilityElement = true
        view.accessibilityLabel = "3D 模型预览，可拖动旋转、双指缩放"
        context.coordinator.lastResetToken = resetToken
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        let coordinator = context.coordinator
        view.backgroundColor = CarModelSceneConfigurator.background(isDark: isDark)

        if view.scene !== scene {
            view.scene = scene
            if let scene {
                scene.background.contents = CarModelSceneConfigurator.background(isDark: isDark)
                if let camera = scene.rootNode.childNode(withName: CarModelSceneConfigurator.cameraNodeName, recursively: false) {
                    view.pointOfView = camera
                    view.defaultCameraController.target = SCNVector3Zero
                }
            }
            coordinator.applyAutoRotate(autoRotate, to: view)
        }
        coordinator.setAutoRotate(autoRotate, in: view)
        if resetToken != coordinator.lastResetToken {
            coordinator.lastResetToken = resetToken
            coordinator.resetCamera(in: view)
        }
    }

    final class Coordinator {
        var lastResetToken = 0
        private var autoRotate = true

        func setAutoRotate(_ enabled: Bool, in view: SCNView) {
            guard autoRotate != enabled else { return }
            autoRotate = enabled
            applyAutoRotate(enabled, to: view)
        }

        func applyAutoRotate(_ enabled: Bool, to view: SCNView) {
            guard let wrapper = view.scene?.rootNode.childNode(withName: CarModelSceneConfigurator.wrapperNodeName, recursively: true) else {
                return
            }
            if enabled {
                if wrapper.action(forKey: "auto-rotate") == nil {
                    let spin = SCNAction.repeatForever(SCNAction.rotateBy(x: 0, y: CGFloat.pi * 2, z: 0, duration: 16))
                    wrapper.runAction(spin, forKey: "auto-rotate")
                }
            } else {
                wrapper.removeAction(forKey: "auto-rotate")
            }
        }

        func resetCamera(in view: SCNView) {
            guard let camera = view.scene?.rootNode.childNode(withName: CarModelSceneConfigurator.cameraNodeName, recursively: false) else {
                return
            }
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.25
            camera.position = CarModelSceneConfigurator.defaultCameraPosition
            camera.look(at: SCNVector3Zero)
            SCNTransaction.commit()
            view.pointOfView = camera
            view.defaultCameraController.target = SCNVector3Zero
        }
    }
}
