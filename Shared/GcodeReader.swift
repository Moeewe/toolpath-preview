import Foundation
import simd

/// G-code for printers, mills, routers and lasers, and Weber .dxr programs.
///
/// Understood: N numbers, ( ) and ; comments, G0 to G3 with I J K or R (arcs in G17 / G18 / G19),
/// G20 / G21, G90 / G91 word by word (so "X.. Y.. Z.. G91 XE=[..*P1] G90" keeps X Y Z absolute and XE
/// relative, as the DXR postprocessor writes it), XE=[v*P1] and E=IC(v) as relative extrusion,
/// E with M82 / M83 / G92, T tools, S spindle, the Weber layer marker V.E.GLOBAL[27] = n, the
/// subprograms L wall_sub.nc / infill_sub / skin_sub / skirt_sub / support_sub, the Weber temperature
/// variables, the ; header lines of the DXR generator, Cura / Prusa / Bambu comments
/// (;LAYER:n, ;LAYER_CHANGE, ;TYPE:, ;TIME:, ; estimated printing time).
/// Files without any extrusion are taken as milling programs: G1 / G2 / G3 cut, G0 travels.
enum GcodeReader {
    static func read(_ bytes: UnsafeBufferPointer<UInt8>, into p: Toolpath) {
        var s = State(program: p)
        Bytes.lines(bytes) { a, b in s.line(bytes, a, b) }
        // the nozzle temperature that printed the most (start code also heats for purging and wiping)
        if let t = s.nozzleUse.max(by: { $0.value < $1.value })?.key { p.nozzleTemp = t }
    }

    private struct State {
        let program: Toolpath
        var cur = SIMD3<Double>(0, 0, 0)
        var absolute = true
        var arcAbsolute = false   // G90.1
        var relativeE = false
        var lastE = 0.0
        var feed = 1800.0
        var motion = 1
        var plane = 17
        var unit = 1.0
        var known = false
        var spindleSeen = false
        var markerKind = 0
        var nozzle = 0.0
        var nozzleUse: [Double: Double] = [:]

        init(program: Toolpath) { self.program = program }

        mutating func line(_ p: UnsafeBufferPointer<UInt8>, _ s: Int, _ e: Int) {
            program.lines += 1
            if p[s] == 59 { comment(Bytes.text(p, s + 1, e)); return }   // ;
            if p[s] == 37 { return }                                     // %
            var ce = s
            while ce < e && p[ce] != 59 { ce += 1 }
            if ce < e { comment(Bytes.text(p, ce + 1, e)) }
            code(p, s, ce)
        }

        mutating func comment(_ c: String) {
            let t = c.trimmingCharacters(in: .whitespaces)
            func number() -> Double? {
                guard let eq = t.firstIndex(where: { $0 == "=" || $0 == ":" }) else { return nil }
                let rest = t[t.index(after: eq)...].filter { "0123456789.-".contains($0) }
                return Double(rest)
            }
            let low = t.lowercased()
            if low.hasPrefix("progruntimetotal") { program.fileSeconds = number() }
            else if low.hasPrefix("time:") { program.fileSeconds = number() }
            else if low.hasPrefix("estimated printing time") || low.hasPrefix("model printing time") || low.hasPrefix("total estimated time") {
                if program.fileSeconds == nil, let eq = t.firstIndex(where: { $0 == "=" || $0 == ":" }) { program.fileSeconds = Self.duration(String(t[t.index(after: eq)...])) }
            }
            else if low.hasPrefix("number of layers") || low.hasPrefix("total layer number") || low.hasPrefix("layer_count") { if let v = number() { program.headerLayers = Int(v) } }
            else if low.hasPrefix("machine_type") {
                if let o = t.firstIndex(of: "["), let c = t.firstIndex(of: "]"), o < c { program.machine = String(t[t.index(after: o)..<c]) }
            }
            else if low.hasPrefix("printer_model") || low.hasPrefix("machine_name") || low.hasPrefix("printer_settings_id") {
                if program.machine.isEmpty, let eq = t.firstIndex(where: { $0 == "=" || $0 == ":" }) {
                    program.machine = t[t.index(after: eq)...].trimmingCharacters(in: CharacterSet(charactersIn: " \""))
                }
            }
            else if low.hasPrefix("flavor:") { /* Cura */ }
            // files often carry both ;LAYER_CHANGE and ;LAYER:n: the kind seen first counts
            else if low.hasPrefix("layer:") { if markerKind != 2, let v = number() { markerKind = 1; program.marker(Int(v)) } }
            else if low.hasPrefix("layer_change") || low.hasPrefix("change_layer") { if markerKind != 1 { markerKind = 2; program.marker(program.markerCount + 1) } }
            else if low.hasPrefix("type:") || low.hasPrefix("feature:") {
                if low.contains("wall") || low.contains("perimeter") { program.currentRole = .wall }
                else if low.contains("skin") || low.contains("solid") || low.contains("top") || low.contains("bottom") || low.contains("ironing") { program.currentRole = .skin }
                else if low.contains("fill") { program.currentRole = .infill }
                else if low.contains("skirt") || low.contains("brim") { program.currentRole = .skirt }
                else if low.contains("support") { program.currentRole = .support }
                else { program.currentRole = .unknown }
            }
        }

