import Compression
import Foundation

/// Deflate streams (Grasshopper .gh files, the compressed arrays of Rhino meshes) with Apple's
/// Compression framework: nothing extra to ship.
enum Inflate {
    /// Raw deflate (no zlib header) of unknown size; `limit` stops runaway files.
    static func raw(_ src: UnsafeRawBufferPointer, limit: Int = 512 << 20) -> Data? {
        guard let base = src.baseAddress, src.count > 0 else { return nil }
        let stream = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { stream.deallocate() }
        guard compression_stream_init(stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else { return nil }
        defer { compression_stream_destroy(stream) }
        let size = 1 << 18
        let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: size)
        defer { buf.deallocate() }
        stream.pointee.src_ptr = base.assumingMemoryBound(to: UInt8.self)
        stream.pointee.src_size = src.count
        var out = Data()
        while true {
            stream.pointee.dst_ptr = buf
            stream.pointee.dst_size = size
            let st = compression_stream_process(stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
            out.append(buf, count: size - stream.pointee.dst_size)
            if out.count > limit { return nil }
            switch st {
            case COMPRESSION_STATUS_END: return out
            case COMPRESSION_STATUS_OK: if stream.pointee.src_size == 0 && stream.pointee.dst_size == size { return out }
            default: return out.isEmpty ? nil : out
            }
        }
    }

    /// A zlib stream (2-byte header) that inflates to exactly `size` bytes.
    static func zlib(_ src: UnsafeRawBufferPointer, size: Int, into dst: UnsafeMutableRawPointer) -> Bool {
        guard src.count > 2, let base = src.baseAddress else { return false }
        let n = compression_decode_buffer(dst.assumingMemoryBound(to: UInt8.self), size,
                                          base.assumingMemoryBound(to: UInt8.self) + 2, src.count - 2, nil, COMPRESSION_ZLIB)
        return n == size
    }
}
