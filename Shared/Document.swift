import CoreGraphics
import Foundation

/// What a file shows: a machine program, a 3D model (Rhino) or a Grasshopper canvas.
enum Document {
    case toolpath(Toolpath)
    case model(Model3D)
    case graph(GhGraph)

    static let modelExtensions = ["3dm"]
    static let graphExtensions = ["gh", "ghx"]

    /// Built-in ending or one from the formats folder. The preview also gets the endings kept for own
    /// formats (CustomFormat.quickLookEndings): without a format it steps aside at once.
    static func canOpen(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if modelExtensions.contains(ext) || graphExtensions.contains(ext) || ext == "3mf" { return true }
        if ext == "gz" { return isGcodeGz(url) }
        if Packages.extensions.contains(ext) { return true }
        if Toolpath.extensions.values.contains(where: { $0.contains(ext) }) { return true }
        return CustomFormat.format(for: ext) != nil || CustomFormat.serverFormat(for: ext) != nil
    }

    /// .gz only when it is gzipped G-code (name.gcode.gz): other archives keep their own preview.
    static func isGcodeGz(_ url: URL) -> Bool {
        let inner = (url.deletingPathExtension().lastPathComponent as NSString).pathExtension.lowercased()
        return Toolpath.extensions[.gcode]?.contains(inner) == true
    }

    static func load(url: URL) throws -> Document {
        let ext = url.pathExtension.lowercased()
        if ext == "3mf" {
            // a sliced plate (Bambu, Orca) shows its toolpath, a project its models
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            guard let zip = Zip(data) else { throw ThreeMFReader.NoModel() }
            if let u = Packages.gcode(data, ext: "3mf") { return .toolpath(try Toolpath.unwrapped(u, name: url.lastPathComponent)) }
            return .model(try ThreeMFReader.read(zip, name: url.lastPathComponent))
        }
        if modelExtensions.contains(ext) {
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            return .model(try RhinoReader.read(data, name: url.lastPathComponent))
        }
        if graphExtensions.contains(ext) {
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            return .graph(try GhReader.read(data, name: url.lastPathComponent))
        }
        return .toolpath(try Toolpath.load(url: url))
    }
}

extension Renderer {
    static func drawThumbnail(_ d: Document, in ctx: CGContext, size: CGSize) {
        switch d {
        case .toolpath(let p): drawThumbnail(p, in: ctx, size: size)
        case .graph(let g): drawThumbnail(g, in: ctx, size: size)
        case .model(let m):
            ctx.setFillColor(CGColor(gray: 1, alpha: 1))
            ctx.fill(CGRect(origin: .zero, size: size))
            guard !m.isEmpty else { return }
            draw(m, in: ctx, rect: CGRect(origin: .zero, size: size).insetBy(dx: size.width * 0.04, dy: size.height * 0.04), camera: .iso, dark: false, pixelScale: 1, grid: false)
        }
    }
}
