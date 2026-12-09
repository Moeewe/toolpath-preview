import Compression
import Foundation

/// G-code that comes wrapped: Bambu / Orca .gcode.3mf (ZIP, Metadata/plate_N.gcode), UltiMaker .ufp
/// (ZIP, 3D/model.gcode), Prusa binary .bgcode (blocks, Heatshrink / Deflate, MeatPack), FlashForge .gx
/// (header and picture before the text) and .gcode.gz. All with Apple's Compression framework and a
/// few lines of our own: nothing extra to ship.
enum Packages {
    static let extensions = ["bgcode", "ufp", "gx", "gz"]

    struct Unwrapped {
        var gcode: Data
        var format: String
        var note = ""
    }

    /// The G-code inside a wrapped file, or nil when it holds none (a 3MF with only models).
    static func gcode(_ data: Data, ext: String) -> Unwrapped? {
        switch ext {
        case "bgcode": return Bgcode.gcode(data).map { Unwrapped(gcode: $0, format: "Prusa binary G-code") }
        case "gx": return gx(data).map { Unwrapped(gcode: $0, format: "FlashForge .gx") }
        case "gz": return gunzip(data).map { Unwrapped(gcode: $0, format: "G-code (gzip)") }
        case "ufp", "3mf":
            guard let zip = Zip(data) else { return nil }
            let gc = zip.entries.filter { $0.name.lowercased().hasSuffix(".gcode") }
            // Bambu / Orca: one file per plate; the first plate that holds G-code
            let plates = gc.filter { $0.name.hasPrefix("Metadata/plate_") }.sorted { plateNumber($0.name) < plateNumber($1.name) }
            guard let e = plates.first ?? gc.first, let d = zip.read(e) else { return nil }
            var u = Unwrapped(gcode: d, format: ext == "ufp" ? "UltiMaker .ufp" : "3MF G-code")
            if plates.count > 1 { u.note = Lang.t("plate \(plateNumber(e.name)) of \(plates.count)", "Platte \(plateNumber(e.name)) von \(plates.count)") }
            else if !plates.isEmpty { u.note = Lang.t("plate \(plateNumber(e.name))", "Platte \(plateNumber(e.name))") }
            return u
        default: return nil
        }
    }

    static func plateNumber(_ name: String) -> Int {
        Int(name.drop { !$0.isNumber }.prefix { $0.isNumber }) ?? 0
    }

    // MARK: - gzip

    static func gunzip(_ data: Data) -> Data? {
        data.withUnsafeBytes { (b: UnsafeRawBufferPointer) -> Data? in
            guard b.count > 18, b[0] == 0x1f, b[1] == 0x8b, b[2] == 8 else { return nil }
            let flags = b[3]
            var i = 10
            if flags & 4 != 0 { guard i + 2 <= b.count else { return nil }; i += 2 + Int(b[i]) + Int(b[i + 1]) << 8 }
            if flags & 8 != 0 { while i < b.count && b[i] != 0 { i += 1 }; i += 1 }
            if flags & 16 != 0 { while i < b.count && b[i] != 0 { i += 1 }; i += 1 }
            if flags & 2 != 0 { i += 2 }
            guard i < b.count else { return nil }
            return Inflate.raw(UnsafeRawBufferPointer(rebasing: b[i...]))
        }
    }

    // MARK: - FlashForge .gx

    /// "xgcode 1.0" header, offsets at 0x14 to 0x1c, a BMP picture, then plain G-code.
    static func gx(_ data: Data) -> Data? {
        data.withUnsafeBytes { (b: UnsafeRawBufferPointer) -> Data? in
            guard b.count > 64, String(decoding: b[0..<6], as: UTF8.self) == "xgcode" else { return nil }
            func looksLikeText(_ o: Int) -> Bool {
                guard o >= 0x30, o < b.count else { return false }
                let end = min(b.count, o + 64)
                return b[o..<end].allSatisfy { $0 == 9 || $0 == 10 || $0 == 13 || ($0 >= 32 && $0 < 127) }
            }
            for at in [0x18, 0x1c, 0x14] {
                let o = Int(b.loadUnaligned(fromByteOffset: at, as: UInt32.self).littleEndian)
                if looksLikeText(o) { return Data(b[o...]) }
            }
            return nil
        }
    }
}

// MARK: - ZIP

/// Just enough of a ZIP reader for 3MF and UFP: the central directory (also ZIP64), stored and
/// deflated entries.
struct Zip {
    struct Entry {
        let name: String
        let method: Int
        let packed: Int
        let size: Int
        let local: Int
    }

    let data: Data
    private(set) var entries: [Entry] = []

    init?(_ data: Data) {
        self.data = data
        guard let list = data.withUnsafeBytes({ Zip.directory($0) }) else { return nil }
        entries = list
    }

