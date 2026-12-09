import Foundation
import simd

/// Rhino .3dm files (openNURBS archives, Rhino 5 to 8) read just far enough to draw them, without
/// openNURBS: curves, polysurface edges, the render meshes Rhino saves with polysurfaces and
/// extrusions, meshes, NURBS surfaces (outline and isocurves), points, block instances.
/// Layer colours, object colours, hidden objects and hidden layers count as in Rhino.
/// Not drawn (counted in the info lines): SubD, text, dimensions, hatches, and polysurfaces saved
/// without render meshes show only their edges.
enum RhinoReader {
    struct Bad: LocalizedError {
        var errorDescription: String? { Lang.t("Not a Rhino file this preview can read.", "Keine Rhino-Datei, die diese Vorschau lesen kann.") }
    }

    static func read(_ data: Data, name: String) throws -> Model3D {
        try data.withUnsafeBytes { raw -> Model3D in
            guard raw.count > 64, let head = String(bytes: raw[0..<24], encoding: .ascii), head == "3D Geometry File Format " else { throw Bad() }
            let verText = String(decoding: raw[24..<32], as: UTF8.self).trimmingCharacters(in: .whitespaces)
            let version = Int(verText) ?? 0
            var r = Archive(raw: raw, longLengths: version >= 50)
            let m = Model3D()
            m.name = name
            let rhino = version >= 50 ? version / 10 : version
            m.format = "Rhino 3dm"
            m.detail = Lang.t("version ", "Version ") + String(rhino)
            r.load(into: m)
            m.finish()
            return m
        }
    }

    // class ids by their first four bytes (enough to tell the ones read here apart)
    private enum Class: UInt32 {
        case line = 0x4ED7_D4DB, polyline = 0x4ED7_D4E6, arc = 0xCF33_BE2A, nurbsCurve = 0x5EAF_1119, polyCurve = 0x4ED7_D4E0
        case curveProxy = 0x4ED7_D4D9
        case mesh = 0x4ED7_D4E4, brep = 0xF06F_C243, brepOld = 0x60B5_DBC5, extrusion = 0x36F5_3175
        case point = 0xC310_1A1D, pointCloud = 0x2488_F347, nurbsSurface = 0x4760_C817, instance = 0xF9CF_B638
    }

    private static let meshUUID: [UInt8] = [0xE4, 0xD4, 0xD7, 0x4E, 0x47, 0xE9, 0xD3, 0x11, 0xBF, 0xE5, 0x00, 0x10, 0x83, 0x01, 0x22, 0xF0]

    private struct Chunk { var code: UInt32; var value: Int64; var start: Int; var end: Int; var isShort: Bool }

    private struct Obj {
        var cls: UInt32
        var data: Range<Int>
        var uuid: [UInt8]
        var layer: Int
        var color: SIMD3<Float>?
        var visible: Bool
        var isDefinition: Bool
    }

    private struct Archive {
        let raw: UnsafeRawBufferPointer
        let longLengths: Bool
        var layerColor: [SIMD3<Float>] = []
        var layerVisible: [Bool] = []

        init(raw: UnsafeRawBufferPointer, longLengths: Bool) { self.raw = raw; self.longLengths = longLengths }

        // MARK: bytes

        @inline(__always) func u8(_ i: Int) -> UInt8 { raw[i] }
        @inline(__always) func i32(_ i: Int) -> Int { Int(raw.loadUnaligned(fromByteOffset: i, as: Int32.self)) }
        @inline(__always) func u32(_ i: Int) -> UInt32 { raw.loadUnaligned(fromByteOffset: i, as: UInt32.self) }
        @inline(__always) func f64(_ i: Int) -> Double { raw.loadUnaligned(fromByteOffset: i, as: Double.self) }
        @inline(__always) func p3(_ i: Int) -> SIMD3<Double> { SIMD3(f64(i), f64(i + 8), f64(i + 16)) }
        func ok(_ i: Int, _ n: Int, _ e: Int) -> Bool { i >= 0 && n >= 0 && i + n <= e && i + n <= raw.count }

