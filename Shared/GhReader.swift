import CoreGraphics
import Foundation

/// A Grasshopper definition as boxes and wires, read from .gh (deflated GH_IO binary archive) and
/// .ghx (the same archive as XML). Nothing is solved: the picture is the canvas as saved.
final class GhGraph {
    enum Kind { case component, param, group, scribble, panel, slider, other }

    struct Port { var id: String; var name: String; var rect: CGRect }

    struct Node {
        var kind: Kind
        var rect: CGRect
        var title: String
        var text = ""
        var inputs: [Port] = []
        var outputs: [Port] = []
        var color: (CGFloat, CGFloat, CGFloat, CGFloat)?
        var members: [String] = []
        var id = ""
        var disabled = false
    }

    var name = ""
    var format = "Grasshopper"
    var saved = ""
    var nodes: [Node] = []
    /// From output anchor to input anchor, canvas coordinates (y down as in Grasshopper).
    var wires: [(CGPoint, CGPoint)] = []
    var plugins: [String] = []
    var bounds = CGRect.zero
    var components = 0
    var params = 0
}

/// The archive tree both formats share.
final class GhChunk {
    var name: String
    var index: Int
    var items: [(name: String, index: Int, value: GhValue)] = []
    var chunks: [GhChunk] = []
    init(_ name: String, _ index: Int) { self.name = name; self.index = index }

    func item(_ n: String) -> GhValue? { items.first { $0.name == n }?.value }
    func all(_ n: String) -> [GhValue] { items.filter { $0.name == n }.map { $0.value } }
    func chunk(_ n: String) -> GhChunk? { chunks.first { $0.name == n } }
    func chunks(_ n: String) -> [GhChunk] { chunks.filter { $0.name == n } }
}

enum GhValue {
    case bool(Bool), int(Int), double(Double), text(String), guid(String)
    case rect(CGRect), point(CGPoint), color(CGFloat, CGFloat, CGFloat, CGFloat), version(String), other

    var string: String? {
        switch self {
        case .text(let s), .guid(let s), .version(let s): return s
        case .int(let i): return String(i)
        case .double(let d): return Fmt.n(d, 3)
        case .bool(let b): return b ? "true" : "false"
        default: return nil
        }
    }
    var rect: CGRect? { if case .rect(let r) = self { return r }; return nil }
    var bool: Bool? { if case .bool(let b) = self { return b }; return nil }
}

enum GhReader {
    struct Bad: LocalizedError {
        var errorDescription: String? { Lang.t("Not a Grasshopper file this preview can read.", "Keine Grasshopper-Datei, die diese Vorschau lesen kann.") }
    }

    static func read(_ data: Data, name: String) throws -> GhGraph {
        let root: GhChunk
        if name.lowercased().hasSuffix(".ghx") || data.prefix(64).contains(UInt8(ascii: "<")) && data.prefix(400).range(of: Data("<Archive".utf8)) != nil {
            guard let r = XmlArchive.parse(data) else { throw Bad() }
            root = r
        } else {
            guard let raw = data.withUnsafeBytes({ Inflate.raw($0) }) else { throw Bad() }
            var b = BinArchive(data: raw)
            guard let r = raw.withUnsafeBytes({ b.chunk($0, depth: 0) }) else { throw Bad() }
            root = r
        }
        guard let def = root.chunk("Definition") else { throw Bad() }
        let g = GhGraph()
        g.name = name
        g.format = name.lowercased().hasSuffix(".ghx") ? "Grasshopper GHX" : "Grasshopper"
        build(def, g)
        return g
    }

    // MARK: - graph

