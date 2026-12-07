import Foundation
import simd

/// Robot programs and CL data: KUKA KRL (.src), ABB RAPID (.mod, .prg), Universal Robots URScript
/// (.script) and APT / CL files (.cls, .apt).
///
/// Linear and circular moves count as working moves (the tool prints or cuts along them), joint
/// moves as travel. Moves to named points that are not in the file (KUKA .dat points, joint
/// targets) are counted as unresolved; the next move then starts fresh.
enum RobotReaders {

    // MARK: KUKA KRL

    static func krl(_ p: UnsafeBufferPointer<UInt8>, into t: Toolpath) {
        t.format = "KUKA KRL"
        t.process = .robot
        var cur = SIMD3<Double>(0, 0, 0)
        var known = false
        var vel = 0.0   // mm/min from $VEL.CP (m/s)
        var firstABC: SIMD3<Double>?
        Bytes.lines(p) { s, e in
            t.lines += 1
            let line = Bytes.text(p, s, e)
            if line.hasPrefix(";") || line.hasPrefix("&") { return }
            let code = line.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? line
            let up = code.uppercased().trimmingCharacters(in: .whitespaces)
            if up.hasPrefix("$VEL.CP") { if let v = Double(up.split(separator: "=").last?.trimmingCharacters(in: .whitespaces) ?? "") { vel = v * 60_000 } ; return }
            let kinds = ["LIN_REL", "PTP_REL", "SLIN", "SPTP", "SCIRC", "LIN", "PTP", "CIRC"]
            guard let kind = kinds.first(where: { up.hasPrefix($0 + " ") || up.hasPrefix($0 + "{") }) else { return }
            let frames = braces(code)
            let isPTP = kind.contains("PTP")
            let rel = kind.hasSuffix("_REL")
            if frames.isEmpty { t.unresolved += 1; known = false; return }   // named point from the .dat
            func pos(_ f: [String: Double], from base: SIMD3<Double>) -> SIMD3<Double>? {
                if f["X"] == nil && f["Y"] == nil && f["Z"] == nil { return nil }
                // the tool tilts when A B C change along the path
                if let a = f["A"], let b = f["B"], let c = f["C"] {
                    let o = SIMD3(a, b, c)
                    if let f0 = firstABC { if simd_reduce_max(simd_abs(o - f0)) > 1 { t.tilted = true } } else { firstABC = o }
                }
                var q = base
                if rel { q.x += f["X"] ?? 0; q.y += f["Y"] ?? 0; q.z += f["Z"] ?? 0 }
                else { q.x = f["X"] ?? q.x; q.y = f["Y"] ?? q.y; q.z = f["Z"] ?? q.z }
                return q
            }
            if kind.contains("CIRC"), frames.count >= 2, let aux = pos(frames[0], from: cur), let end = pos(frames[1], from: cur) {
                if !known { known = true; cur = end; return }
                var from = cur
                for q in Arc.through(cur, aux, end) { t.add(from, q, print: true, feedMove: true, feed: vel); from = q }
                cur = end
                return
            }
            guard let q = pos(frames[0], from: cur) else { t.unresolved += isPTP ? 0 : 1; known = false; return }   // axis values (A1..A6)
            if !known { known = true; cur = q; return }
            t.add(cur, q, print: !isPTP, feedMove: !isPTP, feed: isPTP ? 0 : vel)
            cur = q
        }
    }

    /// {X 1,Y 2,Z 3,A 0,B 0,C 0} or {E6POS: X 1, ...} -> one dictionary per brace pair.
    private static func braces(_ s: String) -> [[String: Double]] {
        var out: [[String: Double]] = []
        var rest = Substring(s)
        while let o = rest.firstIndex(of: "{"), let c = rest[o...].firstIndex(of: "}") {
            var inner = rest[rest.index(after: o)..<c]
            if let colon = inner.firstIndex(of: ":") { inner = inner[inner.index(after: colon)...] }
            var d: [String: Double] = [:]
            for part in inner.split(separator: ",") {
                let w = part.trimmingCharacters(in: .whitespaces).split(separator: " ", maxSplits: 1)
                if w.count == 2, let v = Double(w[1].trimmingCharacters(in: .whitespaces)) { d[w[0].uppercased()] = v }
            }
            out.append(d)
            rest = rest[rest.index(after: c)...]
        }
        return out
    }

    // MARK: ABB RAPID

