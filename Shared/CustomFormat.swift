import Foundation

/// Own file formats, described in small JSON files: no code, no new build.
///
/// The files live in `~/Library/Application Support/Toolpath Preview/Formats/` (one format per file,
/// name ending in `.json`). App, Quick Look preview and Finder icons read them from there.
/// A format either hands its files to a built-in reader (`"reader": "gcode"` for a G-code dialect
/// with its own file ending) or describes its moves with regular expressions, one per kind of line:
///
///     {
///       "name": "Pellet robot",
///       "extensions": ["prb"],
///       "process": "print",
///       "comment": [";"],
///       "layer": "^LAYER\\b",
///       "moves": [
///         { "match": "^TRAVEL\\s+(?<x>\\S+)\\s+(?<y>\\S+)\\s+(?<z>\\S+)", "work": false },
///         { "match": "^EXTRUDE\\s+(?<x>\\S+)\\s+(?<y>\\S+)\\s+(?<z>\\S+)(?:\\s+F(?<f>\\S+))?", "work": true }
///       ]
///     }
///
/// Named groups: x, y, z (missing ones keep their last value), f feed, e extrusion. See FORMATS.md.
struct CustomFormat: Decodable {
    var name: String
    var extensions: [String]
    /// A built-in reader for files with these endings: gcode, hpgl, krl, rapid, urscript, apt.
    var reader: String?
    /// print, cut, plot or robot: the words in the info lines and what counts as a working move.
    var process: String?
    /// Factor from file units to mm (0.01 for 1/100 mm, 25.4 for inches).
    var units: Double?
    /// Feed in the file: "mm/min" (default), "mm/s", "m/min".
    var feedUnit: String?
    /// Line comments: everything from one of these to the end of the line is ignored.
    var comment: [String]?
    /// Coordinates count from the last point instead of from zero.
    var relative: Bool?
    var caseInsensitive: Bool?
    /// A line that starts a new layer (the group n, if any, numbers it).
    var layer: String?
    /// Lines that switch the working state on and off (extruder on, pen down, spindle on).
    var workOn: String?
    var workOff: String?
    var moves: [Rule]?

    struct Rule: Decodable {
        var match: String
        /// true: working move, false: travel; missing: the state of workOn/workOff, or e > 0.
        var work: Bool?
        var relative: Bool?
    }

    /// Endings the Quick Look preview and the Finder icons listen to besides the built-in ones (project.yml,
    /// type de.parametricsolutions.toolpath.other). macOS only hands a file to Quick Look extensions for
    /// types they named when they were built; any other ending opens in the app.
    static let quickLookEndings = ["toolpath", "tpx", "tpdemo", "prn", "sbp", "jbi", "mpr", "cix", "bpp", "xxl",
                                   "hnc", "fnc", "anc", "knc", "ncf", "dnc", "gcd", "pim"]

    // MARK: - Where they live

