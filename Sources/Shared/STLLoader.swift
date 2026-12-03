import Foundation
import simd

/// Binary + ASCII STL. ModelIO silently returns an empty asset for ASCII STL.
enum STLLoader {
    static let color = SIMD4<Float>(0.62, 0.66, 0.72, 1)

    static func load(_ url: URL) throws -> ColoredMesh {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        var mesh = ColoredMesh()
        if isBinary(data) {
            let count = Int(data.loadLE(at: 80))
            mesh.positions.reserveCapacity(count * 3)
            for tri in 0..<count {
                let base = 84 + tri * 50 + 12
                for corner in 0..<3 {
                    let o = base + corner * 12
                    mesh.positions.append(SIMD3(data.loadFloat(at: o), data.loadFloat(at: o + 4), data.loadFloat(at: o + 8)))
                }
            }
        } else {
            for line in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline) {
                let parts = line.split(whereSeparator: \.isWhitespace)
                guard parts.count == 4, parts[0] == "vertex",
                      let x = Float(parts[1]), let y = Float(parts[2]), let z = Float(parts[3]) else { continue }
                mesh.positions.append(SIMD3(x, y, z))
            }
            mesh.positions.removeLast(mesh.positions.count % 3)
        }
        mesh.colors = Array(repeating: color, count: mesh.positions.count)
        return mesh
    }

    /// Binary when the header's triangle count fits the file (some exporters pad the end) and the
    /// start doesn't look like ASCII ("solid" + "facet"); ASCII headers can begin with "solid" too.
    private static func isBinary(_ data: Data) -> Bool {
        guard data.count >= 84 else { return false }
        let expected = 84 + Int(data.loadLE(at: 80)) * 50
        if expected == data.count { return true }
        guard expected < data.count else { return false }
        let head = String(decoding: data.prefix(1024), as: UTF8.self)
        return !(head.hasPrefix("solid") && head.contains("facet"))
    }
}

private extension Data {
    func loadLE(at offset: Int) -> UInt32 {
        withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self)) }
    }
    func loadFloat(at offset: Int) -> Float { Float(bitPattern: loadLE(at: offset)) }
}
