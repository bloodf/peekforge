import Foundation
import simd
import ZIPFoundation

/// Unindexed triangle soup: 3 positions + 3 colors per triangle.
struct ColoredMesh {
    var positions: [SIMD3<Float>] = []
    var colors: [SIMD4<Float>] = []
}

enum ThreeMFError: LocalizedError {
    case missingModel
    var errorDescription: String? { "3MF package has no 3D model part." }
}

/// Loads core 3MF plus slicer extensions:
/// - core materials (`basematerials`, `colorgroup`, triangle `pid`/`p1`)
/// - production extension (`component p:path` into `3D/Objects/*.model`, Bambu/Orca)
/// - per-object/part/volume extruders and painted multi-material triangles from
///   Bambu Studio, OrcaSlicer and PrusaSlicer, colored with the project's filament colors.
enum ThreeMFLoader {
    static let defaultColor = SIMD4<Float>(0.72, 0.74, 0.78, 1)
    static let maxComponentDepth = 16
    /// Refuse to inflate a single part beyond this (zip-bomb guard).
    static let maxEntrySize: UInt64 = 2 << 30

    static func load(_ url: URL) throws -> ColoredMesh {
        let archive = try Archive(url: url, accessMode: .read)
        return try load(read: { path in Self.read(archive, path) })
    }

    /// Package-agnostic entry point (tests feed in-memory parts).
    static func load(read: (String) -> Data?) throws -> ColoredMesh {
        let rootPath = read("_rels/.rels").flatMap(RelsParser.modelPath) ?? "3D/3dmodel.model"
        guard let rootData = read(rootPath) else { throw ThreeMFError.missingModel }

        var files: [String: ModelFile] = [normalize(rootPath): ModelParser.parse(rootData)]
        let slicer = SlicerInfo.load(read: read)
        var mesh = ColoredMesh()

        func file(_ path: String) -> ModelFile? {
            let key = normalize(path)
            if let cached = files[key] { return cached }
            guard let data = read(key) else { return nil }
            let parsed = ModelParser.parse(data)
            files[key] = parsed
            return parsed
        }

        func emit(path: String, objectID: String, transform: simd_float4x4,
                  rootObject: String, partID: String?, extruder: Int?, visiting: Set<String> = []) {
            let key = normalize(path) + "#" + objectID
            // Malformed/hostile files: component cycles or absurd nesting.
            guard !visiting.contains(key), visiting.count < maxComponentDepth,
                  let model = file(path), let object = model.objects[objectID] else { return }

            var extruder = extruder
            if let partID, let partExtruder = slicer.partExtruder[rootObject]?[partID], partExtruder > 0 {
                extruder = partExtruder
            } else if partID == nil, let objectExtruder = slicer.objectExtruder[rootObject], objectExtruder > 0 {
                extruder = objectExtruder
            }

            if !object.triangles.isEmpty {
                let volumes = slicer.volumeExtruders[rootObject] ?? []
                let valid = object.vertices.indices
                for (index, tri) in object.triangles.enumerated()
                where valid.contains(tri.v1) && valid.contains(tri.v2) && valid.contains(tri.v3) {
                    let color = colorFor(tri, index: index, object: object, model: model,
                                         slicer: slicer, extruder: extruder, volumes: volumes)
                    for corner in 0..<3 {
                        let vertexIndex = corner == 0 ? tri.v1 : corner == 1 ? tri.v2 : tri.v3
                        let v = transform * SIMD4<Float>(object.vertices[vertexIndex], 1)
                        mesh.positions.append(SIMD3(v.x, v.y, v.z))
                        mesh.colors.append(color)
                    }
                }
            }

            for component in object.components {
                emit(path: component.path ?? path, objectID: component.objectID,
                     transform: transform * component.transform, rootObject: rootObject,
                     partID: partID ?? component.objectID, extruder: extruder,
                     visiting: visiting.union([key]))
            }
        }

        guard let root = file(rootPath) else { throw ThreeMFError.missingModel }
        let items = root.buildItems.isEmpty
            ? root.objects.keys.sorted().map { Reference(objectID: $0, path: nil, transform: matrix_identity_float4x4) }
            : root.buildItems
        for item in items {
            emit(path: item.path ?? rootPath, objectID: item.objectID, transform: item.transform,
                 rootObject: item.objectID, partID: nil, extruder: nil)
        }
        return mesh
    }