        /// "1h 2m 3s", "1d 2h", "01:02:03" -> seconds
        static func duration(_ s: String) -> Double? {
            let t = s.trimmingCharacters(in: .whitespaces)
            if t.contains(":") {
                let parts = t.split(separator: ":").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
                guard !parts.isEmpty else { return nil }
                return parts.reduce(0) { $0 * 60 + $1 }
            }
            var total = 0.0, num = "", any = false
            for ch in t {
                if ch.isNumber || ch == "." { num.append(ch); continue }
                if let v = Double(num) {
                    switch ch { case "d": total += v * 86400; any = true; case "h": total += v * 3600; any = true
                    case "m": total += v * 60; any = true; case "s": total += v; any = true; default: break }
                }
                num = ""
            }
            if !any, let v = Double(num) { return v }
            return any ? total : nil
        }

        mutating func variable(_ v: String) {
            guard let eq = v.firstIndex(of: "=") else { return }
            let name = v[..<eq].trimmingCharacters(in: .whitespaces).uppercased()
            let val = Double(v[v.index(after: eq)...].trimmingCharacters(in: .whitespaces))
            if name == "V.E.GLOBAL[27]", let x = val { program.marker(Int(x)) }
            else if name == "V.P.VAR_EXTRUDERTEMP", let x = val, x > 0, program.nozzleTemp == nil { program.nozzleTemp = x }
            else if name == "V.P.VAR_HEATBEDTEMP", let x = val, x > 0, program.bedTemp == nil { program.bedTemp = x }
            else if name == "V.P.VAR_FAN", let x = val, x > 0, program.fan == nil { program.fan = x }
        }

        mutating func sub(_ s: String) {
            let low = s.lowercased()
            if low.hasPrefix("wall") { program.currentRole = .wall }
            else if low.hasPrefix("infill") { program.currentRole = .infill }
            else if low.hasPrefix("skin") { program.currentRole = .skin }
            else if low.hasPrefix("skirt") { program.currentRole = .skirt }
            else if low.hasPrefix("support") { program.currentRole = .support }
        }

