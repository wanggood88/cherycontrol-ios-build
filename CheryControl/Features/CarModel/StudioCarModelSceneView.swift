import SwiftUI
import SceneKit

/// 主页「爱车」阶段的透明背景 3D 车模舞台：复用模型库同一套 GLB 场景与相机/布光，
/// 单指拖动可环绕观察、松手带惯性，并自动缓慢转台。
struct StudioCarModelSceneView: UIViewRepresentable {
    let scene: SCNScene
    let autoRotate: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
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
        }
        context.coordinator.setAutoRotate(autoRotate, in: scene)
    }

    final class Coordinator {
        private var autoRotate: Bool?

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