    private static func colorFor(_ tri: Triangle, index: Int, object: ObjectDef, model: ModelFile,
                                 slicer: SlicerInfo, extruder: Int?,
                                 volumes: [(range: ClosedRange<Int>, extruder: Int)]) -> SIMD4<Float> {
        if !slicer.filamentColors.isEmpty {
            var active = extruder ?? 1
            if let volume = volumes.first(where: { $0.range.contains(index) }), volume.extruder > 0 {
                active = volume.extruder
            }
            if let paint = tri.paint {
                let state = PaintDecoder.dominantState(paint)
                if state > 0 { active = state }
            }
            let colors = slicer.filamentColors
            return colors.indices.contains(active - 1) ? colors[active - 1] : colors[0]
        }
        let pid = tri.pid ?? object.pid
        let pindex = tri.p1 ?? object.pindex ?? 0
        if let pid, let group = model.materials[pid], group.indices.contains(pindex) {
            return group[pindex]
        }
        return defaultColor
    }

    // MARK: - Package helpers

    static func normalize(_ path: String) -> String {
        path.hasPrefix("/") ? String(path.dropFirst()) : path
    }

    private static func read(_ archive: Archive, _ path: String) -> Data? {
        let key = normalize(path)
        guard let entry = archive[key] ?? archive.first(where: { $0.path.lowercased() == key.lowercased() }) else {
            return nil
        }
        guard entry.uncompressedSize <= maxEntrySize else { return nil }
        var data = Data()
        do {
            _ = try archive.extract(entry, skipCRC32: true) { data.append($0) }
        } catch {
            return nil
        }
        return data
    }

    static func parseColor(_ string: String) -> SIMD4<Float>? {
        var hex = string.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"#")))
        if hex.count == 6 { hex += "FF" }
        guard hex.count == 8, let value = UInt32(hex, radix: 16) else { return nil }
        return SIMD4(Float((value >> 24) & 0xFF) / 255, Float((value >> 16) & 0xFF) / 255,
                     Float((value >> 8) & 0xFF) / 255, Float(value & 0xFF) / 255)
    }

    /// 3MF "m00 m01 m02 m10 m11 m12 m20 m21 m22 m30 m31 m32" (row-vector convention).
    static func parseTransform(_ string: String?) -> simd_float4x4 {
        guard let string else { return matrix_identity_float4x4 }
        let m = string.split(whereSeparator: \.isWhitespace).compactMap { Float($0) }
        guard m.count == 12 else { return matrix_identity_float4x4 }
        return simd_float4x4(columns: (SIMD4(m[0], m[1], m[2], 0), SIMD4(m[3], m[4], m[5], 0),
                                       SIMD4(m[6], m[7], m[8], 0), SIMD4(m[9], m[10], m[11], 1)))
    }
}

// MARK: - Model XML

struct Triangle {
    var v1: Int, v2: Int, v3: Int
    var pid: String?
    var p1: Int?
    var paint: String?
}

struct Reference {
    var objectID: String
    var path: String?
    var transform: simd_float4x4
}

struct ObjectDef {
    var pid: String?
    var pindex: Int?
    var vertices: [SIMD3<Float>] = []
    var triangles: [Triangle] = []
    var components: [Reference] = []
}

struct ModelFile {
    var objects: [String: ObjectDef] = [:]
    var materials: [String: [SIMD4<Float>]] = [:]
    var buildItems: [Reference] = []
}

private func localName(_ name: String) -> String {
    name.split(separator: ":").last.map(String.init) ?? name
}

private func attribute(_ attrs: [String: String], _ name: String) -> String? {
    attrs[name] ?? attrs.first { localName($0.key) == name }?.value
}

private final class ModelParser: NSObject, XMLParserDelegate {
    private var model = ModelFile()
    private var currentObjectID: String?
    private var currentObject = ObjectDef()
    private var currentGroupID: String?
    private var currentGroup: [SIMD4<Float>] = []

    static func parse(_ data: Data) -> ModelFile {
        let delegate = ModelParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.model
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attrs: [String: String] = [:]) {
        switch localName(elementName) {
        case "object":
            currentObjectID = attrs["id"]
            currentObject = ObjectDef(pid: attrs["pid"], pindex: attrs["pindex"].flatMap(Int.init))
        case "vertex":
            currentObject.vertices.append(SIMD3(Float(attrs["x"] ?? "") ?? 0,
                                                Float(attrs["y"] ?? "") ?? 0,
                                                Float(attrs["z"] ?? "") ?? 0))
        case "triangle":
            guard let v1 = attrs["v1"].flatMap(Int.init), let v2 = attrs["v2"].flatMap(Int.init),
                  let v3 = attrs["v3"].flatMap(Int.init) else { return }
            let paint = attrs["paint_color"] ?? attribute(attrs, "mmu_segmentation")
            currentObject.triangles.append(Triangle(v1: v1, v2: v2, v3: v3, pid: attrs["pid"],
                                                    p1: attrs["p1"].flatMap(Int.init),
                                                    paint: paint?.isEmpty == false ? paint : nil))
        case "component":
            guard let id = attrs["objectid"] else { return }
            currentObject.components.append(Reference(objectID: id, path: attribute(attrs, "path"),
                                                      transform: ThreeMFLoader.parseTransform(attrs["transform"])))
        case "item":
            guard let id = attrs["objectid"] else { return }
            model.buildItems.append(Reference(objectID: id, path: attribute(attrs, "path"),
                                              transform: ThreeMFLoader.parseTransform(attrs["transform"])))
        case "basematerials", "colorgroup":
            currentGroupID = attrs["id"]
            currentGroup = []
        case "base":
            currentGroup.append(attrs["displaycolor"].flatMap(ThreeMFLoader.parseColor) ?? ThreeMFLoader.defaultColor)
        case "color":
            currentGroup.append(attrs["color"].flatMap(ThreeMFLoader.parseColor) ?? ThreeMFLoader.defaultColor)
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        switch localName(elementName) {
        case "object":
            if let id = currentObjectID { model.objects[id] = currentObject }
            currentObjectID = nil
        case "basematerials", "colorgroup":
            if let id = currentGroupID { model.materials[id] = currentGroup }
            currentGroupID = nil
        default:
            break
        }
    }
}

private final class RelsParser: NSObject, XMLParserDelegate {
    private var target: String?

