import XCTest
@testable import PeekForgeKit

final class ThreeMFTests: XCTestCase {
    func testPaintDecoderLeafStates() {
        XCTAssertEqual(PaintDecoder.dominantState(""), 0)
        XCTAssertEqual(PaintDecoder.dominantState("4"), 1)
        XCTAssertEqual(PaintDecoder.dominantState("8"), 2)
        XCTAssertEqual(PaintDecoder.dominantState("0C"), 3)
        XCTAssertEqual(PaintDecoder.dominantState("2C"), 5)
    }

    func testPaintDecoderSplitTakesMajority() {
        // Read from the end: "3" = split into 4 children, then leaves 8,8,8,4 -> state 2 wins.
        XCTAssertEqual(PaintDecoder.dominantState("4888" + "3"), 2)
    }

    func testBambuPackageUsesFilamentColorsAndPaint() throws {
        let root = """
        <model xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02" xmlns:p="http://schemas.microsoft.com/3dmanufacturing/production/2015/06">
         <resources><object id="2" type="model"><components>
           <component p:path="/3D/Objects/object_1.model" objectid="1" transform="1 0 0 0 1 0 0 0 1 10 0 0"/>
         </components></object></resources>
         <build><item objectid="2"/></build></model>
        """
        let part = """
        <model xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02"><resources>
         <object id="1" type="model"><mesh><vertices>
           <vertex x="0" y="0" z="0"/><vertex x="1" y="0" z="0"/><vertex x="0" y="1" z="0"/>
         </vertices><triangles>
           <triangle v1="0" v2="1" v3="2"/>
           <triangle v1="0" v2="2" v3="1" paint_color="8"/>
         </triangles></mesh></object></resources></model>
        """
        let settings = ##"{"filament_colour": ["#FF0000", "#00FF00"]}"##
        let parts: [String: String] = [
            "3D/3dmodel.model": root,
            "3D/Objects/object_1.model": part,
            "Metadata/project_settings.config": settings,
        ]
        let mesh = try ThreeMFLoader.load { parts[$0].map { Data($0.utf8) } }

        XCTAssertEqual(mesh.positions.count, 6)
        XCTAssertEqual(mesh.positions[1], SIMD3<Float>(11, 0, 0), "component transform applied")
        XCTAssertEqual(mesh.colors[0], SIMD4<Float>(1, 0, 0, 1), "unpainted -> extruder 1")
        XCTAssertEqual(mesh.colors[3], SIMD4<Float>(0, 1, 0, 1), "painted state 2 -> extruder 2")
    }

    func testCoreMaterialColors() throws {
        let root = """
        <model><resources>
         <basematerials id="5"><base name="a" displaycolor="#0000FF"/><base name="b" displaycolor="#FFFF00"/></basematerials>
         <object id="1" pid="5" pindex="0"><mesh><vertices>
           <vertex x="0" y="0" z="0"/><vertex x="1" y="0" z="0"/><vertex x="0" y="1" z="0"/>
         </vertices><triangles><triangle v1="0" v2="1" v3="2"/><triangle v1="0" v2="2" v3="1" pid="5" p1="1"/></triangles></mesh></object>
        </resources><build><item objectid="1"/></build></model>
        """
        let mesh = try ThreeMFLoader.load { $0 == "3D/3dmodel.model" ? Data(root.utf8) : nil }
        XCTAssertEqual(mesh.colors[0], SIMD4<Float>(0, 0, 1, 1))
        XCTAssertEqual(mesh.colors[3], SIMD4<Float>(1, 1, 0, 1))
    }

    func testPrusaColorConfig() {
        let colors = SlicerInfo.prusaColors("; extruder_colour = \"#FF0000\";\"\"\n; filament_colour = #00FF00;#0000FF\n")
        XCTAssertEqual(colors, [SIMD4<Float>(1, 0, 0, 1), SIMD4<Float>(0, 0, 1, 1)])
    }
}

final class ThreeMFHardeningTests: XCTestCase {
    func testBadIndicesAndCyclesDoNotCrash() throws {
        let root = """
        <model><resources>
         <object id="1"><mesh><vertices>
           <vertex x="0" y="0" z="0"/><vertex x="1" y="0" z="0"/><vertex x="0" y="1" z="0"/>
         </vertices><triangles>
           <triangle v1="-1" v2="1" v3="2"/><triangle v1="0" v2="9" v3="2"/><triangle v1="0" v2="1" v3="2"/>
         </triangles></mesh></object>
         <object id="2"><components><component objectid="3"/><component objectid="1"/></components></object>
         <object id="3"><components><component objectid="2"/></components></object>
        </resources><build><item objectid="2"/></build></model>
        """
        let mesh = try ThreeMFLoader.load { $0 == "3D/3dmodel.model" ? Data(root.utf8) : nil }
        // Only the valid triangle survives; the 2->3->2 cycle is cut, so object 1 is emitted once.
        XCTAssertEqual(mesh.positions.count % 3, 0)
        XCTAssertEqual(mesh.positions.count, 3)
    }

    func testDeepPaintStringDoesNotOverflow() {
        XCTAssertEqual(PaintDecoder.dominantState(String(repeating: "1", count: 200_000)), 0)
    }
}