    static func rapid(_ p: UnsafeBufferPointer<UInt8>, into t: Toolpath) {
        t.format = "ABB RAPID"
        t.process = .robot
        // statements end with ; and may run over several lines
        let text = Bytes.text(p, 0, p.count)
        var statements: [Substring] = []
        var targets: [String: SIMD3<Double>] = [:]
        for raw in text.split(whereSeparator: { $0 == "\n" }) {
            t.lines += 1
            var l = raw
            if let bang = l.firstIndex(of: "!") { l = l[..<bang] }
            statements.append(l)
        }
        let joined = statements.joined(separator: " ")
        let stmts = joined.split(separator: ";")
        // first: the named robtargets
        for st in stmts {
            let s = st.trimmingCharacters(in: .whitespaces)
            let up = s.uppercased()
            guard up.contains("ROBTARGET"), let assign = s.range(of: ":=") else { continue }
            let head = s[..<assign.lowerBound].split(separator: " ")
            guard let name = head.last.map({ String($0).uppercased() }) else { continue }
            if let q = firstTriple(s[assign.upperBound...]) { targets[name] = q }
        }
        var cur = SIMD3<Double>(0, 0, 0)
        var known = false
        func resolve(_ arg: Substring) -> SIMD3<Double>? {
            let a = arg.trimmingCharacters(in: .whitespaces)
            if a.hasPrefix("[") { return firstTriple(Substring(a)) }
            let up = a.uppercased()
            if up.hasPrefix("OFFS(") {
                let inner = a.dropFirst(5).prefix { $0 != ")" }
                let parts = inner.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                guard parts.count >= 4, let base = targets[parts[0].uppercased()],
                      let dx = Double(parts[1]), let dy = Double(parts[2]), let dz = Double(parts[3]) else { return nil }
                return base + SIMD3(dx, dy, dz)
            }
            return targets[up]
        }
        for st in stmts {
            let s = st.trimmingCharacters(in: .whitespaces)
            let up = s.uppercased()
            let kinds = ["MOVELDO", "MOVELSYNC", "MOVEL", "MOVEC", "MOVEJDO", "MOVEJ", "MOVEABSJ", "MOVEEXTJ"]
            guard let kind = kinds.first(where: { up.hasPrefix($0 + " ") || up.hasPrefix($0 + "\\") }) else { continue }
            if kind == "MOVEABSJ" || kind == "MOVEEXTJ" { t.unresolved += 1; known = false; continue }
            let args = topLevelArgs(s.dropFirst(kind.count).drop { $0 != " " })
            let isJ = kind.hasPrefix("MOVEJ")
            if kind == "MOVEC" {
                guard args.count >= 2, let via = resolve(args[0]), let end = resolve(args[1]) else { t.unresolved += 1; known = false; continue }
                if !known { known = true; cur = end; continue }
                var from = cur
                for q in Arc.through(cur, via, end) { t.add(from, q, print: true, feedMove: true, feed: speed(args)); from = q }
                cur = end
                continue
            }
            guard let first = args.first, let q = resolve(first) else { t.unresolved += 1; known = false; continue }
            if !known { known = true; cur = q; continue }
            t.add(cur, q, print: !isJ, feedMove: !isJ, feed: isJ ? 0 : speed(args))
            cur = q
        }
    }

    /// v100 -> 6000 mm/min
    private static func speed(_ args: [Substring]) -> Double {
        for a in args.dropFirst() {
            let s = a.trimmingCharacters(in: .whitespaces).lowercased()
            if s.hasPrefix("v"), let v = Double(s.dropFirst()) { return v * 60 }
        }
        return 0
    }

    /// Splits at commas that are not inside brackets or parentheses.
    private static func topLevelArgs<S: StringProtocol>(_ s: S) -> [Substring] {
        var out: [Substring] = []
        let str = Substring(s)
        var depth = 0
        var start = str.startIndex
        for i in str.indices {
            switch str[i] {
            case "[", "(": depth += 1
            case "]", ")": depth -= 1
            case "," where depth == 0:
                out.append(str[start..<i]); start = str.index(after: i)
            default: break
            }
        }
        out.append(str[start...])
        return out.map { Substring($0.trimmingCharacters(in: .whitespaces)) }
    }

    /// [[x,y,z],...] -> (x, y, z)
    private static func firstTriple<S: StringProtocol>(_ s: S) -> SIMD3<Double>? {
        guard let o = s.firstIndex(of: "[") else { return nil }
        var i = s.index(after: o)
        while i < s.endIndex && (s[i] == "[" || s[i] == " ") { i = s.index(after: i) }
        guard let c = s[i...].firstIndex(of: "]") else { return nil }
        let nums = s[i..<c].split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard nums.count >= 3 else { return nil }
        return SIMD3(nums[0], nums[1], nums[2])
    }

    // MARK: URScript

