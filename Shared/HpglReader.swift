import Foundation

/// HP-GL / HP-GL/2 (.plt, .hpgl) for plotters, cutters and lasers, and the Zünd 3D dialect.
///
/// Understood: IN, PU, PD, PA, PR (several points per command), SP, CI, AA, AR, EA, ER, VS,
/// LB (skipped), PE (skipped), the Zünd commands MW x,y,z (3D cut), ZT, MA, VW, VU, XX150 (spindle),
/// XX351 (router bit). Units: 0.025 mm (40 per mm) as HP-GL defines them; Zünd files (MW, ZT or XX
/// commands) count in 0.01 mm, and their Z is the height over the table written negative.
enum HpglReader {
    static func read(_ p: UnsafeBufferPointer<UInt8>, into t: Toolpath) {
        t.format = "HP-GL"
        t.process = .plot
        let zund = isZund(p)
        if zund { t.format = "HP-GL (Zünd)"; t.machine = "Zünd" }
        let unit = zund ? 0.01 : 0.025
        var cur = SIMD3<Double>(0, 0, 0)
        var penDown = false
        var absolute = true
        var feedDown = 0.0, feedUp = 0.0, feed3D = 0.0   // mm/min
        var known = false
        var params: [Double] = []
        params.reserveCapacity(64)

        func go(_ to: SIMD3<Double>, draw: Bool, feed: Double) {
            if !known { known = true; cur = to; return }
            t.add(cur, to, print: draw, feedMove: draw, feed: feed)
            cur = to
        }

        let n = p.count
        var i = 0
        var linesSeen = 0
        while i < n {
            let c = p[i]
            if c == 10 { linesSeen += 1; i += 1; continue }
            guard Bytes.isLetter(c), i + 1 < n, Bytes.isLetter(p[i + 1]) else { i += 1; continue }
            let cmd = (UInt16(c & 0xDF) << 8) | UInt16(p[i + 1] & 0xDF)
            i += 2
            if cmd == mn("LB") { while i < n && p[i] != 3 && p[i] != 10 { i += 1 }; continue }
            if cmd == mn("PE") { while i < n && p[i] != 59 { i += 1 }; continue }
            if cmd == mn("XX") {
                // XXnnn,a,b: Zünd extra commands; the number belongs to the name
                params.removeAll(keepingCapacity: true)
                readParams(p, &i, &params)
                if params.count >= 2 && params[0] == 150 && params[1] > 0 { t.spindle = params[1] }
                if params.count >= 2 && params[0] == 351 { t.tools.insert(Int(params[1])) }
                continue
            }
            params.removeAll(keepingCapacity: true)
            readParams(p, &i, &params)
            switch cmd {
            case mn("IN"): absolute = true; penDown = false
            case mn("PA"), mn("PU"), mn("PD"), mn("PR"):
                if cmd == mn("PA") { absolute = true }
                if cmd == mn("PR") { absolute = false }
                if cmd == mn("PU") { penDown = false }
                if cmd == mn("PD") { penDown = true }
                var k = 0
                while k + 1 < params.count {
                    var to = cur
                    if absolute { to.x = params[k] * unit; to.y = params[k + 1] * unit }
                    else { to.x += params[k] * unit; to.y += params[k + 1] * unit }
                    go(to, draw: penDown, feed: penDown ? feedDown : feedUp)
                    k += 2
                }
            case mn("MW"):
                // Zünd: cut in a straight line in 3D; Z is the height over the table, written negative
                var k = 0
                while k + 2 < params.count {
                    let to = SIMD3(params[k] * unit, params[k + 1] * unit, -params[k + 2] * unit)
                    t.process = .cut
                    go(to, draw: true, feed: feed3D > 0 ? feed3D : feedDown)
                    k += 3
                }
            case mn("SP"): if let s = params.first, s > 0 { t.tools.insert(Int(s)) }
            case mn("VS"): if let v = params.first { feedDown = v * 600 }   // cm/s -> mm/min
            case mn("VU"): if let v = params.first { feedUp = v * 600 }
            case mn("VW"): if let v = params.first { feed3D = v * 600 }
            case mn("CI"):
                guard let r0 = params.first else { break }
                let r = abs(r0 * unit), center = cur
                let start = SIMD3(center.x + r, center.y, center.z)
                var from = start
                let steps = max(24, min(720, Int(2 * .pi * r / 1.0)))
                for s in 1...steps {
                    let a = 2 * .pi * Double(s) / Double(steps)
                    let q = SIMD3(center.x + r * cos(a), center.y + r * sin(a), center.z)
                    t.add(from, q, print: true, feedMove: true, feed: feedDown)
                    from = q
                }
            case mn("AA"), mn("AR"):
                guard params.count >= 3 else { break }
                var c = cur
                if cmd == mn("AA") { c.x = params[0] * unit; c.y = params[1] * unit } else { c.x += params[0] * unit; c.y += params[1] * unit }
                let sweep = params[2] * .pi / 180
                let r = ((cur.x - c.x) * (cur.x - c.x) + (cur.y - c.y) * (cur.y - c.y)).squareRoot()
                let a0 = atan2(cur.y - c.y, cur.x - c.x)
                let steps = max(2, min(720, Int(max(abs(sweep) / (3 * .pi / 180), abs(sweep) * r).rounded(.up))))
                for s in 1...steps {
                    let a = a0 + sweep * Double(s) / Double(steps)
                    go(SIMD3(c.x + r * cos(a), c.y + r * sin(a), cur.z), draw: penDown, feed: penDown ? feedDown : feedUp)
                }
            case mn("EA"), mn("ER"):
                guard params.count >= 2 else { break }
                let o = cur
                var q = o
                if cmd == mn("EA") { q.x = params[0] * unit; q.y = params[1] * unit } else { q.x += params[0] * unit; q.y += params[1] * unit }
                let corners = [SIMD3(q.x, o.y, o.z), q, SIMD3(o.x, q.y, o.z), o]
                var from = o
                for k in corners { t.add(from, k, print: true, feedMove: true, feed: feedDown); from = k }
            default: break
            }
        }
        t.lines = max(linesSeen, 1)
    }

    @inline(__always) private static func mn(_ s: StaticString) -> UInt16 {
        let b = s.utf8Start
        return (UInt16(b[0]) << 8) | UInt16(b[1])
    }

    /// Numbers after a command, separated by commas or spaces, up to the next letter or ;.
    private static func readParams(_ p: UnsafeBufferPointer<UInt8>, _ i: inout Int, _ out: inout [Double]) {
        let n = p.count
        while i < n {
            let c = p[i]
            if c == 59 { i += 1; return }                         // ;
            if Bytes.isLetter(c) { return }
            if c == 44 || Bytes.isSpace(c) || c == 10 { i += 1; continue }
            if Bytes.isDigit(c) || c == 45 || c == 43 || c == 46 {
                var k = i
                if let v = Bytes.number(p, &k, n, comma: false), k > i { out.append(v); i = k; continue }
            }
            i += 1
        }
    }

    private static func isZund(_ p: UnsafeBufferPointer<UInt8>) -> Bool {
        let n = min(p.count, 65_536)
        var i = 0
        while i + 2 < n {
            let a = p[i] & 0xDF, b = p[i + 1] & 0xDF
            let prev: UInt8 = i == 0 ? 59 : p[i - 1]
            if (prev == 59 || prev == 10 || prev == 13) && ((a == 77 && b == 87) || (a == 90 && b == 84) || (a == 88 && b == 88)) { return true }   // MW ZT XX
            i += 1
        }
        return false
    }
}