        /// The chunks between s and e (stops at anything that does not fit).
        func chunks(_ s: Int, _ e: Int) -> [Chunk] {
            var out: [Chunk] = []
            let hl = longLengths ? 12 : 8
            var i = s
            while i + hl <= e {
                let code = u32(i)
                let v = longLengths ? raw.loadUnaligned(fromByteOffset: i + 4, as: Int64.self) : Int64(i32(i + 4))
                let body = i + hl
                if code & 0x8000_0000 != 0 {
                    out.append(Chunk(code: code, value: v, start: body, end: body, isShort: true)); i = body; continue
                }
                guard v >= 0, body + Int(v) <= e else { break }
                out.append(Chunk(code: code, value: v, start: body, end: body + Int(v), isShort: false))
                i = body + Int(v)
            }
            return out
        }

        /// A class chunk (TCODE_OPENNURBS_CLASS) at i: class id and data range.
        func classAt(_ i: Int, _ e: Int) -> (cls: UInt32, data: Range<Int>, end: Int)? {
            guard let c = chunks(i, e).first, c.code == 0x0002_7FFA else { return nil }
            var cls: UInt32 = 0
            var data: Range<Int>?
            for k in chunks(c.start, c.end) {
                if k.code == 0x0002_FFFB, k.end - k.start >= 16 { cls = u32(k.start) }
                if k.code == 0x0002_FFFC { data = k.start..<k.end }
            }
            guard let d = data else { return nil }
            return (cls, d, c.end)
        }

        // MARK: tables

        mutating func load(into m: Model3D) {
            let top = chunks(32, raw.count)
            var objects: [Obj] = []
            var idefs: [Range<Int>] = []
            for t in top {
                switch t.code {
                case 0x1000_0015: units(t, m)
                case 0x1000_0011: layers(t)
                case 0x1000_0021: idefs = chunks(t.start, t.end).filter { $0.code == 0x2000_8076 }.map { $0.start..<$0.end }
                case 0x1000_0013: objects = readObjects(t, m)
                default: break
                }
            }
            // block definitions: their objects by id, the definition by the id the instances use
            var byId: [[UInt8]: Int] = [:]
            for (i, o) in objects.enumerated() where o.isDefinition { byId[o.uuid] = i }
            var members: [[UInt8]: [Int]] = [:]
            let targets = Set(objects.compactMap { instanceTarget($0) })
            if !byId.isEmpty {
                for r in idefs {
                    var found: [Int] = []
                    var idefId: [UInt8]?
                    var i = r.lowerBound
                    while i + 16 <= r.upperBound {
                        let key = Array(raw[i..<(i + 16)])
                        if let o = byId[key] { found.append(o); i += 16; continue }
                        if idefId == nil, i > r.lowerBound + 20, targets.contains(key) { idefId = key }
                        i += 1
                    }
                    if let id = idefId { members[id] = found }
                }
            }
            for o in objects where !o.isDefinition {
                if !o.visible || (o.layer >= 0 && o.layer < layerVisible.count && !layerVisible[o.layer]) { m.hiddenObjects += 1; continue }
                let c = m.color(colorOf(o))
                draw(o, color: c, xform: nil, m, objects: objects, members: members, depth: 0)
                if m.truncated && m.full { break }
            }
        }

        func units(_ t: Chunk, _ m: Model3D) {
            for c in chunks(t.start, t.end) where c.code == 0x2000_8031 && c.end - c.start >= 8 {
                let names = ["", "µm", "mm", "cm", "m", "km", "µin", "mil", "in", "ft", "mi"]
                let u = i32(c.start + 4)
                if u > 0 && u < names.count { m.units = names[u] }
            }
        }

        mutating func layers(_ t: Chunk) {
            for rec in chunks(t.start, t.end) where rec.code == 0x2000_8050 {
                guard let k = classAt(rec.start, rec.end), k.data.count >= 25 else { layerColor.append(SIMD3(0, 0, 0)); layerVisible.append(true); continue }
                let s = k.data.lowerBound
                let mode = i32(s + 1)
                layerVisible.append(mode != 1)
                layerColor.append(SIMD3(Float(u8(s + 21)), Float(u8(s + 22)), Float(u8(s + 23))) / 255)
            }
        }

        func colorOf(_ o: Obj) -> SIMD3<Float> {
            if let c = o.color { return c }
            if o.layer >= 0 && o.layer < layerColor.count { return layerColor[o.layer] }
            return SIMD3(0, 0, 0)
        }

