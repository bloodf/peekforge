import AppKit
import QuickLookThumbnailing
import PeekForgeKit

final class ThumbnailProvider: QLThumbnailProvider {
    override func provideThumbnail(for request: QLFileThumbnailRequest,
                                   _ handler: @escaping (QLThumbnailReply?, Error?) -> Void) {
        let url = request.fileURL
        let size = request.maximumSize
        let scale = request.scale
        do {
            let scene = try ModelLoader.load(url)
            let stage = SceneStage(scene: scene, zUp: ModelLoader.zUpExtensions.contains(url.pathExtension.lowercased()))
            let image = stage.snapshot(size: CGSize(width: size.width * scale, height: size.height * scale))
            handler(QLThumbnailReply(contextSize: size, currentContextDrawing: {
                image.draw(in: CGRect(origin: .zero, size: size))
                return true
            }), nil)
        } catch {
            handler(nil, error)
        }
    }
}
