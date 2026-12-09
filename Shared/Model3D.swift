import CoreGraphics
import Foundation
import simd

/// A 3D model read for a look: lines (curves, edges), shaded triangles (meshes, render meshes of
/// polysurfaces) and points, each with a colour from a small palette. Filled by `RhinoReader`.
final class Model3D {
    var name = ""
    var format = "Rhino 3dm"
    var detail = ""
    var units = ""

    var palette: [SIMD3<Float>] = []
    private var paletteIndex: [SIMD3<Float>: UInt16] = [:]

    var la: [SIMD3<Float>] = []
    var lb: [SIMD3<Float>] = []
    var lineColor: [UInt16] = []

    var verts: [SIMD3<Float>] = []
    var tris: [UInt32] = []
    var triColor: [UInt16] = []

    var points: [SIMD3<Float>] = []
    var pointColor: [UInt16] = []

    var minP = SIMD3<Float>(repeating: 0)
    var maxP = SIMD3<Float>(repeating: 0)

    /// Objects drawn, by kind; objects that are in the file but not drawn, by kind.
    var shown: [String: Int] = [:]
    var notShown: [String: Int] = [:]
    var hiddenObjects = 0
    /// Stopped adding geometry at the limits below: the picture is incomplete.
    var truncated = false

    static let maxLines = 1_500_000
    static let maxTriangles = 1_200_000

    var isEmpty: Bool { la.isEmpty && tris.isEmpty && points.isEmpty }
    var full: Bool { la.count >= Model3D.maxLines && tris.count / 3 >= Model3D.maxTriangles }

    func color(_ c: SIMD3<Float>) -> UInt16 {
        if let i = paletteIndex[c] { return i }
        if palette.count >= 4000 { return 0 }
        let i = UInt16(palette.count)
        palette.append(c); paletteIndex[c] = i
        return i
    }

    func addPolyline(_ p: [SIMD3<Double>], color c: UInt16) {
        guard p.count > 1 else { return }
        for i in 1..<p.count {
            if la.count >= Model3D.maxLines { truncated = true; return }
            let a = SIMD3<Float>(p[i - 1]), b = SIMD3<Float>(p[i])
            if !(a.x.isFinite && a.y.isFinite && a.z.isFinite && b.x.isFinite && b.y.isFinite && b.z.isFinite) { continue }
            la.append(a); lb.append(b); lineColor.append(c)
        }
    }

    /// Adds triangles; `v` are vertices, `f` index triples into `v`.
    func addMesh(_ v: [SIMD3<Float>], _ f: [UInt32], color c: UInt16) {
        let base = UInt32(verts.count)
        let room = Model3D.maxTriangles - tris.count / 3
        if room <= 0 { truncated = true; return }
        let n = min(f.count / 3, room)
        if n < f.count / 3 { truncated = true }
        verts.append(contentsOf: v)
        tris.reserveCapacity(tris.count + n * 3)
        for i in 0..<(n * 3) { tris.append(f[i] + base) }
        triColor.append(contentsOf: repeatElement(c, count: n))
    }

    func finish() {
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude), hi = -lo
        for p in la { lo = simd_min(lo, p); hi = simd_max(hi, p) }
        for p in lb { lo = simd_min(lo, p); hi = simd_max(hi, p) }
        for t in tris { let p = verts[Int(t)]; lo = simd_min(lo, p); hi = simd_max(hi, p) }
        for p in points { lo = simd_min(lo, p); hi = simd_max(hi, p) }
        if lo.x <= hi.x { minP = lo; maxP = hi }
    }
}

// MARK: - Drawing

extension Renderer {
    /// Shaded triangles with a depth buffer (drawn on the CPU into a bitmap: no GPU, works the same in
    /// Quick Look, Finder icons and the tests), then the lines that are not hidden behind a face.
    /// Depth and colour buffers kept between frames (one per view), so turning does not allocate.
    final class RasterCache {
        var z: [Float] = []
        var pix: [UInt32] = []
        var sx: [Float] = [], sy: [Float] = [], sz: [Float] = []
        init() {}
    }