        func readObjects(_ t: Chunk, _ m: Model3D) -> [Obj] {
            var out: [Obj] = []
            for rec in chunks(t.start, t.end) where rec.code == 0x2000_8070 {
                var cls: UInt32 = 0
                var data: Range<Int>?
                var o = Obj(cls: 0, data: 0..<0, uuid: [], layer: 0, color: nil, visible: true, isDefinition: false)
                for c in chunks(rec.start, rec.end) {
                    if c.code == 0x0002_7FFA, let k = classAt(c.start - (longLengths ? 12 : 8), c.end) { cls = k.cls; data = k.data }
                    if c.code == 0x0200_8072 { attributes(c.start, c.end, &o) }
                }
                guard let d = data else { continue }
                o.cls = cls; o.data = d
                out.append(o)
            }
            return out
        }

        /// Object attributes (version 2): id, layer, then (item, value) pairs in item order.
        func attributes(_ s: Int, _ e: Int, _ o: inout Obj) {
            guard e - s >= 21, u8(s) >> 4 == 2 else { return }
            o.uuid = Array(raw[(s + 1)..<(s + 17)])
            o.layer = i32(s + 17)
            var i = s + 21
            var objColor: SIMD3<Float>?
            var source = 0
            loop: while i < e {
                let item = u8(i); i += 1
                switch item {
                case 0: break loop
                case 1, 2: guard ok(i, 4, e) else { break loop }; i += 4 + 2 * max(0, i32(i))   // name, url
                case 3, 4, 8: i += 4
                case 6: guard ok(i, 4, e) else { break loop }; objColor = SIMD3(Float(u8(i)), Float(u8(i + 1)), Float(u8(i + 2))) / 255; i += 4
                case 7: i += 4
                case 9: i += 8
                case 10: i += 1
                case 11: guard ok(i, 1, e) else { break loop }; if u8(i) == 0 { o.visible = false }; i += 1
                case 12:
                    guard ok(i, 1, e) else { break loop }
                    let mode = u8(i); i += 1
                    if mode == 1 { o.visible = false }
                    if mode == 3 { o.isDefinition = true }
                case 13: guard ok(i, 1, e) else { break loop }; source = Int(u8(i)); i += 1
                default: break loop   // rendering attributes and later items: not needed
                }
            }
            if source == 1, let c = objColor { o.color = c }
        }

        func instanceTarget(_ o: Obj) -> [UInt8]? {
            guard o.cls == Class.instance.rawValue, o.data.count >= 17 else { return nil }
            return Array(raw[(o.data.lowerBound + 1)..<(o.data.lowerBound + 17)])
        }

        // MARK: geometry

        func draw(_ o: Obj, color c: UInt16, xform: simd_double4x4?, _ m: Model3D, objects: [Obj], members: [[UInt8]: [Int]], depth: Int) {
            let s = o.data.lowerBound, e = o.data.upperBound
            func tf(_ p: SIMD3<Double>) -> SIMD3<Double> {
                guard let x = xform else { return p }
                let q = x * SIMD4(p, 1)
                return SIMD3(q.x, q.y, q.z) / (q.w == 0 ? 1 : q.w)
            }
            func lines(_ ps: [[SIMD3<Double>]]) { for p in ps { m.addPolyline(xform == nil ? p : p.map(tf), color: c) } }
            func meshes(_ list: [([SIMD3<Float>], [UInt32])]) {
                for (v, f) in list { m.addMesh(xform == nil ? v : v.map { SIMD3<Float>(tf(SIMD3<Double>($0))) }, f, color: c) }
            }
            func count(_ k: String) { m.shown[k, default: 0] += 1 }

            switch Class(rawValue: o.cls) {
            case .line?, .polyline?, .arc?, .nurbsCurve?, .polyCurve?:
                lines(curve(o.cls, s, e)); count("curve")
            case .mesh?:
                if let mm = mesh(s, e) { meshes([mm]); count("mesh") }
            case .brep?, .brepOld?:
                let rm = renderMeshes(s, e)
                meshes(rm)
                lines(brepEdges(s, e))
                count(rm.isEmpty ? "brepWire" : "brep")
            case .extrusion?:
                let rm = renderMeshes(s, e)
                meshes(rm)
                lines(extrusion(s, e))
                count("extrusion")
            case .nurbsSurface?:
                lines(surface(s, e)); count("surface")
            case .point?:
                if ok(s + 1, 24, e) { m.points.append(SIMD3<Float>(tf(p3(s + 1)))); m.pointColor.append(c); count("point") }
            case .pointCloud?:
                guard ok(s + 1, 4, e) else { break }
                let n = i32(s + 1)
                if n > 0 && ok(s + 5, n * 24, e) {
                    let step = max(1, n / 200_000)
                    for k in stride(from: 0, to: n, by: step) { m.points.append(SIMD3<Float>(tf(p3(s + 5 + k * 24)))); m.pointColor.append(c) }
                    count("pointcloud")
                }
            case .instance?:
                guard depth < 8, ok(s + 17, 128, e), let target = instanceTarget(o), let list = members[target] else { m.notShown["block", default: 0] += 1; break }
                var x = simd_double4x4()
                for r in 0..<4 { for col in 0..<4 { x[col][r] = f64(s + 17 + (r * 4 + col) * 8) } }
                let total = xform.map { $0 * x } ?? x
                for i in list {
                    let member = objects[i]
                    let mc = m.color(colorOf(member))
                    draw(member, color: mc, xform: total, m, objects: objects, members: members, depth: depth + 1)
                }
                count("block")
            case .curveProxy?, nil:
                m.notShown[kindName(o.cls), default: 0] += 1
            }
        }

