import Foundation

/// Decodes PrusaSlicer / Bambu Studio / OrcaSlicer per-triangle paint data
/// (`slic3rpe:mmu_segmentation`, `paint_color`). The value is a hex string holding a
/// serialized TriangleSelector subdivision tree: read nibbles from the END of the string.
/// Each node nibble: low 2 bits = split sides (0 = leaf). Leaf: high 2 bits = state,
/// and state 3 means "read next nibble, add 3". Split node: (sides + 1) children follow.
enum PaintDecoder {
    /// Dominant painted state of one triangle (0 = unpainted, N = extruder N).
    /// ponytail: colors whole source triangle by area-weighted majority instead of rebuilding
    /// the subdivided geometry; paint borders follow mesh triangles. Rebuild sub-triangles if
    /// coarse meshes with fine painting look blocky.
    static func dominantState(_ hex: String) -> Int {
        let nibbles: [Int] = hex.utf8.reversed().compactMap(Self.nibble)
        guard !nibbles.isEmpty else { return 0 }

        var weights: [Int: Double] = [:]
        var cursor = 0

        // Real slicer trees are shallow; cap depth so hostile strings can't blow the stack.
        func readNode(weight: Double, depth: Int) {
            guard cursor < nibbles.count, depth < 32 else { return }
            let code = nibbles[cursor]
            cursor += 1
            let splitSides = code & 0b11
            if splitSides == 0 {
                var state = code >> 2
                if state == 3 {
                    state = (cursor < nibbles.count ? nibbles[cursor] : 0) + 3
                    cursor += 1
                }
                weights[state, default: 0] += weight
                return
            }
            let children = splitSides + 1
            for _ in 0..<children {
                readNode(weight: weight / Double(children), depth: depth + 1)
            }
        }

        readNode(weight: 1, depth: 0)
        return weights.max { $0.value < $1.value }?.key ?? 0
    }

    private static func nibble(_ char: UInt8) -> Int? {
        switch char {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): return Int(char - UInt8(ascii: "0"))
        case UInt8(ascii: "a")...UInt8(ascii: "f"): return Int(char - UInt8(ascii: "a")) + 10
        case UInt8(ascii: "A")...UInt8(ascii: "F"): return Int(char - UInt8(ascii: "A")) + 10
        default: return nil
        }
    }
}
