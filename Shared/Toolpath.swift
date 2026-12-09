import Foundation
import simd

/// A machine program read into straight segments, whatever the format.
///
/// The readers (`GcodeReader`, `HpglReader`, `RobotReaders`) only call `add`, `marker` and set a few
/// header values; `finish` works out layers, sizes and lengths for all of them in the same way.
final class Toolpath {
    enum Role: UInt8 { case unknown = 0, wall, infill, skin, skirt, support }

    /// What the machine does along a working move: drives the words in the info lines.
    enum Process { case print, cut, plot, robot }

    var name = ""
    var format = "G-code"
    var machine = ""
    var process = Process.print
    /// No layer markers and no clear layers: the slider walks through the program instead.
    var stepMode = false

    // segments: from a[i] to b[i]
    var a: [SIMD3<Float>] = []
    var b: [SIMD3<Float>] = []
    /// Working move: extrudes, cuts, draws (pen down) or is a linear robot move.
    var isPrint: [Bool] = []
    /// G1 / G2 / G3 (not G0): used to tell cuts from rapids when nothing extrudes.
    var isFeed: [Bool] = []
    var layer: [Int32] = []
    var role: [UInt8] = []

    var layerCount = 0
    /// Highest point printed in each layer (in step mode: the height at the end of the step).
    var layerTop: [Float] = []
    var minP = SIMD3<Float>(repeating: 0)
    var maxP = SIMD3<Float>(repeating: 0)

    var lines = 0
    var moves = 0
    var printMoves = 0
    var printLength = 0.0
    var travelLength = 0.0
    var seconds = 0.0
    var fileSeconds: Double?
    var headerLayers: Int?
    var eTotal = 0.0
    var nozzleTemp: Double?
    var bedTemp: Double?
    var fan: Double?
    var spindle: Double?
    var tools = Set<Int>()
    var badNumbers = 0
    var belowZero = 0
    var tilted = false
    /// Moves to positions the file names but does not spell out (KUKA .dat points, joint moves).
    var unresolved = 0
    /// Lines that end with LF only (the Weber control needs CR LF), bytes above ASCII.
    var lfOnlyLines = 0
    var nonAsciiBytes = 0

    // state the readers share
    var currentRole = Role.unknown
    private var markerIndex: Int32 = -1
    private var lastMarker = Int.min
    private(set) var markerCount = 0

    var segmentCount: Int { a.count }

    func marker(_ value: Int) {
        if value != lastMarker { lastMarker = value; markerIndex += 1; markerCount += 1 }
    }

    /// Adds one straight move. `feed` in mm/min (0 = unknown, no time).
    func add(_ from: SIMD3<Double>, _ to: SIMD3<Double>, print pr: Bool, feedMove: Bool, feed: Double, e: Double = 0) {
        let d = to - from
        let len = (d * d).sum().squareRoot()
        if len < 1e-9 || !len.isFinite { return }
        a.append(SIMD3<Float>(Float(from.x), Float(from.y), Float(from.z)))
        b.append(SIMD3<Float>(Float(to.x), Float(to.y), Float(to.z)))
        isPrint.append(pr)
        isFeed.append(feedMove)
        layer.append(max(markerIndex, 0))
        role.append(currentRole.rawValue)
        moves += 1
        if pr { eTotal += e }
        if feed > 0 { seconds += len / feed * 60 }
    }

    // MARK: - Loading

    enum Kind: CaseIterable { case gcode, hpgl, krl, rapid, urscript, apt }

    static let extensions: [Kind: [String]] = [
        .gcode: ["dxr", "gcode", "gco", "g", "gc", "nc", "ngc", "nc1", "tap", "cnc", "mpf", "spf", "eia", "din", "ncc"],
        .hpgl: ["plt", "hpgl", "hpg", "hgl", "pltt"],
        .krl: ["src"],
        .rapid: ["mod", "modx", "prg"],
        .urscript: ["script", "urscript", "urp_script"],
        .apt: ["cls", "apt", "aptsource", "cl", "cldata"],
    ]

