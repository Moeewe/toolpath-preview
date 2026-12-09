import CoreGraphics
import CoreText
import Foundation

extension Renderer {
    /// Where the canvas lands on screen: fits `g.bounds`, then zoom and pan of the camera.
    struct Flat {
        let scale: CGFloat
        let origin: CGPoint
        init(_ b: CGRect, _ cam: Camera, _ rect: CGRect) {
            let w = max(b.width, 1), h = max(b.height, 1)
            scale = min(rect.width * 0.92 / w, rect.height * 0.86 / h) * CGFloat(cam.zoom)
            origin = CGPoint(x: rect.midX - b.midX * scale + cam.pan.x, y: rect.midY + b.midY * scale + cam.pan.y)
        }
        /// Grasshopper y grows downwards.
        @inline(__always) func p(_ q: CGPoint) -> CGPoint { CGPoint(x: origin.x + q.x * scale, y: origin.y - q.y * scale) }
        func r(_ q: CGRect) -> CGRect { CGRect(x: origin.x + q.minX * scale, y: origin.y - q.maxY * scale, width: q.width * scale, height: q.height * scale) }
    }

    static func draw(_ g: GhGraph, in ctx: CGContext, rect: CGRect, camera: Camera, dark: Bool, text: Bool = true) {
        let f = Flat(g.bounds, camera, rect)
        ctx.saveGState()
        ctx.clip(to: rect)
        let ink = dark ? CGColor(gray: 0.9, alpha: 1) : CGColor(gray: 0.1, alpha: 1)
        let soft = dark ? CGColor(gray: 0.65, alpha: 1) : CGColor(gray: 0.35, alpha: 1)
        let boxFill = dark ? CGColor(gray: 0.24, alpha: 1) : CGColor(gray: 0.93, alpha: 1)
        let showText = text && f.scale > 0.28

        // groups underneath
        for n in g.nodes where n.kind == .group && n.rect.width > 0 {
            let r = f.r(n.rect)
            let c = n.color ?? (0.6, 0.6, 0.6, 0.3)
            ctx.setFillColor(CGColor(red: c.0, green: c.1, blue: c.2, alpha: max(0.12, min(c.3, 0.5))))
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: min(6 * f.scale, r.width / 2), cornerHeight: min(6 * f.scale, r.height / 2), transform: nil))
            ctx.fillPath()
            if showText && !n.title.isEmpty && n.title != "Group" { label(n.title, at: CGPoint(x: r.minX + 4, y: r.maxY - 3), size: 11 * f.scale, color: soft, ctx, align: 0, top: true) }
        }
        // wires
        ctx.setLineWidth(max(0.5, min(2, 1.2 * f.scale)))
        ctx.setStrokeColor(dark ? CGColor(gray: 0.8, alpha: 0.55) : CGColor(gray: 0.2, alpha: 0.55))
        let wires = CGMutablePath()
        for (a, b) in g.wires {
            let s = f.p(a), e = f.p(b)
            let dx = max(abs(e.x - s.x) * 0.5, 20 * f.scale)
            wires.move(to: s)
            wires.addCurve(to: e, control1: CGPoint(x: s.x + dx, y: s.y), control2: CGPoint(x: e.x - dx, y: e.y))
        }
        ctx.addPath(wires); ctx.strokePath()

        // boxes
        let corner = 3 * f.scale
        for n in g.nodes where n.kind != .group && n.rect.width > 0 {
            let r = f.r(n.rect)
            if r.maxX < rect.minX || r.minX > rect.maxX || r.maxY < rect.minY || r.minY > rect.maxY { continue }
            switch n.kind {
            case .scribble:
                if showText { label(n.text, at: CGPoint(x: r.minX, y: r.maxY), size: max(6, 14 * f.scale), color: ink, ctx, align: 0, top: true, width: max(r.width, 40)) }
                continue
            case .panel:
                let c = n.color ?? (1, 0.98, 0.78, 1)
                ctx.setFillColor(dark ? CGColor(red: c.0 * 0.35, green: c.1 * 0.35, blue: c.2 * 0.3, alpha: 1) : CGColor(red: c.0, green: c.1, blue: c.2, alpha: 1))
                ctx.fill(r)
                ctx.setStrokeColor(soft); ctx.setLineWidth(0.6); ctx.stroke(r)
                if showText { label(n.text.isEmpty ? n.title : n.text, at: CGPoint(x: r.minX + 3 * f.scale, y: r.maxY - 2 * f.scale), size: 9 * f.scale, color: ink, ctx, align: 0, top: true, width: r.width - 6 * f.scale, clip: r) }
                continue
            default: break
            }
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: min(corner, r.width / 2), cornerHeight: min(corner, r.height / 2), transform: nil))
            ctx.setFillColor(n.disabled ? (dark ? CGColor(gray: 0.18, alpha: 1) : CGColor(gray: 0.85, alpha: 1)) : boxFill)
            ctx.fillPath()
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: min(corner, r.width / 2), cornerHeight: min(corner, r.height / 2), transform: nil))
            ctx.setStrokeColor(ink); ctx.setLineWidth(max(0.5, 0.8 * f.scale)); ctx.strokePath()
            guard showText else { continue }
            let fs = 9 * f.scale
            switch n.kind {
            case .component:
                for p in n.inputs { let pr = f.r(p.rect); label(p.name, at: CGPoint(x: pr.minX + 3 * f.scale, y: pr.midY), size: fs, color: ink, ctx, align: 0) }
                for p in n.outputs { let pr = f.r(p.rect); label(p.name, at: CGPoint(x: pr.maxX - 3 * f.scale, y: pr.midY), size: fs, color: ink, ctx, align: 2) }
                // the name runs upwards in the middle band, as on the canvas
                let inR = n.inputs.map { f.r($0.rect).maxX }.max() ?? r.minX
                let outL = n.outputs.map { f.r($0.rect).minX }.min() ?? r.maxX
                let mid = CGPoint(x: (inR + outL) / 2, y: r.midY)
                ctx.saveGState()
                ctx.translateBy(x: mid.x, y: mid.y); ctx.rotate(by: .pi / 2)
                label(n.title, at: .zero, size: fs * 1.05, color: ink, ctx, align: 1, bold: true, width: r.height - 4 * f.scale)
                ctx.restoreGState()
            case .slider:
                label(n.title + "  " + n.text, at: CGPoint(x: r.minX + 4 * f.scale, y: r.midY), size: fs, color: ink, ctx, align: 0, width: r.width - 8 * f.scale)
            default:
                label(n.title, at: CGPoint(x: r.midX, y: r.midY), size: fs, color: ink, ctx, align: 1, width: r.width - 4 * f.scale)
            }
        }
        ctx.restoreGState()
    }

    /// Text with Core Text (works in Quick Look, Finder icons and the command line alike).
    /// align: 0 left, 1 centre, 2 right of `at`; vertically centred on `at` unless `top`.
    static func label(_ s: String, at p: CGPoint, size: CGFloat, color: CGColor, _ ctx: CGContext, align: Int, bold: Bool = false,
                      top: Bool = false, width: CGFloat = .greatestFiniteMagnitude, clip: CGRect? = nil) {
        guard size >= 3, !s.isEmpty else { return }
        let font = CTFontCreateUIFontForLanguage(bold ? .emphasizedSystem : .system, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let attrs: [NSAttributedString.Key: Any] = [NSAttributedString.Key(kCTFontAttributeName as String): font,
                                                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): color]
        ctx.saveGState()
        if let c = clip { ctx.clip(to: c) }
        // panels wrap their text inside the box, as Grasshopper does
        if top, let c = clip, width < .greatestFiniteMagnitude, width > size {
            let frameRect = CGRect(x: p.x, y: c.minY, width: width, height: max(0, p.y - c.minY))
            let setter = CTFramesetterCreateWithAttributedString(NSAttributedString(string: s, attributes: attrs) as CFAttributedString)
            let frame = CTFramesetterCreateFrame(setter, CFRange(location: 0, length: 0), CGPath(rect: frameRect, transform: nil), nil)
            CTFrameDraw(frame, ctx)
            ctx.restoreGState()
            return
        }
        let lines = s.components(separatedBy: .newlines).prefix(top ? 40 : 1)
        let lh = size * 1.25
        var y = top ? p.y - size : p.y - size * 0.35
        for line in lines {
            // full text, never cut: Grasshopper sizes its boxes to the names
            let ct = CTLineCreateWithAttributedString(NSAttributedString(string: line, attributes: attrs))
            let w = CGFloat(CTLineGetTypographicBounds(ct, nil, nil, nil))
            let x = align == 0 ? p.x : (align == 1 ? p.x - w / 2 : p.x - w)
            ctx.textPosition = CGPoint(x: x, y: y)
            CTLineDraw(ct, ctx)
            y -= lh
            if let c = clip, y < c.minY { break }
        }
        ctx.restoreGState()
    }

    static func drawThumbnail(_ g: GhGraph, in ctx: CGContext, size: CGSize) {
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: size))
        draw(g, in: ctx, rect: CGRect(origin: .zero, size: size).insetBy(dx: size.width * 0.04, dy: size.height * 0.04), camera: .iso, dark: false, text: size.width > 200)
    }
}