        func kindName(_ cls: UInt32) -> String {
            switch cls {
            case 0x74198302: return "textdot"
            case 0x0559733B: return "hatch"
            default: return "other"
            }
        }

        // curves → polylines

        func curve(_ cls: UInt32, _ s: Int, _ e: Int) -> [[SIMD3<Double>]] {
            switch Class(rawValue: cls) {
            case .line?:
                guard ok(s + 1, 48, e) else { return [] }
                return [[p3(s + 1), p3(s + 25)]]
            case .polyline?:
                guard ok(s + 1, 4, e) else { return [] }
                let n = i32(s + 1)
                guard n > 1, ok(s + 5, n * 24, e) else { return [] }
                return [(0..<n).map { p3(s + 5 + $0 * 24) }]
            case .arc?:
                guard ok(s + 1, 30 * 8, e) else { return [] }
                let o = p3(s + 1), x = p3(s + 25), y = p3(s + 49)
                let r = f64(s + 1 + 16 * 8)
                let a0 = f64(s + 1 + 26 * 8), a1 = f64(s + 1 + 27 * 8)
                guard r.isFinite, a0.isFinite, a1.isFinite else { return [] }
                let n = max(8, min(720, Int((abs(a1 - a0) / (4 * .pi / 180)).rounded(.up))))
                return [(0...n).map { i in
                    let a = a0 + (a1 - a0) * Double(i) / Double(n)
                    return o + (x * cos(a) + y * sin(a)) * r
                }]
            case .nurbsCurve?:
                return nurbsCurve(s, e).map { [$0] } ?? []
            case .polyCurve?:
                guard ok(s + 1, 4, e) else { return [] }
                let n = i32(s + 1)
                var i = s + 5 + 8 + 48   // two reserved ints, bounding box
                guard ok(i, 4, e) else { return [] }
                let tn = i32(i); i += 4 + max(0, tn) * 8
                var out: [[SIMD3<Double>]] = []
                for _ in 0..<max(0, min(n, 100_000)) {
                    guard let k = classAt(i, e) else { break }
                    out += curve(k.cls, k.data.lowerBound, k.data.upperBound)
                    i = k.end
                }
                return joined(out)
            default: return []
            }
        }

        /// Joins pieces that meet end to start into one polyline (fewer separate strokes).
        func joined(_ parts: [[SIMD3<Double>]]) -> [[SIMD3<Double>]] {
            var out: [[SIMD3<Double>]] = []
            for p in parts where !p.isEmpty {
                if var last = out.last, let a = last.last, let b = p.first, simd_distance(a, b) < 1e-6 {
                    last.append(contentsOf: p.dropFirst()); out[out.count - 1] = last
                } else { out.append(p) }
            }
            return out
        }