        mutating func code(_ p: UnsafeBufferPointer<UInt8>, _ s: Int, _ e: Int) {
            // V.x.y = value: a variable of the Weber control
            if p[s] == 86 && s + 1 < e && p[s + 1] == 46 { variable(Bytes.text(p, s, e)); return }
            // L name.nc: a subprogram call
            if (p[s] == 76 || p[s] == 108) && s + 1 < e && p[s + 1] == 32 {
                var k = s + 1
                while k < e && Bytes.isSpace(p[k]) { k += 1 }
                sub(Bytes.text(p, k, e)); return
            }
            var target = cur
            var hasXYZ = false
            var g92 = false
            var ext = 0.0
            var pendingM = -1
            var I = 0.0, J = 0.0, K = 0.0, R: Double?, hasIJK = false, P = 0
            // X Y Z on a line with a setting (M201 X.. Y.., M92, G28 homing, Bambu M620 / M1006 / G380) are no move
            var setting = false, sawABC = false
            var k = s
            while k < e {
                let c = p[k]
                if Bytes.isSpace(c) { k += 1; continue }
                if c == 40 {   // ( comment )
                    var j = k + 1
                    while j < e && p[j] != 41 { j += 1 }
                    let low = Bytes.text(p, k + 1, j).lowercased()
                    if low.hasPrefix("machine") || low.hasPrefix("post") { if program.machine.isEmpty, let col = low.firstIndex(of: ":") { program.machine = String(Bytes.text(p, k + 1, j)[col...].dropFirst()).trimmingCharacters(in: .whitespaces) } }
                    k = j + 1; continue
                }
                if !Bytes.isLetter(c) { k += 1; continue }
                // a line starting like "N180 V.E..." -> variable after the number
                if c == 86 && k + 1 < e && p[k + 1] == 46 { variable(Bytes.text(p, k, e)); return }
                // "N20 L wall_sub.nc": a subprogram after the number
                if (c == 76 || c == 108) && k + 2 < e && p[k + 1] == 32 && Bytes.isLetter(p[k + 2]) { sub(Bytes.text(p, k + 2, e)); return }
                var kb = k
                var key: UInt32 = 0
                var len = 0
                while kb < e && Bytes.isLetter(p[kb]) { key = key << 8 | UInt32(p[kb] & 0xDF); kb += 1; len += 1 }
                var m = kb
                while m < e && (Bytes.isSpace(p[m]) || p[m] == 61) { m += 1 }        // spaces, =
                if m + 2 < e && (p[m] == 73 || p[m] == 65) && p[m + 1] == 67 && p[m + 2] == 40 { m += 3 }   // IC( AC(
                while m < e && (p[m] == 91 || p[m] == 40) { m += 1 }                   // [ (
                var q = m
                let value = Bytes.number(p, &q, e, comma: false)
                // skip the rest of the word: *P1 and the closing ] or )
                if value != nil && q < e && p[q] == 42 {
                    q += 1
                    while q < e && (Bytes.isLetter(p[q]) || Bytes.isDigit(p[q]) || p[q] == 46) { q += 1 }
                }
                while value != nil && q < e && (p[q] == 93 || p[q] == 41) { q += 1 }
                k = value != nil ? max(q, kb) : kb
                let X: UInt32 = 0x58, Y: UInt32 = 0x59, Z: UInt32 = 0x5A, E: UInt32 = 0x45, F: UInt32 = 0x46
                let G: UInt32 = 0x47, M: UInt32 = 0x4D, S: UInt32 = 0x53, XE: UInt32 = 0x5845, T: UInt32 = 0x54
                let A: UInt32 = 0x41, B: UInt32 = 0x42, C: UInt32 = 0x43
                let KI: UInt32 = 0x49, KJ: UInt32 = 0x4A, KK: UInt32 = 0x4B, KR: UInt32 = 0x52, KP: UInt32 = 0x50
                guard let v = value, v.isFinite, abs(v) < 1e12 else {
                    // only real "NaN" / "Inf" values count, not words of a message (M0 Click if ready)
                    if len <= 2 && [X, Y, Z, E, F, XE].contains(key) && m < e && (p[m] | 0x20 == 110 || p[m] | 0x20 == 105) && m + 2 < e && (p[m + 1] | 0x20 == 97 || p[m + 1] | 0x20 == 110) { program.badNumbers += 1 }
                    continue
                }
                switch key {
                case G:
                    let g10 = Int((v * 10).rounded())
                    switch g10 {
                    case 0, 10, 20, 30: motion = g10 / 10
                    case 170, 180, 190: plane = g10 / 10
                    case 200: unit = 25.4
                    case 210: unit = 1
                    case 900: absolute = true
                    case 910: absolute = false
                    case 901: arcAbsolute = true
                    case 911: arcAbsolute = false
                    case 920: g92 = true
                    case 40, 100, 110, 280, 300, 600, 610: setting = true
                    default: if (290..<300).contains(g10) || (380..<390).contains(g10) || g10 >= 1000 { setting = true }
                    }
                case M:
                    let mi = Int(v.rounded())
                    if mi == 82 { relativeE = false }
                    else if mi == 83 { relativeE = true }
                    else if mi == 3 || mi == 4 { spindleSeen = true; pendingM = mi }
                    else { pendingM = mi }
                    if mi >= 100 || [17, 18, 84, 92].contains(mi) { setting = true }
                case S:
                    // the highest: start code often warms up low first (Bambu M104 S75 while levelling)
                    if (pendingM == 104 || pendingM == 109), v > 0 { nozzle = v; if program.nozzleTemp == nil { program.nozzleTemp = v } }
                    else if (pendingM == 140 || pendingM == 190), v > 0 { program.bedTemp = max(program.bedTemp ?? 0, v) }
                    else if pendingM == 106, v > 0, program.fan == nil { program.fan = v }
                    else if pendingM == -1 || pendingM == 3 || pendingM == 4 || pendingM == 6, v > 0, program.spindle == nil, v >= 500 { program.spindle = v }
                case T: if v >= 0 && v < 1000 && !setting { program.tools.insert(Int(v)) }
                case X: target.x = absolute ? v * unit : target.x + v * unit; hasXYZ = true
                case Y: target.y = absolute ? v * unit : target.y + v * unit; hasXYZ = true
                case Z: target.z = absolute ? v * unit : target.z + v * unit; hasXYZ = true
                case A, B, C: if abs(v) > 0.01 && len == 1 { sawABC = true }
                case KI: I = v * unit; hasIJK = true
                case KJ: J = v * unit; hasIJK = true
                case KK: K = v * unit; hasIJK = true
                case KR: R = v * unit
                case KP: P = Int(v)
                case E:
                    if g92 { lastE = v }
                    else if relativeE || !absolute { ext += v }
                    else { ext += v - lastE; lastE = v }
                case XE: ext += v; program.format = "Weber DXR"
                case F: if v > 0 { feed = v * unit }
                default: break
                }
            }
            if g92 { if hasXYZ { cur = target }; return }
            if setting { return }
            if sawABC { program.tilted = true }
            guard hasXYZ, motion <= 3 else { return }
            if !known { known = true; cur = target; return }
            if (motion == 2 || motion == 3) && (hasIJK || R != nil) {
                arc(to: target, e: ext, I: I, J: J, K: K, R: R, turns: max(P - 1, 0))
            } else {
                move(to: target, e: ext)
            }
        }

