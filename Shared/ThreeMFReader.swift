import Foundation
import simd

/// 3MF models (the slicer project format: Bambu, Orca, Prusa, Cura, Windows): meshes of every build
/// item with their component and item transforms, also across the files Bambu splits objects into.
/// A tag scanner over the XML instead of XMLParser: vertices and triangles are millions of tags.
enum ThreeMFReader {
    struct NoModel: LocalizedError {
        var errorDescription: String? { Lang.t("This 3MF file holds no model.", "Diese 3MF-Datei enthält kein Modell.") }
    }

    struct TooLarge: LocalizedError {
        let bytes: Int
        var errorDescription: String? {
            let gb = String(format: "%.1f", Double(bytes) / 1e9)
            return Lang.t("The model in this 3MF file is \(gb) GB unpacked: too large for the preview (at most 1 GB).",
                          "Das Modell in dieser 3MF-Datei ist entpackt \(gb) GB groß: zu groß für die Vorschau (höchstens 1 GB).")
        }
    }

    final class Part {
        var verts: [SIMD3<Float>] = []
        var tris: [UInt32] = []
        var components: [(path: String?, id: String, m: simd_float4x4)] = []
    }

    static let colors: [SIMD3<Float>] = [
        SIMD3<Float>(0.36, 0.56, 0.86), SIMD3<Float>(0.92, 0.55, 0.25), SIMD3<Float>(0.35, 0.70, 0.45),
        SIMD3<Float>(0.80, 0.38, 0.55), SIMD3<Float>(0.55, 0.50, 0.85), SIMD3<Float>(0.85, 0.75, 0.30),
        SIMD3<Float>(0.30, 0.70, 0.75),
    ]

    static func read(_ zip: Zip, name: String) throws -> Model3D {
        let main = rootModel(zip)
        if let e = zip.entry(main), e.size > 1 << 30 { throw TooLarge(bytes: e.size) }
        var files: [String: [String: Part]] = [:]
        var build: [(path: String?, id: String, m: simd_float4x4)] = []
        var unit = "millimeter"
        func parts(_ path: String) -> [String: Part] {
            if let f = files[path] { return f }
            files[path] = [:]
            guard let d = zip.read(path) else { return [:] }
            let r = scan(d, wantBuild: path == main)
            files[path] = r.parts
            if path == main { build = r.build; unit = r.unit ?? unit }
            return r.parts
        }
        _ = parts(main)
        let m = Model3D()
        m.name = name
        m.format = "3MF"
        m.units = unit == "millimeter" ? "mm" : unit
        var objects = 0
        func add(_ path: String, _ id: String, _ t: simd_float4x4, color: UInt16, depth: Int) {
            guard depth < 16, let p = parts(path)[id] else { return }
            if !p.tris.isEmpty {
                let v = p.verts.map { q -> SIMD3<Float> in let r = t * SIMD4<Float>(q, 1); return SIMD3(r.x, r.y, r.z) }
                m.addMesh(v, p.tris, color: color)
            }
            for c in p.components { add(c.path ?? path, c.id, t * c.m, color: color, depth: depth + 1) }
        }
        for (k, item) in build.enumerated() {
            objects += 1
            add(item.path ?? main, item.id, item.m, color: m.color(colors[k % colors.count]), depth: 0)
        }
        guard !m.isEmpty else { throw NoModel() }
        m.finish()
        let n = m.tris.count / 3
        m.detail = Lang.t("\(objects) object\(objects == 1 ? "" : "s"), \(n.formatted()) triangles",
                          "\(objects) Objekt\(objects == 1 ? "" : "e"), \(n.formatted()) Dreiecke")
        return m
    }

    /// The model the package relationships name, else 3D/3dmodel.model.
    static func rootModel(_ zip: Zip) -> String {
        if let rels = zip.read("_rels/.rels") {
            let s = String(decoding: rels, as: UTF8.self)
            for r in s.components(separatedBy: "<Relationship").dropFirst() where r.contains("3dmodel") {
                if let t = attribute("Target", in: r) { return t.hasPrefix("/") ? String(t.dropFirst()) : t }
            }
        }
        return zip.entries.first { $0.name.lowercased().hasSuffix(".model") && $0.name.hasPrefix("3D/") && !$0.name.contains("/Objects/") }?.name ?? "3D/3dmodel.model"
    }

    static func attribute(_ key: String, in s: String) -> String? {
        guard let r = s.range(of: key + "=\"") else { return nil }
        let rest = s[r.upperBound...]
        guard let e = rest.firstIndex(of: "\"") else { return nil }
        return String(rest[..<e])
    }