    private static func build(_ def: GhChunk, _ g: GhGraph) {
        if let libs = def.chunk("GHALibraries") {
            for l in libs.chunks("Library") {
                let n = l.item("Name")?.string ?? ""
                let v = l.item("Version")?.string ?? ""
                if n == "Grasshopper" { g.saved = "Grasshopper " + v; continue }
                if !n.isEmpty { g.plugins.append(v.isEmpty ? n : n + " " + v) }
            }
        }
        var outAnchor: [String: CGPoint] = [:]
        var sources: [(String, CGPoint)] = []   // source id, input anchor
        guard let objs = def.chunk("DefinitionObjects") else { return }
        for o in objs.chunks("Object") {
            guard let c = o.chunk("Container") else { continue }
            let typeName = o.item("Name")?.string ?? c.item("Name")?.string ?? ""
            let nick = c.item("NickName")?.string ?? typeName
            let id = c.item("InstanceGuid")?.string ?? ""
            let bounds = c.chunk("Attributes")?.item("Bounds")?.rect ?? .zero
            var n = GhGraph.Node(kind: .other, rect: bounds, title: nick)
            n.id = id
            n.disabled = c.item("Enabled")?.bool == false
            let ins = c.chunks("param_input"), outs = c.chunks("param_output")
            if typeName == "Group" {
                n.kind = .group
                n.members = c.all("ID").compactMap { $0.string }
                if case .color(let r, let gg, let b, let a)? = c.item("Colour") { n.color = (r, gg, b, a) }
            } else if typeName == "Scribble" {
                n.kind = .scribble
                n.text = c.item("Text")?.string ?? ""
            } else if typeName == "Panel" {
                n.kind = .panel
                n.text = c.item("UserText")?.string ?? ""
                if case .color(let r, let gg, let b, let a)? = c.chunk("Attributes")?.item("Colour") ?? c.item("Colour") { n.color = (r, gg, b, a) }
            } else if let s = c.chunk("Slider") {
                n.kind = .slider
                n.text = s.item("Value")?.string ?? ""
            } else if !ins.isEmpty || !outs.isEmpty {
                n.kind = .component
                g.components += 1
            } else {
                n.kind = .param
                g.params += 1
            }
            for (list, isIn) in [(ins, true), (outs, false)] {
                for p in list.sorted(by: { $0.index < $1.index }) {
                    let pr = p.chunk("Attributes")?.item("Bounds")?.rect ?? .zero
                    let port = GhGraph.Port(id: p.item("InstanceGuid")?.string ?? "", name: p.item("NickName")?.string ?? "", rect: pr)
                    if isIn {
                        n.inputs.append(port)
                        let anchor = CGPoint(x: pr.minX, y: pr.midY)
                        for s in p.all("Source") { if let sid = s.string { sources.append((sid, anchor)) } }
                    } else {
                        n.outputs.append(port)
                        outAnchor[port.id] = CGPoint(x: pr.maxX, y: pr.midY)
                    }
                }
            }
            if n.kind != .component && n.kind != .group && n.kind != .scribble {
                outAnchor[id] = CGPoint(x: bounds.maxX, y: bounds.midY)
                for s in c.all("Source") { if let sid = s.string { sources.append((sid, CGPoint(x: bounds.minX, y: bounds.midY))) } }
            }
            g.nodes.append(n)
        }
        for (sid, to) in sources { if let from = outAnchor[sid] { g.wires.append((from, to)) } }
        // groups: around their members
        var rectById: [String: CGRect] = [:]
        for n in g.nodes where !n.id.isEmpty { rectById[n.id] = n.rect }
        for i in 0..<g.nodes.count where g.nodes[i].kind == .group {
            var r = CGRect.null
            for m in g.nodes[i].members { if let mr = rectById[m], !mr.isEmpty { r = r.union(mr) } }
            if !r.isNull { g.nodes[i].rect = r.insetBy(dx: -8, dy: -8); rectById[g.nodes[i].id] = g.nodes[i].rect }
        }
        // groups of groups, once more
        for i in 0..<g.nodes.count where g.nodes[i].kind == .group {
            var r = g.nodes[i].rect
            for m in g.nodes[i].members { if let mr = rectById[m], !mr.isEmpty { r = r.union(mr.insetBy(dx: -6, dy: -6)) } }
            g.nodes[i].rect = r
        }
        var b = CGRect.null
        for n in g.nodes where n.rect.width > 0 { b = b.union(n.rect) }
        g.bounds = b.isNull ? CGRect(x: 0, y: 0, width: 100, height: 100) : b
    }

