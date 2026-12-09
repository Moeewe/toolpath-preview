import AppKit
import QuickLookThumbnailing

/// Finder icon of a machine program (the path seen from the side at an angle) or a Grasshopper
/// canvas. Rhino models keep the icon Rhino gives them.
class ThumbnailProvider: QLThumbnailProvider {
    override func provideThumbnail(for request: QLFileThumbnailRequest, _ handler: @escaping (QLThumbnailReply?, Error?) -> Void) {
        // an ending kept for own formats, but no format names it: the normal icon, without reading the file
        guard Document.canOpen(request.fileURL) else { handler(nil, Toolpath.NotAToolpath()); return }
        do {
            let d = try Document.load(url: request.fileURL)
            let side = min(request.maximumSize.width, request.maximumSize.height)
            let size = CGSize(width: side, height: side)
            let reply = QLThumbnailReply(contextSize: size) { ctx -> Bool in
                // the context has pixels (scale 2 on Retina) but not always a matching transform:
                // draw into whatever the whole bitmap is in user space
                let all = ctx.convertToUserSpace(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
                ctx.translateBy(x: all.minX, y: all.minY)
                Renderer.drawThumbnail(d, in: ctx, size: all.size)
                return true
            }
            handler(reply, nil)
        } catch {
            handler(nil, error)
        }
    }
}
