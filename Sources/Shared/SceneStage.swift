import AppKit
import SceneKit
import simd

/// Centers a loaded model, fixes Z-up formats, adds lights and a framing camera.
public struct SceneStage {
    let scene: SCNScene
    let camera: SCNNode
    let size: SIMD3<Float>
    let triangles: Int

    public init(scene: SCNScene, zUp: Bool) {
        let model = SCNNode()
        for child in scene.rootNode.childNodes {
            child.removeFromParentNode()
            model.addChildNode(child)
        }
        let (minB, maxB) = model.boundingBox
        let lo = SIMD3<Float>(Float(minB.x), Float(minB.y), Float(minB.z))
        let hi = SIMD3<Float>(Float(maxB.x), Float(maxB.y), Float(maxB.z))
        let center = (lo + hi) / 2
        model.pivot = SCNMatrix4MakeTranslation(CGFloat(center.x), CGFloat(center.y), CGFloat(center.z))
        if zUp { model.eulerAngles.x = -.pi / 2 }
        scene.rootNode.addChildNode(model)

        let radius = max(simd_length(hi - lo) / 2, 0.001)
        let cameraNode = SCNNode()
        let lens = SCNCamera()
        lens.fieldOfView = 35
        lens.zNear = Double(radius) * 0.01
        lens.zFar = Double(radius) * 100
        cameraNode.camera = lens
        cameraNode.simdPosition = simd_normalize(SIMD3<Float>(0.9, 1.0, 1.2)) * radius * 3.2
        cameraNode.simdLook(at: .zero)
        scene.rootNode.addChildNode(cameraNode)

        let headlight = SCNNode()
        headlight.light = SCNLight()
        headlight.light?.type = .directional
        headlight.light?.intensity = 550
        cameraNode.addChildNode(headlight)

        let key = SCNNode()
        key.light = SCNLight()
        key.light?.type = .directional
        key.light?.intensity = 250
        key.eulerAngles = SCNVector3(-CGFloat.pi / 3, CGFloat.pi / 5, 0)
        scene.rootNode.addChildNode(key)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 220
        scene.rootNode.addChildNode(ambient)

        var count = 0
        model.enumerateHierarchy { node, _ in
            count += node.geometry?.elements.reduce(0) { $0 + $1.primitiveCount } ?? 0
        }

        self.scene = scene
        self.camera = cameraNode
        self.size = hi - lo
        self.triangles = count
    }

    var summary: String {
        let dims = [size.x, size.y, size.z].map { String(format: "%.1f", $0) }.joined(separator: " × ")
        return "\(dims) · \(triangles.formatted()) triangles"
    }

    public func snapshot(size: CGSize) -> NSImage {
        let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        scene.background.contents = NSColor.clear
        renderer.scene = scene
        renderer.pointOfView = camera
        return renderer.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X)
    }
}