    static func modelPath(_ data: Data) -> String? {
        let delegate = RelsParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.target.map(ThreeMFLoader.normalize)
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attrs: [String: String] = [:]) {
        guard target == nil, localName(elementName) == "Relationship",
              attrs["Type"]?.hasSuffix("/3dmodel") == true else { return }
        target = attrs["Target"]
    }
}

// MARK: - Slicer metadata (Bambu Studio / OrcaSlicer / PrusaSlicer)

struct SlicerInfo {
    var filamentColors: [SIMD4<Float>] = []
    var objectExtruder: [String: Int] = [:]
    var partExtruder: [String: [String: Int]] = [:]
    var volumeExtruders: [String: [(range: ClosedRange<Int>, extruder: Int)]] = [:]

    static func load(read: (String) -> Data?) -> SlicerInfo {
        var info = SlicerInfo()
        if let data = read("Metadata/project_settings.config") {
            info.filamentColors = bambuColors(data)
        }
        if info.filamentColors.isEmpty, let data = read("Metadata/Slic3r_PE.config") {
            info.filamentColors = prusaColors(String(decoding: data, as: UTF8.self))
        }
        for path in ["Metadata/model_settings.config", "Metadata/Slic3r_PE_model.config"] {
            if let data = read(path) { SlicerConfigParser.parse(data, into: &info) }
        }
        return info
    }

    private static func bambuColors(_ data: Data) -> [SIMD4<Float>] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let colors = json["filament_colour"] as? [String] else { return [] }
        return colors.compactMap(ThreeMFLoader.parseColor)
    }

    /// Lines like `; extruder_colour = "#FF8000";""` and `; filament_colour = #FF8000;#FFFFFF`.
    static func prusaColors(_ text: String) -> [SIMD4<Float>] {
        func values(_ key: String) -> [String] {
            for line in text.split(whereSeparator: \.isNewline) {
                let parts = line.drop { $0 == ";" || $0 == " " }.split(separator: "=", maxSplits: 1)
                guard parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces) == key else { continue }
                return parts[1].split(separator: ";", omittingEmptySubsequences: false)
                    .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\" ")) }
            }
            return []
        }
        let extruder = values("extruder_colour")
        let filament = values("filament_colour")
        return (0..<max(extruder.count, filament.count)).compactMap { index in
            let preferred = extruder.indices.contains(index) ? extruder[index] : ""
            let fallback = filament.indices.contains(index) ? filament[index] : ""
            return ThreeMFLoader.parseColor(preferred.isEmpty ? fallback : preferred)
        }
    }
}

private final class SlicerConfigParser: NSObject, XMLParserDelegate {
    private var info: SlicerInfo
    private var object: String?
    private var part: String?
    private var volume: ClosedRange<Int>?

    private init(info: SlicerInfo) { self.info = info }

    static func parse(_ data: Data, into info: inout SlicerInfo) {
        let delegate = SlicerConfigParser(info: info)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        info = delegate.info
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attrs: [String: String] = [:]) {
        switch elementName {
        case "object":
            object = attrs["id"]
        case "part":
            part = attrs["id"]
        case "volume":
            if let first = attrs["firstid"].flatMap(Int.init), let last = attrs["lastid"].flatMap(Int.init), first <= last {
                volume = first...last
            }
        case "metadata":
            guard attrs["key"] == "extruder", let object,
                  let value = attrs["value"].flatMap(Int.init) else { return }
            if let volume {
                info.volumeExtruders[object, default: []].append((volume, value))
            } else if let part {
                info.partExtruder[object, default: [:]][part] = value
            } else {
                info.objectExtruder[object] = value
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        switch elementName {
        case "object": object = nil
        case "part": part = nil
        case "volume": volume = nil
        default: break
        }
    }
}
