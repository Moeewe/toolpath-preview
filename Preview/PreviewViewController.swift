import Cocoa
import Quartz

/// Quick Look (space bar in Finder): machine programs with layer slider, Rhino models, Grasshopper canvases.
class PreviewViewController: NSViewController, QLPreviewingController {
    private let viewer = ViewerView(frame: NSRect(x: 0, y: 0, width: 960, height: 680))

    override func loadView() {
        view = viewer
        preferredContentSize = NSSize(width: 960, height: 680)
    }

    func preparePreviewOfFile(at url: URL, completionHandler handler: @escaping (Error?) -> Void) {
        // the endings kept for own formats reach this preview even without a format: leave those to macOS right away
        guard Document.canOpen(url) else { handler(Toolpath.NotAToolpath()); return }
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let d = try Document.load(url: url)
                DispatchQueue.main.async { self.viewer.document = d; handler(nil) }
            } catch {
                DispatchQueue.main.async { handler(error) }
            }
        }
    }
}