        func nurbsCurve(_ s: Int, _ e: Int) -> [SIMD3<Double>]? {
            guard ok(s + 1, 24, e) else { return nil }
            let dim = i32(s + 1), rat = i32(s + 5) != 0, order = i32(s + 9), cvCount = i32(s + 13)
            guard dim >= 1, dim <= 3, order >= 2, order <= 32, cvCount >= order, cvCount < 1_000_000 else { return nil }
            var i = s + 25 + 48
            guard ok(i, 4, e) else { return nil }
            let kn = i32(i); i += 4
            guard kn == order + cvCount - 2, ok(i, kn * 8, e) else { return nil }
            let knots = (0..<kn).map { f64(i + $0 * 8) }; i += kn * 8
            guard ok(i, 4, e), i32(i) == cvCount else { return nil }
            i += 4
            let size = dim + (rat ? 1 : 0)
            guard ok(i, cvCount * size * 8, e) else { return nil }
            var cv: [SIMD4<Double>] = []
            cv.reserveCapacity(cvCount)
            for k in 0..<cvCount {
                let b = i + k * size * 8
                var v = SIMD4<Double>(0, 0, 0, 1)
                for d in 0..<dim { v[d] = f64(b + d * 8) }
                if rat { v.w = f64(b + dim * 8) }
                cv.append(v)
            }
            return Nurbs.tessellate(order: order, knots: knots, cv: cv)
        }

        func surface(_ s: Int, _ e: Int) -> [[SIMD3<Double>]] {
            guard ok(s + 1, 32, e) else { return [] }
            let dim = i32(s + 1), rat = i32(s + 5) != 0
            let o0 = i32(s + 9), o1 = i32(s + 13), c0 = i32(s + 17), c1 = i32(s + 21)
            guard dim == 3, o0 >= 2, o1 >= 2, o0 <= 32, o1 <= 32, c0 >= o0, c1 >= o1, c0 * c1 < 4_000_000 else { return [] }
            var i = s + 33 + 48
            var knots: [[Double]] = []
            for k in [o0 + c0 - 2, o1 + c1 - 2] {
                guard ok(i, 4, e), i32(i) == k, ok(i + 4, k * 8, e) else { return [] }
                knots.append((0..<k).map { f64(i + 4 + $0 * 8) }); i += 4 + k * 8
            }
            guard ok(i, 4, e), i32(i) == c0 * c1 else { return [] }
            i += 4
            let size = 3 + (rat ? 1 : 0)
            guard ok(i, c0 * c1 * size * 8, e) else { return [] }
            var cv = [SIMD4<Double>](repeating: SIMD4(0, 0, 0, 1), count: c0 * c1)
            for k in 0..<(c0 * c1) {
                let b = i + k * size * 8
                cv[k] = SIMD4(f64(b), f64(b + 8), f64(b + 16), rat ? f64(b + 24) : 1)
            }
            // outline and a few isocurves: a curve in u through each v and the other way
            func iso(alongU: Bool, at t: Double) -> [SIMD3<Double>] {
                let (oa, ca, ka, ob, cb, kb) = alongU ? (o0, c0, knots[0], o1, c1, knots[1]) : (o1, c1, knots[1], o0, c0, knots[0])
                var row: [SIMD4<Double>] = []
                for a in 0..<ca {
                    var col: [SIMD4<Double>] = []
                    for b in 0..<cb { col.append(alongU ? cv[a * c1 + b] : cv[b * c1 + a]) }
                    row.append(Nurbs.point4(order: ob, knots: kb, cv: col, t: t))
                }
                return Nurbs.tessellate(order: oa, knots: ka, cv: row)
            }
            var out: [[SIMD3<Double>]] = []
            for along in [true, false] {
                let k = along ? knots[1] : knots[0], ord = along ? o1 : o0
                let t0 = k[ord - 2], t1 = k[k.count - ord + 1]
                for f in [0.0, 0.25, 0.5, 0.75, 1.0] { out.append(iso(alongU: along, at: t0 + (t1 - t0) * f)) }
            }
            return out
        }

        /// Edges of a polysurface: its 3D curves (second array of the brep).
        func brepEdges(_ s: Int, _ e: Int) -> [[SIMD3<Double>]] {
            let arrays = chunks(s + 1, e)
            guard arrays.count >= 2 else { return [] }
            let c3 = arrays[1]
            guard ok(c3.start + 1, 4, c3.end) else { return [] }
            let n = i32(c3.start + 1)
            var i = c3.start + 5
            var out: [[SIMD3<Double>]] = []
            for _ in 0..<max(0, min(n, 1_000_000)) {
                guard ok(i, 4, c3.end) else { break }
                let present = i32(i); i += 4
                if present == 0 { continue }
                guard let k = classAt(i, c3.end) else { break }
                out += curve(k.cls, k.data.lowerBound, k.data.upperBound)
                i = k.end
            }
            return out
        }