        mutating func move(to t: SIMD3<Double>, e: Double) {
            if e > 1e-9 && nozzle > 0 { nozzleUse[nozzle, default: 0] += simd_distance(cur, t) }
            program.add(cur, t, print: e > 1e-9, feedMove: motion != 0, feed: motion == 0 ? 0 : feed, e: e)
            cur = t
        }

        mutating func arc(to t: SIMD3<Double>, e: Double, I: Double, J: Double, K: Double, R: Double?, turns: Int) {
            let (u, v, w) = plane == 18 ? (2, 0, 1) : plane == 19 ? (1, 2, 0) : (0, 1, 2)
            // (u, v, w) is right-handed in every plane (Z X Y for G18), so clockwise means the same
            let cw = motion == 2
            var c = cur
            if let r = R {
                // centre from radius: positive R = short arc, negative = long arc
                let du = t[u] - cur[u], dv = t[v] - cur[v]
                let d = (du * du + dv * dv).squareRoot()
                guard d > 1e-9, abs(r) >= d / 2 - 1e-6 else { move(to: t, e: e); return }
                let h = max(0, r * r - d * d / 4).squareRoot()
                let mu = cur[u] + du / 2, mv = cur[v] + dv / 2
                var sgn = (cw ? 1.0 : -1.0)
                if r < 0 { sgn = -sgn }
                c[u] = mu + sgn * h * dv / d
                c[v] = mv - sgn * h * du / d
            } else {
                let off = [I, J, K]
                let ou = off[u], ov = off[v]
                if arcAbsolute { c[u] = ou; c[v] = ov } else { c[u] = cur[u] + ou; c[v] = cur[v] + ov }
            }
            let pts = Arc.points(from: cur, to: t, center: c, cw: cw, u: u, v: v, w: w, turns: turns)
            let part = e / Double(max(pts.count, 1))
            for q in pts { program.add(cur, q, print: e > 1e-9, feedMove: true, feed: feed, e: part); cur = q }
            cur = t
        }
    }
}
