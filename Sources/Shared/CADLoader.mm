#import "CADLoader.h"

#include <BRepBndLib.hxx>
#include <BRepMesh_IncrementalMesh.hxx>
#include <Bnd_Box.hxx>
#include <IGESCAFControl_Reader.hxx>
#include <RWMesh_FaceIterator.hxx>
#include <STEPCAFControl_Reader.hxx>
#include <Standard_Failure.hxx>
#include <TDF_LabelSequence.hxx>
#include <TDocStd_Document.hxx>
#include <XCAFApp_Application.hxx>
#include <XCAFDoc_DocumentTool.hxx>
#include <XCAFDoc_ShapeTool.hxx>
#include <XCAFPrs_DocumentExplorer.hxx>

#include <algorithm>
#include <mutex>
#include <cmath>
#include <vector>

static NSString *const PFCADErrorDomain = @"PeekForge.CAD";

@interface PFCADMesh ()
- (instancetype)initWithPositions:(std::vector<float> &)p normals:(std::vector<float> &)n colors:(std::vector<float> &)c indices:(std::vector<uint32_t> &)i;
@end

@implementation PFCADMesh
- (instancetype)initWithPositions:(std::vector<float> &)p normals:(std::vector<float> &)n colors:(std::vector<float> &)c indices:(std::vector<uint32_t> &)i {
    if ((self = [super init])) {
        _positions = [NSData dataWithBytes:p.data() length:p.size() * sizeof(float)];
        _normals = [NSData dataWithBytes:n.data() length:n.size() * sizeof(float)];
        _colors = [NSData dataWithBytes:c.data() length:c.size() * sizeof(float)];
        _indices = [NSData dataWithBytes:i.data() length:i.size() * sizeof(uint32_t)];
        _vertexCount = (NSInteger)(p.size() / 3);
        _triangleCount = (NSInteger)(i.size() / 3);
    }
    return self;
}
@end

static NSError *PFError(NSString *message) {
    return [NSError errorWithDomain:PFCADErrorDomain code:1 userInfo:@{NSLocalizedDescriptionKey: message}];
}

static bool PFReadDocument(NSString *path, const Handle(TDocStd_Document) &doc) {
    NSString *ext = path.pathExtension.lowercaseString;
    const char *file = path.fileSystemRepresentation;
    if ([ext isEqualToString:@"iges"] || [ext isEqualToString:@"igs"]) {
        IGESCAFControl_Reader reader;
        reader.SetColorMode(true);
        return reader.ReadFile(file) == IFSelect_RetDone && reader.Transfer(doc);
    }
    STEPCAFControl_Reader reader;
    reader.SetColorMode(true);
    return reader.ReadFile(file) == IFSelect_RetDone && reader.Transfer(doc);
}

static void PFTriangulate(const Handle(TDocStd_Document) &doc) {
    Handle(XCAFDoc_ShapeTool) shapeTool = XCAFDoc_DocumentTool::ShapeTool(doc->Main());
    TDF_LabelSequence roots;
    shapeTool->GetFreeShapes(roots);
    for (Standard_Integer i = 1; i <= roots.Length(); ++i) {
        TopoDS_Shape shape = XCAFDoc_ShapeTool::GetShape(roots.Value(i));
        Bnd_Box box;
        BRepBndLib::Add(shape, box);
        if (box.IsVoid()) continue;
        // ponytail: fixed 0.15% chordal deflection; expose a quality setting if huge assemblies get slow
        const double deflection = std::max(std::sqrt(box.SquareExtent()) * 0.0015, 1e-3);
        BRepMesh_IncrementalMesh(shape, deflection, false, 0.35, true);
    }
}

@implementation PFCADLoader

+ (nullable PFCADMesh *)loadFileAtPath:(NSString *)path error:(NSError **)error {
    // XCAFApp_Application is a process-wide singleton without internal locking;
    // thumbnails can be requested concurrently.
    static std::mutex lock;
    std::lock_guard<std::mutex> guard(lock);
    Handle(XCAFApp_Application) app = XCAFApp_Application::GetApplication();
    Handle(TDocStd_Document) doc;
    struct Closer {
        Handle(XCAFApp_Application) &app; Handle(TDocStd_Document) &doc;
        ~Closer() { if (!doc.IsNull() && doc->IsOpened()) { try { app->Close(doc); } catch (...) {} } }
    } closer{app, doc};
    try {
        app->NewDocument("BinXCAF", doc);
        if (!PFReadDocument(path, doc)) {
            if (error) *error = PFError(@"OpenCascade could not read this file.");
            return nil;
        }
        PFTriangulate(doc);

        std::vector<float> positions, normals, colors;
        std::vector<uint32_t> indices;
        const Quantity_ColorRGBA fallback(Quantity_Color(0.72, 0.74, 0.78, Quantity_TOC_sRGB), 1.0f);

        for (XCAFPrs_DocumentExplorer exp(doc, XCAFPrs_DocumentExplorerFlags_OnlyLeafNodes); exp.More(); exp.Next()) {
            const XCAFPrs_DocumentNode &node = exp.Current();
            for (RWMesh_FaceIterator face(node.RefLabel, node.Location, true, node.Style); face.More(); face.Next()) {
                if (face.IsEmptyMesh()) continue;
                const Quantity_ColorRGBA rgba = face.HasFaceColor() ? face.FaceColor() : fallback;
                Standard_Real r, g, b;
                rgba.GetRGB().Values(r, g, b, Quantity_TOC_sRGB);
                const uint32_t base = (uint32_t)(positions.size() / 3);
                for (Standard_Integer n = face.NodeLower(); n <= face.NodeUpper(); ++n) {
                    const gp_Pnt p = face.NodeTransformed(n);
                    const gp_Dir d = face.NormalTransformed(n);
                    positions.insert(positions.end(), {(float)p.X(), (float)p.Y(), (float)p.Z()});
                    normals.insert(normals.end(), {(float)d.X(), (float)d.Y(), (float)d.Z()});
                    colors.insert(colors.end(), {(float)r, (float)g, (float)b, rgba.Alpha()});
                }
                for (Standard_Integer t = face.ElemLower(); t <= face.ElemUpper(); ++t) {
                    Standard_Integer a, b2, c;
                    face.TriangleOriented(t).Get(a, b2, c);
                    const Standard_Integer lower = face.NodeLower();
                    indices.insert(indices.end(), {base + (uint32_t)(a - lower), base + (uint32_t)(b2 - lower), base + (uint32_t)(c - lower)});
                }
            }
        }
        if (indices.empty()) {
            if (error) *error = PFError(@"The file contains no surfaces to display.");
            return nil;
        }
        return [[PFCADMesh alloc] initWithPositions:positions normals:normals colors:colors indices:indices];
    } catch (const Standard_Failure &failure) {
        if (error) *error = PFError([NSString stringWithFormat:@"OpenCascade error: %s", failure.GetMessageString()]);
    } catch (...) {
        if (error) *error = PFError(@"Unexpected error while reading CAD file.");
    }
    return nil;
}

@end