    struct NotAToolpath: LocalizedError {
        var errorDescription: String? { Lang.t("This file holds no machine moves.", "Diese Datei enthält keine Maschinenbewegungen.") }
    }

    /// Name of the own format (from the formats folder) that read this file, if any.
    var customFormat: String?

    static func load(url: URL) throws -> Toolpath {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let ext = url.pathExtension.lowercased()
        // wrapped G-code (Shared/Packages.swift): .gcode.3mf, .ufp, .bgcode, .gx, .gcode.gz
        if ext == "3mf" || Packages.extensions.contains(ext) {
            guard let u = Packages.gcode(data, ext: ext) else { throw NotAToolpath() }
            return try unwrapped(u, name: url.lastPathComponent)
        }
        // an own format for this ending comes first, also over the built-in ones; one from the server
        // only for endings no built-in reader knows
        let builtIn = extensions.values.contains { $0.contains(ext) }
        if let cf = CustomFormat.format(for: ext) ?? (builtIn ? nil : CustomFormat.serverFormat(for: ext)) {
            let p = Toolpath()
            p.name = url.lastPathComponent
            if let r = cf.reader, let k = Kind(name: r) {
                data.withUnsafeBytes { raw in read(k, raw.bindMemory(to: UInt8.self), into: p) }
            } else {
                cf.read(String(decoding: data, as: UTF8.self), into: p)
            }
            p.format = cf.name
            switch cf.process?.lowercased() {
            case "cut": p.process = .cut
            case "plot": p.process = .plot
            case "robot": p.process = .robot
            case "print": p.process = .print
            default: break
            }
            p.customFormat = cf.name
            if p.segmentCount > 0 { p.finish() }
            return p
        }
        let first = Kind.allCases.first { extensions[$0]?.contains(ext) == true }
        // the extension decides first; content sniffing for the rest and as a fallback
        var order: [Kind] = []
        if let f = first { order.append(f) }
        for k in sniff(data) where !order.contains(k) { order.append(k) }
        for k in Kind.allCases where !order.contains(k) { order.append(k) }
        var best: Toolpath?
        for k in order {
            let p = Toolpath()
            p.name = url.lastPathComponent
            data.withUnsafeBytes { raw in read(k, raw.bindMemory(to: UInt8.self), into: p) }
            if p.segmentCount > 0 { best = p; break }
            if best == nil, k == first { best = p }
        }
        // nothing found (a music .mod, a LaTeX .cls): let Quick Look fall back to its own preview
        guard let p = best, p.segmentCount > 0 else { throw NotAToolpath() }
        p.finish()
        if ext == "dxr" { p.format = "Weber DXR" }
        return p
    }

    static func unwrapped(_ u: Packages.Unwrapped, name: String) throws -> Toolpath {
        let p = Toolpath()
        p.name = name
        u.gcode.withUnsafeBytes { raw in read(.gcode, raw.bindMemory(to: UInt8.self), into: p) }
        guard p.segmentCount > 0 else { throw NotAToolpath() }
        p.finish()
        p.format = u.note.isEmpty ? u.format : u.format + ", " + u.note
        return p
    }

    static func read(_ k: Kind, _ bytes: UnsafeBufferPointer<UInt8>, into p: Toolpath) {
        switch k {
        case .gcode: GcodeReader.read(bytes, into: p)
        case .hpgl: HpglReader.read(bytes, into: p)
        case .krl: RobotReaders.krl(bytes, into: p)
        case .rapid: RobotReaders.rapid(bytes, into: p)
        case .urscript: RobotReaders.urscript(bytes, into: p)
        case .apt: RobotReaders.apt(bytes, into: p)
        }
        if k == .gcode {
            var lf = 0, high = 0, prev: UInt8 = 0
            for c in bytes { if c == 10 && prev != 13 { lf += 1 } else if c > 126 { high += 1 }; prev = c }
            p.lfOnlyLines = lf
            p.nonAsciiBytes = high
        }
    }

