import Foundation
import GLTFKit2
import ModelIO
import SceneKit
import SceneKit.ModelIO
import simd

enum ModelLoaderError: LocalizedError {
    case unsupported(String)
    case empty
    var errorDescription: String? {
        switch self {
        case .unsupported(let ext): "Unsupported model format: .\(ext)"
        case .empty: "The file contains no geometry."
        }
    }
}

/// Loads any supported 3D file into an SCNScene (blocking; call off the main thread).
public enum ModelLoader {
    static let markdownExtensions: Set<String> = ["md", "markdown", "mdown", "mkd", "mkdn", "mdx"]
    static let cadExtensions: Set<String> = ["step", "stp", "iges", "igs"]
    static let modelIOExtensions: Set<String> = ["obj", "ply", "usd", "usda", "usdc", "usdz", "abc"]
    static let modelExtensions: Set<String> = modelIOExtensions.union(cadExtensions).union(["stl", "3mf", "glb", "gltf"])
    /// Formats authored Z-up (3D printing / CAD); rotated to SceneKit's Y-up.
    public static let zUpExtensions: Set<String> = ["stl", "3mf", "step", "stp", "iges", "igs"]

    public static func load(_ url: URL) throws -> SCNScene {
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "stl":
            return scene(with: try MeshBuilder.geometry(from: STLLoader.load(url)))
        case "3mf":
            return scene(with: try MeshBuilder.geometry(from: ThreeMFLoader.load(url)))
        case _ where cadExtensions.contains(ext):
            return scene(with: MeshBuilder.geometry(from: try PFCADLoader.loadFile(atPath: url.path)))
        case "glb", "gltf":
            let asset = try GLTFAsset(url: url, options: [:])
            return SCNScene(gltfAsset: asset)
        case _ where modelIOExtensions.contains(ext):
            return try loadModelIO(url)
        default:
            throw ModelLoaderError.unsupported(ext)
        }
    }

    private static func loadModelIO(_ url: URL) throws -> SCNScene {
        let asset = MDLAsset(url: url)
        guard asset.count > 0 else { throw ModelLoaderError.empty }
        asset.loadTextures()
        for case let mesh as MDLMesh in asset.childObjects(of: MDLMesh.self)
        where mesh.vertexAttributeData(forAttributeNamed: MDLVertexAttributeNormal) == nil {
            mesh.addNormals(withAttributeNamed: MDLVertexAttributeNormal, creaseThreshold: 0.6)
        }
        let scene = SCNScene(mdlAsset: asset)
        scene.rootNode.enumerateHierarchy { node, _ in
            node.geometry?.materials.forEach(MeshBuilder.applyDefaultLook)
        }
        return scene
    }

    private static func scene(with geometry: SCNGeometry) -> SCNScene {
        let scene = SCNScene()
        scene.rootNode.addChildNode(SCNNode(geometry: geometry))
        return scene
    }
}

enum MeshBuilder {
    static func applyDefaultLook(_ material: SCNMaterial) {
        material.lightingModel = .blinn
        material.specular.contents = NSColor(white: 0.25, alpha: 1)
        material.shininess = 0.3
        material.isDoubleSided = true
    }

    /// Flat-shaded geometry from a triangle soup with per-vertex colors.
    static func geometry(from mesh: ColoredMesh) throws -> SCNGeometry {
        guard !mesh.positions.isEmpty else { throw ModelLoaderError.empty }
        var normals = [SIMD3<Float>](repeating: .zero, count: mesh.positions.count)
        for i in stride(from: 0, to: mesh.positions.count, by: 3) {
            let a = mesh.positions[i], b = mesh.positions[i + 1], c = mesh.positions[i + 2]
            let n = simd_normalize(simd_cross(b - a, c - a))
            let safe = n.x.isNaN ? SIMD3<Float>(0, 0, 1) : n
            normals[i] = safe; normals[i + 1] = safe; normals[i + 2] = safe
        }
        let packedPositions = mesh.positions.flatMap { [$0.x, $0.y, $0.z] }
        let packedNormals = normals.flatMap { [$0.x, $0.y, $0.z] }
        let packedColors = mesh.colors.flatMap { [$0.x, $0.y, $0.z, $0.w] }
        let indices = (0..<UInt32(mesh.positions.count)).map { $0 }
        return build(positions: Data(bytes: packedPositions, count: packedPositions.count * 4),
                     normals: Data(bytes: packedNormals, count: packedNormals.count * 4),
                     colors: Data(bytes: packedColors, count: packedColors.count * 4),
                     indices: Data(bytes: indices, count: indices.count * 4),
                     vertexCount: mesh.positions.count, triangleCount: mesh.positions.count / 3)
    }

    static func geometry(from cad: PFCADMesh) -> SCNGeometry {
        build(positions: cad.positions, normals: cad.normals, colors: cad.colors, indices: cad.indices,
              vertexCount: cad.vertexCount, triangleCount: cad.triangleCount)
    }

    private static func build(positions: Data, normals: Data, colors: Data, indices: Data,
                              vertexCount: Int, triangleCount: Int) -> SCNGeometry {
        func source(_ data: Data, _ semantic: SCNGeometrySource.Semantic, components: Int) -> SCNGeometrySource {
            SCNGeometrySource(data: data, semantic: semantic, vectorCount: vertexCount, usesFloatComponents: true,
                              componentsPerVector: components, bytesPerComponent: 4, dataOffset: 0,
                              dataStride: components * 4)
        }
        let element = SCNGeometryElement(data: indices, primitiveType: .triangles,
                                         primitiveCount: triangleCount, bytesPerIndex: 4)
        let geometry = SCNGeometry(sources: [source(positions, .vertex, components: 3),
                                             source(normals, .normal, components: 3),
                                             source(colors, .color, components: 4)],
                                   elements: [element])
        let material = SCNMaterial()
        material.diffuse.contents = NSColor.white
        applyDefaultLook(material)
        geometry.materials = [material]
        return geometry
    }
}