    // MARK: - binary archive (GH_IO): name, index, then items and chunks, little endian

    private struct BinArchive {
        let data: Data
        var i = 0

        static let sizes: [Int: Int] = [1: 1, 2: 1, 3: 4, 4: 8, 5: 4, 6: 8, 7: 16, 8: 8, 9: 16, 30: 8, 31: 8, 32: 8, 33: 8,
                                        34: 16, 35: 16, 36: 4, 50: 16, 51: 24, 52: 32, 60: 16, 61: 32, 70: 48, 71: 48, 72: 72, 80: 12]

        mutating func chunk(_ p: UnsafeRawBufferPointer, depth: Int) -> GhChunk? {
            guard depth < 64, let name = str(p), let index = i32(p), let ni = i32(p), let nc = i32(p), ni >= 0, nc >= 0 else { return nil }
            let c = GhChunk(name, index)
            for _ in 0..<ni {
                guard let n = str(p), let ix = i32(p), let t = i32(p), let v = value(p, t) else { return nil }
                c.items.append((n, ix, v))
            }
            for _ in 0..<nc {
                guard let sub = chunk(p, depth: depth + 1) else { return nil }
                c.chunks.append(sub)
            }
            return c
        }

        mutating func value(_ p: UnsafeRawBufferPointer, _ t: Int) -> GhValue? {
            switch t {
            case 1: guard i < p.count else { return nil }; defer { i += 1 }; return .bool(p[i] != 0)
            case 3: return i32(p).map { .int($0) }
            case 5: guard i + 4 <= p.count else { return nil }; defer { i += 4 }; return .double(Double(p.loadUnaligned(fromByteOffset: i, as: Float.self)))
            case 6: guard i + 8 <= p.count else { return nil }; defer { i += 8 }; return .double(p.loadUnaligned(fromByteOffset: i, as: Double.self))
            case 9:
                guard i + 16 <= p.count else { return nil }
                defer { i += 16 }
                return .guid(guid(p, i))
            case 10: return str(p).map { .text($0) }
            case 20, 21, 37:
                guard let n = i32(p), n >= 0 else { return nil }
                let len = t == 21 ? n * 8 : n
                guard i + len <= p.count else { return nil }
                i += len
                return .other
            case 35:
                guard i + 16 <= p.count else { return nil }
                defer { i += 16 }
                let f = (0..<4).map { CGFloat(p.loadUnaligned(fromByteOffset: i + $0 * 4, as: Float.self)) }
                return .rect(CGRect(x: f[0], y: f[1], width: f[2], height: f[3]))
            case 31:
                guard i + 8 <= p.count else { return nil }
                defer { i += 8 }
                return .point(CGPoint(x: CGFloat(p.loadUnaligned(fromByteOffset: i, as: Float.self)), y: CGFloat(p.loadUnaligned(fromByteOffset: i + 4, as: Float.self))))
            case 36:
                guard i + 4 <= p.count else { return nil }
                defer { i += 4 }
                // System.Drawing.Color.ToArgb as Int32: B G R A in memory
                return .color(CGFloat(p[i + 2]) / 255, CGFloat(p[i + 1]) / 255, CGFloat(p[i]) / 255, CGFloat(p[i + 3]) / 255)
            case 80:
                guard i + 12 <= p.count else { return nil }
                defer { i += 12 }
                return .version((0..<3).map { String(p.loadUnaligned(fromByteOffset: i + $0 * 4, as: Int32.self)) }.joined(separator: "."))
            default:
                guard let s = BinArchive.sizes[t], i + s <= p.count else { return nil }
                i += s
                return .other
            }
        }

        mutating func i32(_ p: UnsafeRawBufferPointer) -> Int? {
            guard i + 4 <= p.count else { return nil }
            defer { i += 4 }
            return Int(p.loadUnaligned(fromByteOffset: i, as: Int32.self))
        }

