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
/// Uses a table-driven implementation with the reflected polynomial
/// 0xEDB88320.
enum CRC32 {
    private static let table: [UInt32] = {
        var t = [UInt32](repeating: 0, count: 256)
        for i in 0..<256 {
            var c = UInt32(i)
            for _ in 0..<8 {
                c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
            }
            t[i] = c
        }
        return t
    }()

    /// Compute the CRC-32 of `data`.
    static func checksum(_ data: [UInt8]) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }

    /// The initial CRC value.
    static func initial() -> UInt32 { 0xFFFFFFFF }

    /// Update a running CRC-32 state with more data.
    /// The state is the raw CRC (before the final XOR with 0xFFFFFFFF).
    /// Use `initial()` to start, and XOR the result with 0xFFFFFFFF to get
    /// the final checksum.
    static func update(_ state: UInt32, _ data: [UInt8]) -> UInt32 {
        var crc = state
        for byte in data {
            crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
        }
        return crc
    }

    /// Finalize a running CRC-32 state into the checksum.
    static func finalize(_ state: UInt32) -> UInt32 {
        state ^ 0xFFFFFFFF
    }
}
