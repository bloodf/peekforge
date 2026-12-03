#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Triangulated CAD model. Buffers are tightly packed: positions/normals float x3, colors float x4 (sRGB), indices uint32 x3.
@interface PFCADMesh : NSObject
@property (nonatomic, readonly) NSData *positions;
@property (nonatomic, readonly) NSData *normals;
@property (nonatomic, readonly) NSData *colors;
@property (nonatomic, readonly) NSData *indices;
@property (nonatomic, readonly) NSInteger vertexCount;
@property (nonatomic, readonly) NSInteger triangleCount;
@end

/// Loads STEP (.step/.stp) and IGES (.iges/.igs) through OpenCascade XDE, keeping part/face colors.
@interface PFCADLoader : NSObject
+ (nullable PFCADMesh *)loadFileAtPath:(NSString *)path error:(NSError **)error;
@end

NS_ASSUME_NONNULL_END