        /// .NET string: 7-bit encoded length, UTF-8 bytes.
        mutating func str(_ p: UnsafeRawBufferPointer) -> String? {
            var n = 0, shift = 0
            while true {
                guard i < p.count, shift < 35 else { return nil }
                let b = p[i]; i += 1
                n |= Int(b & 0x7F) << shift; shift += 7
                if b < 0x80 { break }
            }
            guard i + n <= p.count else { return nil }
            defer { i += n }
            return String(decoding: UnsafeRawBufferPointer(rebasing: p[i..<(i + n)]), as: UTF8.self)
        }

        func guid(_ p: UnsafeRawBufferPointer, _ o: Int) -> String {
            // .NET Guid bytes: Data1..3 little endian, then 8 bytes; same text as in .ghx
            let b = (0..<16).map { p[o + $0] }
            let order = [3, 2, 1, 0, -1, 5, 4, -1, 7, 6, -1, 8, 9, -1, 10, 11, 12, 13, 14, 15]
            return order.map { $0 < 0 ? "-" : String(format: "%02x", b[$0]) }.joined()
        }
    }

    // MARK: - XML archive (.ghx)

    private final class XmlArchive: NSObject, XMLParserDelegate {
        var stack: [GhChunk] = []
        var root: GhChunk?
        var item: (name: String, index: Int, type: Int)?
        var fields: [String: String] = [:]
        var text = ""
        var field: String?

        static func parse(_ data: Data) -> GhChunk? {
            let x = XmlArchive()
            let p = XMLParser(data: data)
            p.delegate = x
            p.shouldResolveExternalEntities = false
            _ = p.parse()
            return x.root
        }

        func parser(_ parser: XMLParser, didStartElement el: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String] = [:]) {
            switch el {
            case "Archive", "chunk":
                let c = GhChunk(a["name"] ?? "", Int(a["index"] ?? "") ?? -1)
                stack.last?.chunks.append(c)
                if root == nil { root = c }
                stack.append(c)
            case "item":
                item = (a["name"] ?? "", Int(a["index"] ?? "") ?? -1, Int(a["type_code"] ?? "") ?? 0)
                fields = [:]; text = ""; field = nil
            default:
                if item != nil { field = el; text = "" }
            }
        }

        func parser(_ parser: XMLParser, foundCharacters s: String) {
            // bitmaps and byte arrays can be large: their text is not needed
            if let t = item?.type, t == 20 || t == 21 || t == 37 { return }
            if item != nil { text += s }
        }

        func parser(_ parser: XMLParser, didEndElement el: String, namespaceURI: String?, qualifiedName: String?) {
            switch el {
            case "Archive", "chunk": _ = stack.popLast()
            case "item":
                guard let it = item else { return }
                stack.last?.items.append((it.name, it.index, value(it.type, text, fields)))
                item = nil
            default:
                if item != nil, let f = field { fields[f] = text.trimmingCharacters(in: .whitespacesAndNewlines); field = nil; text = "" }
            }
        }

        func value(_ t: Int, _ s: String, _ f: [String: String]) -> GhValue {
            let v = s.trimmingCharacters(in: .whitespacesAndNewlines)
            func d(_ k: String) -> CGFloat { CGFloat(Double(f[k] ?? "") ?? 0) }
            switch t {
            case 1: return .bool(v.lowercased() == "true")
            case 3, 4: return .int(Int(v) ?? 0)
            case 5, 6: return .double(Double(v) ?? 0)
            case 9: return .guid(v.lowercased())
            case 10: return .text(s)
            case 35: return .rect(CGRect(x: d("X"), y: d("Y"), width: d("W"), height: d("H")))
            case 31: return .point(CGPoint(x: d("X"), y: d("Y")))
            case 36:
                let p = (f["ARGB"] ?? v).split(separator: ";").map { CGFloat(Double($0) ?? 0) / 255 }
                return p.count == 4 ? .color(p[1], p[2], p[3], p[0]) : .other
            case 80: return .version([f["Major"] ?? "0", f["Minor"] ?? "0", f["Revision"] ?? "0"].joined(separator: "."))
            default: return .other
            }
        }
    }
}