    func entry(_ name: String) -> Entry? {
        let n = name.hasPrefix("/") ? String(name.dropFirst()) : name
        return entries.first { $0.name == n } ?? entries.first { $0.name.lowercased() == n.lowercased() }
    }

    func read(_ name: String) -> Data? { entry(name).flatMap { read($0) } }

    func read(_ e: Entry, limit: Int = 1 << 30) -> Data? {
        guard e.size <= limit else { return nil }
        return data.withUnsafeBytes { (b: UnsafeRawBufferPointer) -> Data? in
            guard e.local + 30 <= b.count, Zip.u32(b, e.local) == 0x04034b50 else { return nil }
            let start = e.local + 30 + Int(Zip.u16(b, e.local + 26)) + Int(Zip.u16(b, e.local + 28))
            guard start + e.packed <= b.count else { return nil }
            let src = UnsafeRawBufferPointer(rebasing: b[start..<(start + e.packed)])
            switch e.method {
            case 0: return Data(src)
            case 8:
                if e.size == 0 { return Data() }
                var out = Data(count: e.size)
                let n = out.withUnsafeMutableBytes { dst in
                    compression_decode_buffer(dst.baseAddress!.assumingMemoryBound(to: UInt8.self), e.size,
                                              src.baseAddress!.assumingMemoryBound(to: UInt8.self), src.count, nil, COMPRESSION_ZLIB)
                }
                return n == e.size ? out : Inflate.raw(src)
            default: return nil
            }
        }
    }

    static func u16(_ b: UnsafeRawBufferPointer, _ o: Int) -> UInt16 { b.loadUnaligned(fromByteOffset: o, as: UInt16.self).littleEndian }
    static func u32(_ b: UnsafeRawBufferPointer, _ o: Int) -> UInt32 { b.loadUnaligned(fromByteOffset: o, as: UInt32.self).littleEndian }
    static func u64(_ b: UnsafeRawBufferPointer, _ o: Int) -> UInt64 { b.loadUnaligned(fromByteOffset: o, as: UInt64.self).littleEndian }

    private static func directory(_ b: UnsafeRawBufferPointer) -> [Entry]? {
        guard b.count >= 22 else { return nil }
        var eocd = -1
        var i = b.count - 22
        let stop = max(0, b.count - 22 - 65535)
        while i >= stop { if u32(b, i) == 0x06054b50 { eocd = i; break }; i -= 1 }
        guard eocd >= 0 else { return nil }
        var count = Int(u16(b, eocd + 10))
        var offset = Int(u32(b, eocd + 16))
        if (offset == 0xFFFF_FFFF || count == 0xFFFF), eocd >= 20, u32(b, eocd - 20) == 0x07064b50 {
            let z = Int(u64(b, eocd - 12))
            if z + 56 <= b.count, u32(b, z) == 0x06064b50 { count = Int(u64(b, z + 32)); offset = Int(u64(b, z + 48)) }
        }
        var list: [Entry] = []
        var o = offset
        for _ in 0..<count {
            guard o + 46 <= b.count, u32(b, o) == 0x02014b50 else { break }
            let method = Int(u16(b, o + 10))
            var packed = Int(u32(b, o + 20)), size = Int(u32(b, o + 24))
            let nl = Int(u16(b, o + 28)), xl = Int(u16(b, o + 30)), cl = Int(u16(b, o + 32))
            var local = Int(u32(b, o + 42))
            guard o + 46 + nl + xl <= b.count else { break }
            let name = String(decoding: b[(o + 46)..<(o + 46 + nl)], as: UTF8.self)
            // ZIP64: the values that read 0xFFFFFFFF follow in this order
            var x = o + 46 + nl
            let xe = x + xl
            while x + 4 <= xe {
                let id = u16(b, x), len = Int(u16(b, x + 2))
                if id == 1 {
                    var q = x + 4
                    if size == 0xFFFF_FFFF, q + 8 <= xe { size = Int(u64(b, q)); q += 8 }
                    if packed == 0xFFFF_FFFF, q + 8 <= xe { packed = Int(u64(b, q)); q += 8 }
                    if local == 0xFFFF_FFFF, q + 8 <= xe { local = Int(u64(b, q)) }
                }
                x += 4 + len
            }
            list.append(Entry(name: name, method: method, packed: packed, size: size, local: local))
            o += 46 + nl + xl + cl
        }
        return list.isEmpty ? nil : list
    }
}

// MARK: - Prusa binary G-code

