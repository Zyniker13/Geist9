/// Adler-32 checksum (RFC 1950 section 3.4).
///
/// `sum1` is 1 plus the sum of all input bytes, mod 65521. `sum2` is the sum
/// of all `sum1` values after each byte, mod 65521. The result is
/// `(sum2 << 16) | sum1`.
enum Adler32 {
    static let mod: UInt32 = 65521

    /// Largest block that cannot overflow a 32-bit sum2: the worst-case
    /// increment is `255 * n * (n + 1) / 2 + (n + 1) * (mod - 1)`, which
    /// stays below 2^32 - 1 for n = 5552 and overflows at 5553.
    private static let blockSize = 5552

    /// Compute the Adler-32 checksum of `data`.
    ///
    /// Accumulates over blocks of up to `blockSize` bytes without a per-byte
    /// modulo, then reduces `sum1` and `sum2` once per block. Adler-32 is a
    /// linear recurrence, so reducing at block boundaries yields the same
    /// residue as reducing after every byte.
    static func checksum(_ data: [UInt8]) -> UInt32 {
        var sum1: UInt32 = 1
        var sum2: UInt32 = 0
        let n = data.count
        var i = 0
        while i < n {
            let block = min(blockSize, n - i)
            for j in 0..<block {
                sum1 &+= UInt32(data[i + j])
                sum2 &+= sum1
            }
            sum1 %= mod
            sum2 %= mod
            i += block
        }
        return (sum2 << 16) | sum1
    }

    /// The Adler-32 of an empty stream is 1.
    static func initial() -> UInt32 { 1 }

    /// Update a running Adler-32 state with more data.
    /// The state is packed as `(sum2 << 16) | sum1`.
    static func update(_ state: UInt32, _ data: [UInt8]) -> UInt32 {
        var sum1 = state & 0xFFFF
        var sum2 = state >> 16
        let n = data.count
        var i = 0
        while i < n {
            let block = min(blockSize, n - i)
            for j in 0..<block {
                sum1 &+= UInt32(data[i + j])
                sum2 &+= sum1
            }
            sum1 %= mod
            sum2 %= mod
            i += block
        }
        return (sum2 << 16) | sum1
    }
}

/// CRC-32 (RFC 1952 section 6.3), the polynomial used by zlib and gzip.
///
/// Uses a slicing-by-8 implementation with the reflected polynomial
/// 0xEDB88320: eight tables of 256 entries, each holding the CRC of one byte
/// shifted through 0...7 bit positions, so eight input bytes advance the
/// CRC in one pass instead of eight.
enum CRC32 {
    /// Eight slicing tables. `table[0]` is the standard byte-at-a-time table
    /// (`table[0][b]` is the CRC of the byte `b` pushed through 8 rounds);
    /// `table[k]` for k = 1...7 is built by chaining `table[k-1]` through one
    /// more byte step, so the 8-byte pass indexes table[7]...table[0].
    private static let table: [[UInt32]] = {
        var t = [[UInt32]](repeating: [UInt32](repeating: 0, count: 256), count: 8)
        // table[0]: the byte-at-a-time table.
        for i in 0..<256 {
            var c = UInt32(i)
            for _ in 0..<8 {
                c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
            }
            t[0][i] = c
        }
        // table[k] = table[0] chained through one more byte step of table[k-1].
        for k in 1..<8 {
            for i in 0..<256 {
                let prev = t[k - 1][i]
                t[k][i] = t[0][Int(prev & 0xFF)] ^ (prev >> 8)
            }
        }
        return t
    }()

    /// Compute the CRC-32 of `data`.
    static func checksum(_ data: [UInt8]) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        var i = 0
        let n = data.count
        // Eight bytes per pass while at least 8 remain. For a reflected CRC
        // the low byte of the running CRC indexes table[7], the next byte
        // table[6], and so on; the last four bytes index tables 3...0.
        while i + 8 <= n {
            crc = table[7][Int(crc & 0xFF) ^ Int(data[i])]
                ^ table[6][Int((crc >> 8) & 0xFF) ^ Int(data[i + 1])]
                ^ table[5][Int((crc >> 16) & 0xFF) ^ Int(data[i + 2])]
                ^ table[4][Int((crc >> 24) & 0xFF) ^ Int(data[i + 3])]
                ^ table[3][Int(data[i + 4])]
                ^ table[2][Int(data[i + 5])]
                ^ table[1][Int(data[i + 6])]
                ^ table[0][Int(data[i + 7])]
            i += 8
        }
        // Tail: the remaining bytes, one at a time.
        while i < n {
            crc = table[0][Int((crc ^ UInt32(data[i])) & 0xFF)] ^ (crc >> 8)
            i += 1
        }
        return crc ^ 0xFFFFFFFF
    }

    /// The initial CRC value.
    static func initial() -> UInt32 { 0xFFFFFFFF }

    /// Update a running CRC-32 state with more data.
    /// The state is the raw CRC (before the final XOR with 0xFFFFFFFF).
    /// Use `initial()` to start, and XOR the result with 0xFFFFFFFF to get
    /// the final checksum. Uses the same slicing-by-8 pass as `checksum`.
    static func update(_ state: UInt32, _ data: [UInt8]) -> UInt32 {
        var crc = state
        var i = 0
        let n = data.count
        while i + 8 <= n {
            crc = table[7][Int(crc & 0xFF) ^ Int(data[i])]
                ^ table[6][Int((crc >> 8) & 0xFF) ^ Int(data[i + 1])]
                ^ table[5][Int((crc >> 16) & 0xFF) ^ Int(data[i + 2])]
                ^ table[4][Int((crc >> 24) & 0xFF) ^ Int(data[i + 3])]
                ^ table[3][Int(data[i + 4])]
                ^ table[2][Int(data[i + 5])]
                ^ table[1][Int(data[i + 6])]
                ^ table[0][Int(data[i + 7])]
            i += 8
        }
        while i < n {
            crc = table[0][Int((crc ^ UInt32(data[i])) & 0xFF)] ^ (crc >> 8)
            i += 1
        }
        return crc
    }

    /// Finalize a running CRC-32 state into the checksum.
    static func finalize(_ state: UInt32) -> UInt32 {
        state ^ 0xFFFFFFFF
    }
}
