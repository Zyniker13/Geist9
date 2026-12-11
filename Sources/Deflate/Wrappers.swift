import Foundation

/// Parsing of the zlib (RFC 1950) and gzip (RFC 1952) wrappers around a raw
/// DEFLATE stream.
enum Wrappers {

    /// Wrap a raw DEFLATE stream in a zlib header and Adler-32 trailer
    /// (RFC 1950). The header is the canonical 0x78 0x9C (32 KB window,
    /// default compression); its 16-bit value is divisible by 31.
    static func zlibEncode(_ raw: [UInt8], input: [UInt8]) -> [UInt8] {
        var out: [UInt8] = [0x78, 0x9C]
        out.append(contentsOf: raw)
        let adler = Adler32.checksum(input)
        out.append(UInt8((adler >> 24) & 0xFF))
        out.append(UInt8((adler >> 16) & 0xFF))
        out.append(UInt8((adler >> 8) & 0xFF))
        out.append(UInt8(adler & 0xFF))
        return out
    }

    /// Wrap a raw DEFLATE stream in a gzip header and CRC-32/ISIZE trailer
    /// (RFC 1952). MTIME is 0, XFL is 0, OS is 0x03 (Unix), and no optional
    /// header fields are present (FLG = 0).
    static func gzipEncode(_ raw: [UInt8], input: [UInt8]) -> [UInt8] {
        var out: [UInt8] = [0x1f, 0x8b, 0x08, 0x00]
        out.append(contentsOf: [0x00, 0x00, 0x00, 0x00]) // MTIME
        out.append(0x00) // XFL
        out.append(0x03) // OS = Unix
        out.append(contentsOf: raw)
        let crc = CRC32.checksum(input)
        out.append(UInt8(crc & 0xFF))
        out.append(UInt8((crc >> 8) & 0xFF))
        out.append(UInt8((crc >> 16) & 0xFF))
        out.append(UInt8((crc >> 24) & 0xFF))
        let isize = UInt32(input.count % 0x100000000)
        out.append(UInt8(isize & 0xFF))
        out.append(UInt8((isize >> 8) & 0xFF))
        out.append(UInt8((isize >> 16) & 0xFF))
        out.append(UInt8((isize >> 24) & 0xFF))
        return out
    }

    /// Decompress a zlib stream (RFC 1950).
    static func zlib(_ data: [UInt8]) throws -> [UInt8] {
        guard data.count >= 2 else {
            throw DeflateError.malformed("zlib stream too short")
        }
        let cmf = data[0]
        let flg = data[1]
        guard cmf & 0x0F == 8 else {
            throw DeflateError.malformed("zlib CMF: compression method not deflate")
        }
        guard (UInt16(cmf) << 8 | UInt16(flg)) % 31 == 0 else {
            throw DeflateError.malformed("zlib header check failed (CMF/FLG not divisible by 31)")
        }
        let raw = Array(data[2...])
        let out = try Inflate.decode(raw)
        guard data.count >= 6 else {
            throw DeflateError.malformed("zlib stream missing Adler-32")
        }
        // Adler-32 is stored big-endian (network byte order), RFC 1950.
        let adler = UInt32(data[data.count - 4]) << 24
            | UInt32(data[data.count - 3]) << 16
            | UInt32(data[data.count - 2]) << 8
            | UInt32(data[data.count - 1])
        guard adler == Adler32.checksum(out) else {
            throw DeflateError.malformed("zlib Adler-32 mismatch")
        }
        return out
    }

    /// Decompress a gzip stream (RFC 1952), including multi-member files.
    static func gzip(_ data: [UInt8]) throws -> [UInt8] {
        var out: [UInt8] = []
        var i = 0
        while i < data.count {
            let (member, next) = try gzipMember(Array(data[i...]))
            out.append(contentsOf: member)
            i = next
        }
        return out
    }

    /// Decompress one gzip member. Returns the member's output and the index
    /// just past the member's trailer (the start of the next member, if any).
    private static func gzipMember(_ data: [UInt8]) throws -> ([UInt8], Int) {
        guard data.count >= 10 else {
            throw DeflateError.malformed("gzip header too short")
        }
        guard data[0] == 0x1f, data[1] == 0x8b else {
            throw DeflateError.malformed("gzip magic number mismatch")
        }
        guard data[2] == 8 else {
            throw DeflateError.malformed("gzip compression method not deflate")
        }
        let flg = data[3]
        var p = 10
        // MTIME (4), XFL (1), OS (1) are at fixed offsets 4...9.
        if flg & 0x01 != 0 { // FTEXT
            p += 1
        }
        if flg & 0x02 != 0 { // FHCRC
            p += 2
        }
        if flg & 0x04 != 0 { // FEXTRA
            guard p + 2 <= data.count else {
                throw DeflateError.malformed("gzip FEXTRA length truncated")
            }
            let xlen = Int(data[p]) | Int(data[p + 1]) << 8
            p += 2
            guard p + xlen <= data.count else {
                throw DeflateError.malformed("gzip FEXTRA data truncated")
            }
            p += xlen
        }
        if flg & 0x08 != 0 { // FNAME
            guard let end = data[p...].firstIndex(of: 0) else {
                throw DeflateError.malformed("gzip FNAME not null-terminated")
            }
            p = end + 1
        }
        if flg & 0x10 != 0 { // FCOMMENT
            guard let end = data[p...].firstIndex(of: 0) else {
                throw DeflateError.malformed("gzip FCOMMENT not null-terminated")
            }
            p = end + 1
        }
        if flg & 0x20 != 0 { // FHCRC
            p += 2
        }
        guard p <= data.count else {
            throw DeflateError.malformed("gzip header overruns data")
        }
        let raw = Array(data[p...])
        let (out, consumed) = try Inflate.decodeWithConsumed(raw)
        // Trailer: CRC-32 (4, little-endian) and ISIZE (4, little-endian),
        // immediately after the DEFLATE stream.
        let trailerStart = p + consumed
        guard trailerStart + 8 <= data.count else {
            throw DeflateError.malformed("gzip trailer missing")
        }
        let crc = UInt32(data[trailerStart])
            | UInt32(data[trailerStart + 1]) << 8
            | UInt32(data[trailerStart + 2]) << 16
            | UInt32(data[trailerStart + 3]) << 24
        guard crc == CRC32.checksum(out) else {
            throw DeflateError.malformed("gzip CRC-32 mismatch")
        }
        let isize = UInt32(data[trailerStart + 4])
            | UInt32(data[trailerStart + 5]) << 8
            | UInt32(data[trailerStart + 6]) << 16
            | UInt32(data[trailerStart + 7]) << 24
        guard Int(isize) == out.count % 0x100000000 else {
            throw DeflateError.malformed("gzip ISIZE mismatch")
        }
        return (out, trailerStart + 8)
    }
}