    static func urscript(_ p: UnsafeBufferPointer<UInt8>, into t: Toolpath) {
        t.format = "URScript"
        t.process = .robot
        t.machine = "Universal Robots"
        var poses: [String: SIMD3<Double>] = [:]
        var cur = SIMD3<Double>(0, 0, 0)
        var known = false
        Bytes.lines(p) { s, e in
            t.lines += 1
            var line = Substring(Bytes.text(p, s, e))
            if let h = line.firstIndex(of: "#") { line = line[..<h] }
            let l = line.trimmingCharacters(in: .whitespaces)
            if l.isEmpty { return }
            // name = p[x, y, z, rx, ry, rz]
            if let eq = l.range(of: "= p["), !l.hasPrefix("move") {
                let name = l[..<eq.lowerBound].trimmingCharacters(in: .whitespaces)
                if let q = pose(l[eq.lowerBound...]) { poses[name] = q }
                return
            }
            let kinds = ["movel", "movep", "movec", "movej", "servoj", "speedl"]
            guard let kind = kinds.first(where: { l.hasPrefix($0 + "(") }) else { return }
            if kind == "servoj" || kind == "speedl" { return }
            let inner = l.dropFirst(kind.count + 1)
            let args = topLevelArgs(inner.dropLast(inner.hasSuffix(")") ? 1 : 0))
            func resolve(_ a: Substring?) -> SIMD3<Double>? {
                guard let a = a else { return nil }
                if a.hasPrefix("p[") { return pose(a) }
                return poses[String(a)]
            }
            var v = 0.0
            for a in args where a.hasPrefix("v=") { v = (Double(a.dropFirst(2)) ?? 0) * 60_000 }
            if kind == "movec" {
                guard args.count >= 2, let via = resolve(args[0]), let end = resolve(args[1]) else { t.unresolved += 1; known = false; return }
                if !known { known = true; cur = end; return }
                var from = cur
                for q in Arc.through(cur, via, end) { t.add(from, q, print: true, feedMove: true, feed: v); from = q }
                cur = end
                return
            }
            guard let q = resolve(args.first) else { known = false; if kind != "movej" { t.unresolved += 1 }; return }   // joint list
            if !known { known = true; cur = q; return }
            let work = kind != "movej"
            t.add(cur, q, print: work, feedMove: work, feed: work ? v : 0)
            cur = q
        }
    }

    /// p[x, y, z, rx, ry, rz] in metres -> mm
    private static func pose<S: StringProtocol>(_ s: S) -> SIMD3<Double>? {
        guard let o = s.firstIndex(of: "["), let c = s[o...].firstIndex(of: "]") else { return nil }
        let nums = s[s.index(after: o)..<c].split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard nums.count >= 3 else { return nil }
        return SIMD3(nums[0], nums[1], nums[2]) * 1000
    }

    // MARK: APT / CL data

    static func apt(_ p: UnsafeBufferPointer<UInt8>, into t: Toolpath) {
        t.format = "APT / CL"
        t.process = .cut
        var cur = SIMD3<Double>(0, 0, 0)
        var known = false
        var rapid = false
        var unit = 1.0
        var feed = 0.0
        var pending = ""
        Bytes.lines(p) { s, e in
            t.lines += 1
            var l = Bytes.text(p, s, e)
            if l.hasPrefix("$$") { return }
            if l.hasSuffix("$") { pending += l.dropLast(); return }   // continued line
            l = pending + l
            pending = ""
            let up = l.uppercased()
            if up.hasPrefix("RAPID") { rapid = true; return }
            if up.hasPrefix("UNITS/") { unit = up.contains("INCH") ? 25.4 : 1; return }
            if up.hasPrefix("FEDRAT/") {
                let nums = up.dropFirst(7).split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
                if let f = nums.first { feed = f * unit }
                return
            }
            if up.hasPrefix("LOADTL/") || up.hasPrefix("TOOL PATH/") {
                let nums = up.split(whereSeparator: { $0 == "/" || $0 == "," }).compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
                if let n = nums.first { t.tools.insert(n) }
                return
            }
            guard up.hasPrefix("GOTO") else { return }
            guard let slash = up.firstIndex(of: "/") else { return }
            let nums = up[up.index(after: slash)...].split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            guard nums.count >= 3 else { return }
            if nums.count >= 6, abs(nums[5]) < 0.9999 { t.tilted = true }
            let q = SIMD3(nums[0], nums[1], nums[2]) * unit
            if !known { known = true; cur = q; rapid = false; return }
            t.add(cur, q, print: !rapid, feedMove: !rapid, feed: rapid ? 0 : feed)
            cur = q
            rapid = false
        }
    }
}