/// libbgcode format 1: "GCDE", version, checksum type, then blocks (type, compression, sizes,
/// parameters, data, CRC). G-code blocks are compressed with Deflate or Heatshrink 11/4, 12/4 and
/// mostly MeatPack-encoded.
enum Bgcode {
    static func gcode(_ data: Data) -> Data? {
        data.withUnsafeBytes { (b: UnsafeRawBufferPointer) -> Data? in
            guard b.count >= 10, Zip.u32(b, 0) == 0x45444347 else { return nil }
            let crc = Zip.u16(b, 8) == 1 ? 4 : 0
            var o = 10
            var out = Data()
            var mp = MeatPack()
            while o + 8 <= b.count {
                let type = Zip.u16(b, o), comp = Zip.u16(b, o + 2)
                let size = Int(Zip.u32(b, o + 4))
                var packed = size
                o += 8
                if comp != 0 { guard o + 4 <= b.count else { break }; packed = Int(Zip.u32(b, o)); o += 4 }
                let params = type == 5 ? 6 : 2
                guard o + params + packed <= b.count else { break }
                let encoding = Zip.u16(b, o)
                let src = UnsafeRawBufferPointer(rebasing: b[(o + params)..<(o + params + packed)])
                o += params + packed + crc
                guard type == 1 else { continue }
                guard let raw = unpack(src, comp, size) else { return out.isEmpty ? nil : out }
                if encoding == 0 { out.append(raw) } else { mp.decode(raw, into: &out) }
            }
            return out.isEmpty ? nil : out
        }
    }

    static func unpack(_ src: UnsafeRawBufferPointer, _ comp: UInt16, _ size: Int) -> Data? {
        switch comp {
        case 0: return Data(src)
        case 1:
            var out = Data(count: size)
            let ok = out.withUnsafeMutableBytes { Inflate.zlib(src, size: size, into: $0.baseAddress!) }
            return ok ? out : nil
        case 2: return heatshrink(src, window: 11, lookahead: 4, size: size)
        case 3: return heatshrink(src, window: 12, lookahead: 4, size: size)
        default: return nil
        }
    }

    /// Heatshrink LZSS: bit 1 = 8-bit literal, bit 0 = back reference (window bits index-1, lookahead bits count-1), MSB first.
    static func heatshrink(_ src: UnsafeRawBufferPointer, window: Int, lookahead: Int, size: Int) -> Data? {
        var out = [UInt8]()
        out.reserveCapacity(size)
        var bit = 0
        let total = src.count * 8
        @inline(__always) func take(_ n: Int) -> Int? {
            guard bit + n <= total else { return nil }
            var v = 0
            for _ in 0..<n {
                v = v << 1 | Int(src[bit >> 3] >> (7 - UInt8(bit & 7)) & 1)
                bit += 1
            }
            return v
        }
        while out.count < size, let tag = take(1) {
            if tag == 1 {
                guard let c = take(8) else { break }
                out.append(UInt8(c))
            } else {
                guard let i = take(window), let n = take(lookahead) else { break }
                let from = out.count - (i + 1)
                guard from >= 0 else { return nil }
                for k in 0..<(n + 1) where out.count < size { out.append(out[from + k]) }
            }
        }
        return Data(out)
    }

    /// MeatPack: two 4-bit codes per byte (low first), 0xF = a full byte follows; 0xFF 0xFF cmd switches modes.
    struct MeatPack {
        var packing = false
        var noSpaces = false
        static let table: [UInt8] = Array("0123456789. \nGX".utf8)

        mutating func decode(_ d: Data, into out: inout Data) {
            d.withUnsafeBytes { (b: UnsafeRawBufferPointer) in
                var line = [UInt8]()
                line.reserveCapacity(b.count * 2)
                var i = 0
                @inline(__always) func emit(_ c: UInt8) {
                    // without spaces the reader still sees "G1X10Y5E.2": letters split the words
                    line.append(c)
                }
                while i < b.count {
                    let c = b[i]
                    if c == 0xFF && i + 2 < b.count && b[i + 1] == 0xFF {
                        switch b[i + 2] {
                        case 251: packing = true
                        case 250: packing = false
                        case 247: noSpaces = true
                        case 246: noSpaces = false
                        case 249: packing = false; noSpaces = false
                        default: break
                        }
                        i += 3; continue
                    }
                    i += 1
                    guard packing else { emit(c); continue }
                    let lo = c & 0xF, hi = c >> 4
                    var full: [UInt8] = []
                    if lo == 0xF, i < b.count { full.append(b[i]); i += 1 }
                    if hi == 0xF, i < b.count { full.append(b[i]); i += 1 }
                    var f = 0
                    for code in [lo, hi] {
                        if code == 0xF { if f < full.count { emit(full[f]); f += 1 } }
                        else if code == 11 && noSpaces { emit(69) }   // 'E' takes the place of the space
                        else { emit(MeatPack.table[Int(code)]) }
                    }
                }
                out.append(contentsOf: line)
            }
        }
    }
}