        func extrusion(_ s: Int, _ e: Int) -> [[SIMD3<Double>]] {
            guard let outer = chunks(s, e).first, !outer.isShort else { return [] }
            var i = outer.start + 8   // version major, minor
            guard let k = classAt(i, outer.end) else { return [] }
            let profile = curve(k.cls, k.data.lowerBound, k.data.upperBound)
            i = k.end
            guard ok(i, 48 + 16 + 24, outer.end) else { return [] }
            let from = p3(i), to = p3(i + 24)
            let t0 = f64(i + 48), t1 = f64(i + 56)
            let up = p3(i + 64)
            let a = from + (to - from) * t0, b = from + (to - from) * t1
            guard simd_length(b - a) > 0 else { return [] }
            let z = simd_normalize(b - a), y = simd_normalize(up - z * simd_dot(up, z)), x = simd_cross(y, z)
            func at(_ q: SIMD3<Double>, _ o: SIMD3<Double>) -> SIMD3<Double> { o + x * q.x + y * q.y }
            var out: [[SIMD3<Double>]] = []
            for p in profile {
                out.append(p.map { at($0, a) })
                out.append(p.map { at($0, b) })
                // lines along the path at corners (or eight places on a smooth profile)
                var idx: [Int] = []
                if p.count <= 12 { idx = Array(0..<p.count) } else { idx = (0..<8).map { $0 * (p.count - 1) / 8 } }
                for j in idx { out.append([at(p[j], a), at(p[j], b)]) }
            }
            return out
        }

        /// Meshes stored inside an object (render meshes of a brep's faces, an extrusion's mesh cache).
        func renderMeshes(_ s: Int, _ e: Int) -> [([SIMD3<Float>], [UInt32])] {
            var out: [([SIMD3<Float>], [UInt32])] = []
            guard let base = raw.baseAddress else { return out }
            var i = s
            let pat = RhinoReader.meshUUID
            while i + 16 + 20 <= e {
                guard let hit = memmem(base + i, e - i, pat, 16) else { break }
                let u = base.distance(to: UnsafeRawPointer(hit))
                // uuid chunk body: [uuid 16][crc 4]; then the data chunk header
                let hdr = u + 20
                let hl = longLengths ? 12 : 8
                if ok(hdr, hl, e), u32(hdr) == 0x0002_FFFC {
                    let len = longLengths ? Int(raw.loadUnaligned(fromByteOffset: hdr + 4, as: Int64.self)) : i32(hdr + 4)
                    if len > 0, ok(hdr + hl, len, e), let mm = mesh(hdr + hl, hdr + hl + len) { out.append(mm) }
                    i = hdr + hl + max(0, len)
                } else { i = u + 16 }
            }
            return out
        }