    /// Guesses the format from the first few kilobytes.
    static func sniff(_ data: Data) -> [Kind] {
        let head = String(decoding: data.prefix(16_384), as: UTF8.self)
        let up = head.uppercased()
        var r: [Kind] = []
        if up.contains("MODULE ") && (up.contains("MOVEL") || up.contains("MOVEJ") || up.contains("ROBTARGET")) { r.append(.rapid) }
        if up.contains("DEF ") && (up.contains("LIN {") || up.contains("PTP {") || up.contains("$VEL")) { r.append(.krl) }
        if head.contains("movel(") || head.contains("movej(") || head.contains("movep(") { r.append(.urscript) }
        if up.contains("GOTO/") || up.contains("GOTO /") { r.append(.apt) }
        if up.range(of: #"(^|;|\n)\s*(IN|PU|PD|PA|SP)\s*-?\d*[,;]"#, options: .regularExpression) != nil { r.append(.hpgl) }
        if up.range(of: #"(^|\n)\s*(N\d+\s*)?G0?[0123]\b"#, options: .regularExpression) != nil { r.append(.gcode) }
        return r
    }

    // MARK: - Finish

    func finish() {
        // nothing extrudes, but there are feed moves: a milling (or cutting) program
        if process == .print && !isPrint.contains(true) && isFeed.contains(true) {
            process = .cut
            for i in 0..<isPrint.count { isPrint[i] = isFeed[i] }
        }
        if process == .cut || process == .plot { stepMode = markerCount == 0 }

        // lengths and checks
        for i in 0..<a.count {
            let len = Double(simd_length(b[i] - a[i]))
            if isPrint[i] {
                printMoves += 1; printLength += len
                if process == .print && min(a[i].z, b[i].z) < -0.001 { belowZero += 1 }
            } else { travelLength += len }
        }

        if stepMode {
            let n = a.count
            let steps = max(1, min(n, 600))
            for i in 0..<n { layer[i] = Int32(i * steps / max(n, 1)) }
            layerCount = steps
        } else if markerCount == 0 {
            // no layer markers: a new layer starts where a print move climbs above the last layer
            var idx: Int32 = 0
            var top: Float = -.greatestFiniteMagnitude
            var started = false
            for i in 0..<a.count {
                if isPrint[i] {
                    let z = b[i].z   // where the move ends: a move down from a start pose is no layer
                    if !started { started = true; top = z }
                    else if z > top + 0.05 { idx += 1; top = z }
                }
                layer[i] = idx
            }
        }
        var maxLayer: Int32 = -1
        for l in layer { if l > maxLayer { maxLayer = l } }
        layerCount = max(layerCount, Int(maxLayer) + 1)
        layerTop = Array(repeating: -.greatestFiniteMagnitude, count: max(layerCount, 0))

        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        var any = false
        for i in 0..<a.count where isPrint[i] {
            lo = simd_min(lo, simd_min(a[i], b[i])); hi = simd_max(hi, simd_max(a[i], b[i])); any = true
            let l = Int(layer[i])
            if stepMode { layerTop[l] = b[i].z } else { layerTop[l] = max(layerTop[l], max(a[i].z, b[i].z)) }
        }
        if !any {
            for i in 0..<a.count { lo = simd_min(lo, simd_min(a[i], b[i])); hi = simd_max(hi, simd_max(a[i], b[i])); any = true }
        }
        if any { minP = lo; maxP = hi }
        // layers without print moves take the height of the layer below
        var last: Float = minP.z
        for i in 0..<layerTop.count {
            if layerTop[i] == -.greatestFiniteMagnitude { layerTop[i] = last } else { last = layerTop[i] }
        }
    }

    /// What the Weber control would refuse (learned at the machine, 30.11.2026); empty = fine.
    var weberProblems: [String] {
        guard name.lowercased().hasSuffix(".dxr") else { return [] }
        var r: [String] = []
        if name.count > 45 { r.append(Lang.t("Name has \(name.count) characters: the Weber control cuts at 50 and stops. Use at most 45.", "Name hat \(name.count) Zeichen: die Weber-Steuerung kürzt bei 50 und bricht ab. Höchstens 45.")) }
        let base = (name as NSString).deletingPathExtension
        if base.range(of: "[^A-Za-z0-9_-]", options: .regularExpression) != nil { r.append(Lang.t("Name has spaces, umlauts, dots or other signs: use only A-Z 0-9 _ -.", "Name enthält Leerzeichen, Umlaute, Punkte oder andere Zeichen: nur A-Z 0-9 _ - verwenden.")) }
        if lfOnlyLines > 0 { r.append(Lang.t("Mac line ends (LF): the Weber control needs Windows line ends (CR LF).", "Mac-Zeilenenden (LF): die Weber-Steuerung braucht Windows-Zeilenenden (CR LF).")) }
        if nonAsciiBytes > 0 { r.append(Lang.t("\(nonAsciiBytes) characters are not plain ASCII (umlauts, °).", "\(nonAsciiBytes) Zeichen sind kein reines ASCII (Umlaute, °).")) }
        return r
    }
}

// MARK: - Arcs

enum Arc {
    /// Points along an arc from `s` to `e` around `c` in the plane of axes (u, v) with `w` as the
    /// helix axis. `cw` = clockwise seen from +w. Returns the points after `s`, ending at `e`.
    static func points(from s: SIMD3<Double>, to e: SIMD3<Double>, center c: SIMD3<Double>, cw: Bool,
                       u: Int, v: Int, w: Int, turns: Int = 0) -> [SIMD3<Double>] {
        let r = ((s[u] - c[u]) * (s[u] - c[u]) + (s[v] - c[v]) * (s[v] - c[v])).squareRoot()
        guard r > 1e-9, r.isFinite else { return [e] }
        let a0 = atan2(s[v] - c[v], s[u] - c[u])
        var a1 = atan2(e[v] - c[v], e[u] - c[u])
        if cw { while a1 >= a0 - 1e-9 { a1 -= 2 * .pi } } else { while a1 <= a0 + 1e-9 { a1 += 2 * .pi } }
        if turns > 0 { a1 += Double(turns) * 2 * .pi * (cw ? -1 : 1) }
        let sweep = a1 - a0
        // about one point per 3 degrees, at least every 1 mm of arc, at most 720
        let n = max(2, min(720, Int(max(abs(sweep) / (3 * .pi / 180), abs(sweep) * r / 1.0).rounded(.up))))
        var out: [SIMD3<Double>] = []
        out.reserveCapacity(n)
        for i in 1...n {
            let t = Double(i) / Double(n)
            if i == n { out.append(e); break }
            let ang = a0 + sweep * t
            var p = s
            p[u] = c[u] + r * cos(ang)
            p[v] = c[v] + r * sin(ang)
            p[w] = s[w] + (e[w] - s[w]) * t
            out.append(p)
        }
        return out
    }

    /// Arc through three points (robot circle moves). Returns the points after `p0`.
    static func through(_ p0: SIMD3<Double>, _ p1: SIMD3<Double>, _ p2: SIMD3<Double>) -> [SIMD3<Double>] {
        let a = p1 - p0, b = p2 - p0
        let axb = simd_cross(a, b)
        let d = 2 * simd_length_squared(axb)
        guard d > 1e-12 else { return [p1, p2] }
        let c = p0 + (simd_cross(axb, a) * simd_length_squared(b) + simd_cross(b, axb) * simd_length_squared(a)) / d
        let n = simd_normalize(axb)
        let x = simd_normalize(p0 - c)
        let y = simd_cross(n, x)
        let r = simd_length(p0 - c)
        func ang(_ p: SIMD3<Double>) -> Double {
            var t = atan2(simd_dot(p - c, y), simd_dot(p - c, x))
            if t < 0 { t += 2 * .pi }
            return t
        }
        let end = ang(p2)
        let steps = max(2, min(720, Int(max(end / (3 * .pi / 180), end * r).rounded(.up))))
        var out: [SIMD3<Double>] = []
        for i in 1...steps {
            if i == steps { out.append(p2); break }
            let t = end * Double(i) / Double(steps)
            out.append(c + (x * cos(t) + y * sin(t)) * r)
        }
        return out
    }
}

// MARK: - Bytes

/// Small helpers for the byte-level readers.
enum Bytes {
    @inline(__always) static func isSpace(_ c: UInt8) -> Bool { c == 32 || c == 9 || c == 13 }
    @inline(__always) static func isLetter(_ c: UInt8) -> Bool { (c >= 65 && c <= 90) || (c >= 97 && c <= 122) }
    @inline(__always) static func isDigit(_ c: UInt8) -> Bool { c >= 48 && c <= 57 }

    static func text(_ p: UnsafeBufferPointer<UInt8>, _ s: Int, _ e: Int) -> String {
        String(decoding: UnsafeBufferPointer(rebasing: p[s..<e]), as: UTF8.self)
    }

    /// Calls `body` with start and end of each line (without the line break).
    static func lines(_ p: UnsafeBufferPointer<UInt8>, _ body: (Int, Int) -> Void) {
        let n = p.count
        var i = 0
        while i < n {
            var j = i
            while j < n && p[j] != 10 { j += 1 }
            var s = i, e = j
            while s < e && isSpace(p[s]) { s += 1 }
            while e > s && isSpace(p[e - 1]) { e -= 1 }
            if s < e { body(s, e) }
            i = j + 1
        }
    }

    /// Reads a number at k (sign, decimals with . or ,, exponent); nil when there is none.
    static func number(_ p: UnsafeBufferPointer<UInt8>, _ k: inout Int, _ e: Int, comma: Bool = true) -> Double? {
        var i = k
        var neg = false
        if i < e && (p[i] == 45 || p[i] == 43) { neg = p[i] == 45; i += 1 }
        var v = 0.0, digits = 0
        while i < e && isDigit(p[i]) { v = v * 10 + Double(p[i] - 48); i += 1; digits += 1 }
        if i < e && (p[i] == 46 || (comma && p[i] == 44)) && i + 1 < e && isDigit(p[i + 1]) {
            i += 1
            var f = 0.1
            while i < e && isDigit(p[i]) { v += Double(p[i] - 48) * f; f *= 0.1; i += 1; digits += 1 }
        } else if i < e && p[i] == 46 && digits > 0 { i += 1 }   // "10."
        if digits == 0 { return nil }
        // exponent only as a lower-case e ("1e-05" from scripts): an upper-case E is the extruder word in
        // G-code without spaces ("Y76.542E2.2035", PrusaSlicer binary G-code)
        if i < e && p[i] == 101 {
            var j = i + 1, eneg = false, ev = 0, ed = 0
            if j < e && (p[j] == 45 || p[j] == 43) { eneg = p[j] == 45; j += 1 }
            while j < e && isDigit(p[j]) && ed < 4 { ev = ev * 10 + Int(p[j] - 48); j += 1; ed += 1 }
            if ed > 0 && !(j < e && (p[j] == 46 || isDigit(p[j]))) { v *= pow(10, Double(eneg ? -ev : ev)); i = j }
        }
        k = i
        return neg ? -v : v
    }
}

// MARK: - Text

enum Lang {
    static let german = Locale.preferredLanguages.first?.lowercased().hasPrefix("de") ?? false
    static func t(_ en: String, _ de: String) -> String { german ? de : en }
}

enum Fmt {
    static func n(_ v: Double, _ digits: Int = 1) -> String {
        let f = NumberFormatter()
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = digits
        f.locale = Locale.current
        return f.string(from: NSNumber(value: v)) ?? String(v)
    }
    static func time(_ s: Double) -> String {
        let t = Int(s.rounded())
        let h = t / 3600, m = (t % 3600) / 60, sec = t % 60
        return h > 0 ? String(format: "%d:%02d:%02d h", h, m, sec) : String(format: "%d:%02d min", m, sec)
    }
    static func length(_ mm: Double) -> String { mm >= 1000 ? n(mm / 1000, 1) + " m" : n(mm, 0) + " mm" }
}