    /// ~/Library/Application Support/Toolpath Preview: the real home, also inside the sandbox (the sandbox would give the container)
    static var support: URL {
        let home = getpwuid(getuid()).flatMap { $0.pointee.pw_dir.map { String(cString: $0) } } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home).appendingPathComponent("Library/Application Support/Toolpath Preview", isDirectory: true)
    }

    /// The user's own formats.
    static var folder: URL {
        // tests and the command line renderer can point somewhere else
        if let dir = ProcessInfo.processInfo.environment["TOOLPATH_FORMATS"] { return URL(fileURLWithPath: dir, isDirectory: true) }
        return support.appendingPathComponent("Formats", isDirectory: true)
    }

    /// Formats that came with the update check (App/Updates.swift). They come after the user's own formats
    /// and after the built-in readers: the server can add new endings but never take over a known one.
    static var serverFolder: URL {
        if let dir = ProcessInfo.processInfo.environment["TOOLPATH_SERVER_FORMATS"] { return URL(fileURLWithPath: dir, isDirectory: true) }
        return support.appendingPathComponent("Server Formats", isDirectory: true)
    }

    struct Loaded {
        var formats: [CustomFormat] = []
        /// file name and what is wrong with it
        var problems: [(String, String)] = []
    }

    private static var cache: [URL: (stamp: Date, loaded: Loaded)] = [:]
    private static let lock = NSLock()

    /// All formats in the folder; read again only when the folder changed.
    static func all(in folder: URL = folder) -> Loaded {
        lock.lock(); defer { lock.unlock() }
        let fm = FileManager.default
        let files = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
            .filter { $0.pathExtension.lowercased() == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        var stamp = (try? folder.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        for f in files {
            if let d = try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, d > stamp { stamp = d }
        }
        if let c = cache[folder], c.stamp == stamp { return c.loaded }
        var l = Loaded()
        for f in files {
            do {
                let fmt = try JSONDecoder().decode(CustomFormat.self, from: Data(contentsOf: f))
                if let why = fmt.problem() { l.problems.append((f.lastPathComponent, why)) } else { l.formats.append(fmt) }
            } catch let DecodingError.keyNotFound(key, _) {
                l.problems.append((f.lastPathComponent, Lang.t("missing key \"\(key.stringValue)\"", "Schlüssel \"\(key.stringValue)\" fehlt")))
            } catch let DecodingError.typeMismatch(_, ctx) {
                l.problems.append((f.lastPathComponent, Lang.t("wrong type at ", "falscher Typ bei ") + ctx.codingPath.map { $0.stringValue }.joined(separator: ".")))
            } catch {
                l.problems.append((f.lastPathComponent, Lang.t("not valid JSON", "kein gültiges JSON")))
            }
        }
        cache[folder] = (stamp, l)
        return l
    }

    /// The user's own format for an ending.
    static func format(for ext: String) -> CustomFormat? { first(in: all().formats, ext) }

    /// A format from the server for an ending (only asked for endings no built-in reader has).
    static func serverFormat(for ext: String) -> CustomFormat? { first(in: all(in: serverFolder).formats, ext) }

    private static func first(in list: [CustomFormat], _ ext: String) -> CustomFormat? {
        let e = ext.lowercased()
        guard !e.isEmpty else { return nil }
        return list.first { $0.extensions.contains { $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ". ")) == e } }
    }

    /// What is wrong with the description, nil if it can be used.
    func problem() -> String? {
        if extensions.isEmpty { return Lang.t("no file endings in \"extensions\"", "keine Dateiendungen in \"extensions\"") }
        if let r = reader {
            if Toolpath.Kind(name: r) == nil { return Lang.t("unknown reader \"\(r)\" (gcode, hpgl, krl, rapid, urscript, apt)", "unbekannter Leser \"\(r)\" (gcode, hpgl, krl, rapid, urscript, apt)") }
            return nil
        }
        guard let ms = moves, !ms.isEmpty else { return Lang.t("neither \"reader\" nor \"moves\"", "weder \"reader\" noch \"moves\"") }
        for (k, pattern) in ([layer, workOn, workOff].compactMap { $0 } + ms.map { $0.match }).enumerated() {
            if (try? NSRegularExpression(pattern: pattern)) == nil { return Lang.t("pattern \(k + 1) is not a valid regular expression: ", "Muster \(k + 1) ist kein gültiger regulärer Ausdruck: ") + pattern }
        }
        return nil
    }

    // MARK: - Reading

    /// Reads a file with the move patterns into `t`.
    func read(_ text: String, into t: Toolpath) {
        t.format = name
        switch process?.lowercased() {
        case "cut": t.process = .cut
        case "plot": t.process = .plot
        case "robot": t.process = .robot
        default: t.process = .print
        }
        var opts: NSRegularExpression.Options = [.anchorsMatchLines]
        if caseInsensitive == true { opts.insert(.caseInsensitive) }
        // comments become spaces, so positions stay where they were
        var src = text
        for c in comment ?? [] where !c.isEmpty {
            if let re = try? NSRegularExpression(pattern: NSRegularExpression.escapedPattern(for: c) + "[^\\n]*", options: []) {
                let ns = NSMutableString(string: src)
                for m in re.matches(in: src, range: NSRange(location: 0, length: ns.length)).reversed() {
                    ns.replaceCharacters(in: m.range, with: String(repeating: " ", count: m.range.length))
                }
                src = ns as String
            }
        }
        let ns = src as NSString
        let all = NSRange(location: 0, length: ns.length)

        enum Kind { case move(Int), layer, on, off }
        struct Event { var at: Int; var kind: Kind; var m: NSTextCheckingResult }
        var events: [Event] = []
        func collect(_ pattern: String?, _ kind: Kind) {
            guard let p = pattern, let re = try? NSRegularExpression(pattern: p, options: opts) else { return }
            re.enumerateMatches(in: src, range: all) { m, _, _ in if let m { events.append(Event(at: m.range.location, kind: kind, m: m)) } }
        }
        for (i, r) in (moves ?? []).enumerated() { collect(r.match, .move(i)) }
        collect(layer, .layer)
        collect(workOn, .on)
        collect(workOff, .off)
        events.sort { $0.at < $1.at }

        let scale = units ?? 1
        let feedScale: Double = {
            switch feedUnit?.lowercased() { case "mm/s": return 60; case "m/min": return 1000; default: return 1 }
        }()
        // numbers straight from the UTF-16 buffer, without a String per value
        let u16 = Array(src.utf16)
        var buf = [CChar](repeating: 0, count: 64)
        func num(_ m: NSTextCheckingResult, _ g: String) -> Double? {
            let r = m.range(withName: g)
            guard r.location != NSNotFound, r.length > 0, r.length < 63 else { return nil }
            var n = 0
            for k in r.location..<(r.location + r.length) {
                let c = u16[k]
                if c == 32 || c == 9 { continue }
                buf[n] = c == 44 ? 46 : (c < 128 ? CChar(c) : 63)   // decimal comma becomes a point
                n += 1
            }
            buf[n] = 0
            var end: UnsafeMutablePointer<CChar>?
            let v = buf.withUnsafeMutableBufferPointer { b -> Double in
                let x = strtod(b.baseAddress!, &end)
                if end != b.baseAddress! + n || n == 0 { return .nan }
                return x
            }
            if !v.isFinite { t.badNumbers += 1; return nil }
            return v
        }
        var cur = SIMD3<Double>(0, 0, 0)
        var known = false
        var working = false
        var feed = 0.0
        var layerNo = 0
        var lastLine = -1
        var lineNo = 0, scan = 0
        for ev in events {
            switch ev.kind {
            case .layer:
                if let n = num(ev.m, "n") { t.marker(Int(n)) } else { layerNo += 1; t.marker(layerNo) }
            case .on: working = true
            case .off: working = false
            case .move(let i):
                // one move per line: the first rule that matches wins
                while scan < ev.at { if u16[scan] == 10 { lineNo += 1 }; scan += 1 }
                if lineNo == lastLine { continue }
                lastLine = lineNo
                let rule = moves![i]
                let rel = rule.relative ?? relative ?? false
                var to = cur
                let xyz = [num(ev.m, "x"), num(ev.m, "y"), num(ev.m, "z")]
                for k in 0..<3 { if let v = xyz[k] { to[k] = rel ? cur[k] + v * scale : v * scale } }
                if let f = num(ev.m, "f") { feed = f * feedScale }
                let e = num(ev.m, "e")
                let work = rule.work ?? (e.map { $0 > 0 } ?? working)
                t.lines += 1
                if !known { known = true; cur = to; continue }
                t.add(cur, to, print: work, feedMove: work, feed: feed, e: e ?? 0)
                cur = to
            }
        }
    }
}

extension Toolpath.Kind {
    init?(name: String) {
        switch name.lowercased() {
        case "gcode", "g-code", "dxr": self = .gcode
        case "hpgl", "hp-gl", "plt": self = .hpgl
        case "krl", "kuka": self = .krl
        case "rapid", "abb": self = .rapid
        case "urscript", "ur": self = .urscript
        case "apt", "cl", "cls": self = .apt
        default: return nil
        }
    }
}
