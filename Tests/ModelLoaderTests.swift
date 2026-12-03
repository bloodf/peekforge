import XCTest
import SceneKit
@testable import PeekForgeKit

final class ModelLoaderTests: XCTestCase {
    /// One-triangle GLB built in memory, so the test needs no fixture files.
    private func makeGLB() throws -> URL {
        let floats: [Float] = [0, 0, 0, 1, 0, 0, 0, 1, 0]
        let bin = floats.withUnsafeBufferPointer { Data(buffer: $0) }
        let json = """
        {"asset":{"version":"2.0"},"scene":0,"scenes":[{"nodes":[0]}],"nodes":[{"mesh":0}],
        "meshes":[{"primitives":[{"attributes":{"POSITION":0}}]}],
        "accessors":[{"bufferView":0,"componentType":5126,"count":3,"type":"VEC3","min":[0,0,0],"max":[1,1,0]}],
        "bufferViews":[{"buffer":0,"byteLength":36}],"buffers":[{"byteLength":36}]}
        """
        var jsonData = Data(json.utf8)
        while jsonData.count % 4 != 0 { jsonData.append(0x20) }
        func u32(_ v: Int) -> Data { withUnsafeBytes(of: UInt32(v).littleEndian) { Data($0) } }
        var glb = Data("glTF".utf8) + u32(2) + u32(12 + 8 + jsonData.count + 8 + bin.count)
        glb += u32(jsonData.count) + Data("JSON".utf8) + jsonData
        glb += u32(bin.count) + Data("BIN\0".utf8) + bin
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tri-\(UUID()).glb")
        try glb.write(to: url)
        return url
    }

    func testLoadsGLB() throws {
        let scene = try ModelLoader.load(try makeGLB())
        let stage = SceneStage(scene: scene, zUp: false)
        XCTAssertEqual(stage.triangles, 1)
    }

    func testLoadsASCIISTL() throws {
        let stl = "solid t\nfacet normal 0 0 1\nouter loop\nvertex 0 0 0\nvertex 10 0 0\nvertex 0 20 0\nendloop\nendfacet\nendsolid t\n"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tri-\(UUID()).stl")
        try Data(stl.utf8).write(to: url)
        let stage = SceneStage(scene: try ModelLoader.load(url), zUp: true)
        XCTAssertEqual(stage.triangles, 1)
        XCTAssertEqual(stage.size.x, 10, accuracy: 0.01)
        XCTAssertEqual(stage.size.y, 20, accuracy: 0.01)
    }
}