        /// ON_Mesh: vertex and face counts, then (after some header values) the face array and the
        /// compressed vertex array. The face array is found by the size the vertex array must have.
        func mesh(_ s: Int, _ e: Int) -> ([SIMD3<Float>], [UInt32])? {
            guard ok(s, 9, e), u8(s) >> 4 == 3 else { return nil }
            let vc = i32(s + 1), fc = i32(s + 5)
            guard vc > 2, fc > 0, vc < 50_000_000, fc < 50_000_000 else { return nil }
            var i = s + 9
            var isz = 0
            let limit = min(e, s + 4000)
            while i + 4 <= limit {
                let k = i32(i)
                if k == 1 || k == 2 || k == 4 {
                    let after = i + 4 + fc * 4 * k
                    if ok(after, 4, e) && i32(after) == vc * 12 { isz = k; break }
                }
                i += 1
            }
            guard isz > 0 else { return nil }
            let fs = i + 4
            var faces: [UInt32] = []
            faces.reserveCapacity(fc * 6)
            for f in 0..<fc {
                let b = fs + f * 4 * isz
                var q = [UInt32](repeating: 0, count: 4)
                for j in 0..<4 {
                    switch isz {
                    case 1: q[j] = UInt32(u8(b + j))
                    case 2: q[j] = UInt32(raw.loadUnaligned(fromByteOffset: b + j * 2, as: UInt16.self))
                    default: q[j] = u32(b + j * 4)
                    }
                }
                if q[0] >= vc || q[1] >= vc || q[2] >= vc || q[3] >= vc { continue }
                faces += [q[0], q[1], q[2]]
                if q[2] != q[3] { faces += [q[0], q[2], q[3]] }
            }
            // compressed buffer: size, crc, method, then (method 1) a chunk with a zlib stream
            var c = fs + fc * 4 * isz
            guard ok(c, 9, e) else { return nil }
            let size = i32(c), method = u8(c + 8)
            c += 9
            var v = [SIMD3<Float>](repeating: .zero, count: vc)
            let ok3: Bool = v.withUnsafeMutableBytes { dst in
                guard size == vc * 12, let d = dst.baseAddress else { return false }
                if method == 0 {
                    guard self.ok(c, size, e) else { return false }
                    for k in 0..<vc {
                        let b = c + k * 12
                        dst.storeBytes(of: raw.loadUnaligned(fromByteOffset: b, as: Float.self), toByteOffset: k * 16, as: Float.self)
                        dst.storeBytes(of: raw.loadUnaligned(fromByteOffset: b + 4, as: Float.self), toByteOffset: k * 16 + 4, as: Float.self)
                        dst.storeBytes(of: raw.loadUnaligned(fromByteOffset: b + 8, as: Float.self), toByteOffset: k * 16 + 8, as: Float.self)
                    }
                    return true
                }
                guard let ch = chunks(c, e).first, !ch.isShort else { return false }
                let tmp = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 4)
                defer { tmp.deallocate() }
                guard Inflate.zlib(UnsafeRawBufferPointer(rebasing: raw[ch.start..<ch.end]), size: size, into: tmp) else { return false }
                for k in 0..<vc {
                    for j in 0..<3 { (d + k * 16 + j * 4).storeBytes(of: tmp.load(fromByteOffset: k * 12 + j * 4, as: Float.self), as: Float.self) }
                }
                return true
            }
            guard ok3 else { return nil }
            return (v, faces)
        }
    }
}

// MARK: - NURBS

enum Nurbs {
    /// Point (homogeneous) at t with de Boor's algorithm; knots in openNURBS form (no end knots).
    static func point4(order: Int, knots: [Double], cv: [SIMD4<Double>], t: Double) -> SIMD4<Double> {
        let deg = order - 1
        let n = cv.count
        // span: knots[span - 1] <= t < knots[span] with full knot vector = [k0] + knots + [kn]
        var k = [knots[0]] + knots + [knots[knots.count - 1]]
        if k.count != n + order { k = knots }
        var span = deg
        while span < n - 1 && t >= k[span + 1] { span += 1 }
        // control points are stored homogeneous (x·w, y·w, z·w, w), as openNURBS keeps them
        var d = (0...deg).map { j in cv[min(n - 1, max(0, j + span - deg))] }
        if deg > 0 {
            for r in 1...deg {
                for j in stride(from: deg, through: r, by: -1) {
                    let i = j + span - deg
                    let den = k[i + deg - r + 1] - k[i]
                    let a = den == 0 ? 0 : (t - k[i]) / den
                    d[j] = d[j - 1] * (1 - a) + d[j] * a
                }
            }
        }
        return d[deg]
    }

    /// The curve as a polyline: one point per control point for degree 1, else several per span.
    static func tessellate(order: Int, knots: [Double], cv: [SIMD4<Double>]) -> [SIMD3<Double>] {
        guard cv.count >= order, knots.count == order + cv.count - 2 else { return [] }
        func proj(_ h: SIMD4<Double>) -> SIMD3<Double> { h.w == 0 ? SIMD3(h.x, h.y, h.z) : SIMD3(h.x, h.y, h.z) / h.w }
        let deg = order - 1
        let t0 = knots[deg - 1], t1 = knots[knots.count - deg]
        if deg == 1 { return cv.map(proj) }
        var params: [Double] = []
        // about 10 points per span, at most ~400 per curve: dense edges stay light to draw
        let spans = max(1, cv.count - deg)
        let per = max(1, min(deg == 2 ? 8 : 10, 400 / spans))
        for s in (deg - 1)..<(knots.count - deg) {
            let a = knots[s], b = knots[s + 1]
            if b <= a { continue }
            for j in 0..<per { params.append(a + (b - a) * Double(j) / Double(per)) }
        }
        params.append(t1)
        if params.count < 2 { params = [t0, t1] }
        return params.map { t in proj(point4(order: order, knots: knots, cv: cv, t: min(max(t, t0), t1))) }
    }
}