    /// 3MF row-vector matrix "m00 m01 m02 m10 m11 m12 m20 m21 m22 m30 m31 m32" as a column matrix.
    static func matrix(_ s: String?) -> simd_float4x4 {
        guard let s else { return matrix_identity_float4x4 }
        let v = s.split(separator: " ").compactMap { Float($0) }
        guard v.count == 12 else { return matrix_identity_float4x4 }
        return simd_float4x4(SIMD4(v[0], v[1], v[2], 0), SIMD4(v[3], v[4], v[5], 0),
                             SIMD4(v[6], v[7], v[8], 0), SIMD4(v[9], v[10], v[11], 1))
    }

    struct Scan {
        var parts: [String: Part] = [:]
        var build: [(path: String?, id: String, m: simd_float4x4)] = []
        var unit: String?
    }

    static func scan(_ d: Data, wantBuild: Bool) -> Scan {
        var r = Scan()
        d.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let b = raw.bindMemory(to: UInt8.self)
            let n = b.count
            var cur: Part?
            var i = 0
            // the attributes of one tag, between a and e
            func attr(_ name: StaticString, _ a: Int, _ e: Int) -> Substring? {
                let key = UnsafeBufferPointer(start: name.utf8Start, count: name.utf8CodeUnitCount)
                var k = a
                while k < e {
                    // find name="
                    if b[k] == key[0], k + key.count + 1 < e, (k == a || b[k - 1] == 32 || b[k - 1] == 9 || b[k - 1] == 10 || b[k - 1] == 13 || b[k - 1] == 58) {
                        var ok = true
                        for j in 0..<key.count where b[k + j] != key[j] { ok = false; break }
                        if ok && b[k + key.count] == 61 && b[k + key.count + 1] == 34 {
                            let s = k + key.count + 2
                            var t = s
                            while t < e && b[t] != 34 { t += 1 }
                            return Substring(String(decoding: UnsafeBufferPointer(rebasing: b[s..<t]), as: UTF8.self))
                        }
                    }
                    k += 1
                }
                return nil
            }
            func num(_ name: StaticString, _ a: Int, _ e: Int) -> Float {
                guard let s = attr(name, a, e) else { return 0 }
                return Float(s) ?? 0
            }
            while i < n {
                guard b[i] == 60 else { i += 1; continue }   // <
                var a = i + 1
                if a < n && (b[a] == 47 || b[a] == 63 || b[a] == 33) { i = a; continue }   // </ <? <!
                // tag name without a namespace prefix
                var e = a
                while e < n && b[e] != 32 && b[e] != 62 && b[e] != 47 && b[e] != 9 && b[e] != 10 && b[e] != 13 { if b[e] == 58 { a = e + 1 }; e += 1 }
                let nameEnd = e
                while e < n && b[e] != 62 { e += 1 }
                let len = nameEnd - a
                @inline(__always) func isTag(_ t: StaticString) -> Bool {
                    guard len == t.utf8CodeUnitCount else { return false }
                    let p = t.utf8Start
                    for j in 0..<len where b[a + j] != p[j] { return false }
                    return true
                }
                if isTag("vertex"), let p = cur {
                    p.verts.append(SIMD3(num("x", nameEnd, e), num("y", nameEnd, e), num("z", nameEnd, e)))
                } else if isTag("triangle"), let p = cur {
                    let v1 = UInt32(attr("v1", nameEnd, e) ?? "") ?? 0, v2 = UInt32(attr("v2", nameEnd, e) ?? "") ?? 0, v3 = UInt32(attr("v3", nameEnd, e) ?? "") ?? 0
                    let c = UInt32(p.verts.count)
                    if v1 < c && v2 < c && v3 < c { p.tris += [v1, v2, v3] }
                } else if isTag("object") {
                    let p = Part()
                    r.parts[String(attr("id", nameEnd, e) ?? "")] = p
                    cur = p
                } else if isTag("component"), let p = cur {
                    let path = attr("path", nameEnd, e).map { $0.hasPrefix("/") ? String($0.dropFirst()) : String($0) }
                    p.components.append((path, String(attr("objectid", nameEnd, e) ?? ""), matrix(attr("transform", nameEnd, e).map(String.init))))
                } else if isTag("item"), wantBuild {
                    let path = attr("path", nameEnd, e).map { $0.hasPrefix("/") ? String($0.dropFirst()) : String($0) }
                    if attr("printable", nameEnd, e) != "0" {
                        r.build.append((path, String(attr("objectid", nameEnd, e) ?? ""), matrix(attr("transform", nameEnd, e).map(String.init))))
                    }
                } else if isTag("model") {
                    r.unit = attr("unit", nameEnd, e).map(String.init)
                }
                i = e + 1
            }
        }
        return r
    }
}