    static func draw(_ m: Model3D, in ctx: CGContext, rect: CGRect, camera: Camera, dark: Bool, pixelScale: CGFloat, grid: Bool = true, cache: RasterCache? = nil) {
        let proj = Projection(lo: m.minP, hi: m.maxP, camera, rect)
        ctx.saveGState()
        ctx.clip(to: rect)
        // plain joins: round ones cost a lot on dense curves and look the same at one pixel
        ctx.setLineCap(.butt)
        ctx.setLineJoin(.bevel)
        if grid { drawGrid(lo: m.minP, hi: m.maxP, ctx, proj, dark: dark) }

        let diag = Double(simd_length(m.maxP - m.minP))
        // depth of a point: towards the viewer is larger
        let vd = SIMD3<Double>(-sin(camera.yaw) * cos(camera.pitch), -cos(camera.yaw) * cos(camera.pitch), sin(camera.pitch))
        @inline(__always) func depth(_ q: SIMD3<Float>) -> Float { Float(Double(q.x) * vd.x + Double(q.y) * vd.y + Double(q.z) * vd.z) }

        let W = max(1, Int((rect.width * pixelScale).rounded())), H = max(1, Int((rect.height * pixelScale).rounded()))
        let rc = cache ?? RasterCache()
        let hasDepth = !m.tris.isEmpty
        if hasDepth {
            if rc.z.count != W * H {
                rc.z = [Float](repeating: 0, count: W * H)
                rc.pix = [UInt32](repeating: 0, count: W * H)
            }
            if rc.sx.count != m.verts.count {
                rc.sx = [Float](repeating: 0, count: m.verts.count); rc.sy = rc.sx; rc.sz = rc.sx
            }
            // screen positions in pixels, y down
            let ps = Double(pixelScale)
            let ox = Double(rect.minX), oy = Double(rect.maxY)
            rc.sx.withUnsafeMutableBufferPointer { sx in
                rc.sy.withUnsafeMutableBufferPointer { sy in
                    rc.sz.withUnsafeMutableBufferPointer { sz in
                        m.verts.withUnsafeBufferPointer { vs in
                            for i in 0..<vs.count {
                                let v = vs[i]
                                let p = proj.point(v)
                                sx[i] = Float((Double(p.x) - ox) * ps)
                                sy[i] = Float((oy - Double(p.y)) * ps)
                                sz[i] = depth(v)
                            }
                        }
                    }
                }
            }
            let vdf = SIMD3<Float>(vd)
            let base: [SIMD3<Float>] = m.palette.map { c in
                let grey = SIMD3<Float>(repeating: dark ? 0.70 : 0.80)
                return grey * 0.68 + c * 0.32
            }
            rc.z.withUnsafeMutableBufferPointer { z in
                rc.pix.withUnsafeMutableBufferPointer { px in
                    z.update(repeating: -.greatestFiniteMagnitude)
                    px.update(repeating: 0)
                    rc.sx.withUnsafeBufferPointer { sx in
                        rc.sy.withUnsafeBufferPointer { sy in
                            rc.sz.withUnsafeBufferPointer { sz in
                                m.verts.withUnsafeBufferPointer { vs in
                                    m.tris.withUnsafeBufferPointer { tr in
                                        for t in 0..<(tr.count / 3) {
                                            let i0 = Int(tr[t * 3]), i1 = Int(tr[t * 3 + 1]), i2 = Int(tr[t * 3 + 2])
                                            let n = simd_cross(vs[i1] - vs[i0], vs[i2] - vs[i0])
                                            let len = simd_length(n)
                                            let shade: Float = len > 0 ? 0.32 + 0.68 * abs(simd_dot(n / len, vdf)) : 0.6
                                            let ci = t < m.triColor.count ? Int(m.triColor[t]) : 0
                                            let c = ci < base.count ? base[ci] : SIMD3<Float>(repeating: 0.8)
                                            let col = simd_clamp(c * shade, SIMD3<Float>(repeating: 0), SIMD3<Float>(repeating: 1)) * 255
                                            let rgba = UInt32(col.x) | UInt32(col.y) << 8 | UInt32(col.z) << 16 | 0xFF00_0000
                                            fill(sx[i0], sy[i0], sz[i0], sx[i1], sy[i1], sz[i1], sx[i2], sy[i2], sz[i2], rgba, W, H, z, px)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    // straight from the buffer, no copy
                    if let base = px.baseAddress,
                       let provider = CGDataProvider(dataInfo: nil, data: base, size: W * H * 4, releaseData: { _, _, _ in }),
                       let img = CGImage(width: W, height: H, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: W * 4,
                                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                         provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) {
                        ctx.interpolationQuality = .medium
                        ctx.draw(img, in: rect)
                    }
                }
            }
        }
        let zbuf = rc.z

        // lines: drop the parts of segments that lie behind a face
        let eps = Float(diag * 0.004)
        var groups: [UInt16: Polyline] = [:]
        for i in 0..<m.la.count {
            let a = m.la[i], b = m.lb[i]
            let s = proj.point(a), e = proj.point(b)
            guard hasDepth else { groups[m.lineColor[i], default: Polyline()].add(s, e); continue }
            // long segments are tested in pieces of about 12 px, so an edge passing behind a body is cut there
            let n = min(64, Int(hypot(e.x - s.x, e.y - s.y) * pixelScale / 12) + 1)
            let za = depth(a), zb = depth(b)
            func at(_ t: CGFloat) -> CGPoint { CGPoint(x: s.x + (e.x - s.x) * t, y: s.y + (e.y - s.y) * t) }
            var runStart: CGFloat = -1
            for k in 0..<n {
                let t0 = CGFloat(k) / CGFloat(n), tm = (CGFloat(k) + 0.5) / CGFloat(n)
                let p = at(tm)
                let mx = Int((p.x - rect.minX) * pixelScale), my = Int((rect.maxY - p.y) * pixelScale)
                var seen = true
                if mx >= 0 && my >= 0 && mx < W && my < H, za + (zb - za) * Float(tm) + eps < zbuf[my * W + mx] { seen = false }
                if seen {
                    if runStart < 0 { runStart = t0 }
                } else if runStart >= 0 {
                    groups[m.lineColor[i], default: Polyline()].add(at(runStart), at(t0)); runStart = -1
                }
            }
            if runStart >= 0 { groups[m.lineColor[i], default: Polyline()].add(at(runStart), e) }
        }
        ctx.setLineWidth(hasDepth ? 1.0 : 1.1)
        for (c, line) in groups.sorted(by: { $0.key < $1.key }) {
            ctx.setStrokeColor(lineColor(Int(c) < m.palette.count ? m.palette[Int(c)] : SIMD3(0, 0, 0), dark: dark))
            line.stroke(ctx)
        }
        // points: small squares
        for (i, q) in m.points.enumerated() {
            let p = proj.point(q)
            ctx.setFillColor(lineColor(Int(m.pointColor[i]) < m.palette.count ? m.palette[Int(m.pointColor[i])] : SIMD3(0, 0, 0), dark: dark))
            ctx.fill(CGRect(x: p.x - 2, y: p.y - 2, width: 4, height: 4))
        }
        ctx.restoreGState()
    }

    /// Layer colours as Rhino draws wires, but never black on dark or white on light.
    static func lineColor(_ c: SIMD3<Float>, dark: Bool) -> CGColor {
        let lum = 0.3 * c.x + 0.59 * c.y + 0.11 * c.z
        var k = c
        if dark && lum < 0.35 { k = c * 0.4 + SIMD3(repeating: 0.6) }
        if !dark && lum > 0.85 { k = c * 0.5 }
        return CGColor(red: CGFloat(k.x), green: CGFloat(k.y), blue: CGFloat(k.z), alpha: 1)
    }

    /// One triangle into the depth and colour buffers, row by row over the pixels it covers
    /// (long thin triangles cost only what they cover).
    @inline(__always)
    private static func fill(_ x0: Float, _ y0: Float, _ z0: Float, _ x1: Float, _ y1: Float, _ z1: Float,
                             _ x2: Float, _ y2: Float, _ z2: Float, _ rgba: UInt32, _ W: Int, _ H: Int,
                             _ z: UnsafeMutableBufferPointer<Float>, _ px: UnsafeMutableBufferPointer<UInt32>) {
        let area = (x1 - x0) * (y2 - y0) - (x2 - x0) * (y1 - y0)
        if !(abs(area) > 1e-8) { return }
        // depth as a plane over the screen: d = z0 + dzdx (x - x0) + dzdy (y - y0)
        let dzdx = ((z1 - z0) * (y2 - y0) - (z2 - z0) * (y1 - y0)) / area
        let dzdy = ((z2 - z0) * (x1 - x0) - (z1 - z0) * (x2 - x0)) / area
        let top = max(0, Int((min(y0, y1, y2) - 0.5).rounded(.up)))
        let bottom = min(H - 1, Int((max(y0, y1, y2) - 0.5).rounded(.down)))
        if top > bottom { return }
        for y in top...bottom {
            let py = Float(y) + 0.5
            var xl = Float.greatestFiniteMagnitude, xr = -Float.greatestFiniteMagnitude
            @inline(__always) func edge(_ ax: Float, _ ay: Float, _ bx: Float, _ by: Float) {
                if (ay <= py && py < by) || (by <= py && py < ay) {
                    let x = ax + (py - ay) * (bx - ax) / (by - ay)
                    xl = min(xl, x); xr = max(xr, x)
                }
            }
            edge(x0, y0, x1, y1); edge(x1, y1, x2, y2); edge(x2, y2, x0, y0)
            if xl > xr { continue }
            let left = max(0, Int((xl - 0.5).rounded(.up))), right = min(W - 1, Int((xr - 0.5).rounded(.down)))
            if left > right { continue }
            let row = y * W
            var d = z0 + dzdx * (Float(left) + 0.5 - x0) + dzdy * (py - y0)
            for x in left...right {
                if d > z[row + x] { z[row + x] = d; px[row + x] = rgba }
                d += dzdx
            }
        }
    }
}
