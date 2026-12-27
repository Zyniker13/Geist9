/// XXH64 hash function for the Zstandard content checksum.
///
/// This is a pure Swift implementation of the XXH64 algorithm from its
/// specification, with no dependencies. The algorithm is described in the
/// xxHash specification and the reference implementation at
/// https://github.com/Cyan4973/xxHash.
enum XXH64 {
    /// The XXH64 prime constants.
    private static let PRIME64_1: UInt64 = 11400714785074694791
    private static let PRIME64_2: UInt64 = 14029467366897019727
    private static let PRIME64_3: UInt64 = 1609587929392839161
    private static let PRIME64_4: UInt64 = 9650029242287828579
    private static let PRIME64_5: UInt64 = 2870177450012600261

    /// Computes the XXH64 hash of the given data.
    ///
    /// - Parameter data: the data to hash.
    /// - Returns: the 64-bit hash.
    static func hash(_ data: [UInt8]) -> UInt64 {
        let length = data.count
        var h64: UInt64

        if length >= 32 {
            // At least 32 bytes: use the main loop.
            var v1 = PRIME64_1 &+ PRIME64_2 &+ 0
            var v2 = PRIME64_2 &+ 0
            var v3: UInt64 = 0
            var v4: UInt64 = 0 &- PRIME64_1

            var i = 0
            while i + 32 <= length {
                let input1 = readU64LE(data, i)
                let input2 = readU64LE(data, i + 8)
                let input3 = readU64LE(data, i + 16)
                let input4 = readU64LE(data, i + 24)

                v1 = round(v1, input1)
                v2 = round(v2, input2)
                v3 = round(v3, input3)
                v4 = round(v4, input4)

                i += 32
            }

            h64 = rotate(v1, 1) &+ rotate(v2, 7) &+ rotate(v3, 12) &+ rotate(v4, 18)
            h64 = mergeRound(h64, v1)
            h64 = mergeRound(h64, v2)
            h64 = mergeRound(h64, v3)
            h64 = mergeRound(h64, v4)
        } else {
            h64 = PRIME64_5
        }

        h64 = h64 &+ UInt64(length)

        // Consume the remaining bytes.
        var i = (length - 1) & ~31
        while i < length {
            let remaining = length - i
            if remaining >= 8 {
                let input = readU64LE(data, i)
                h64 = (h64 ^ (input &* PRIME64_2)) &* PRIME64_1
                h64 = rotate(h64, 31) &* PRIME64_1
                i += 8
            } else if remaining >= 4 {
                let input = UInt64(readU32LE(data, i))
                h64 = (h64 ^ (input &* PRIME64_1)) &* PRIME64_2
                h64 = rotate(h64, 23) &* PRIME64_3
                h64 = (h64 &* PRIME64_2) &+ PRIME64_2
                i += 4
            } else {
                let input = UInt64(data[i])
                h64 = (h64 ^ (input &* PRIME64_5)) &* PRIME64_1
                h64 = rotate(h64, 11) &* PRIME64_1
                i += 1
            }
        }

        // Avalanche.
        h64 ^= h64 >> 33
        h64 &*= PRIME64_2
        h64 ^= h64 >> 29
        h64 &*= PRIME64_3
        h64 ^= h64 >> 32

        return h64
    }

    // MARK: - Helpers

    /// One round of the XXH64 algorithm.
    private static func round(_ acc: UInt64, _ input: UInt64) -> UInt64 {
        var acc = acc
        acc = acc &+ input &* PRIME64_2
        acc = rotate(acc, 31)
        acc = acc &* PRIME64_1
        return acc
    }

    /// One merge round of the XXH64 algorithm.
    private static func mergeRound(_ acc: UInt64, _ val: UInt64) -> UInt64 {
        var acc = acc
        var val = val
        val = round(0, val)
        acc = acc ^ val
        acc = acc &* PRIME64_1 &+ PRIME64_4
        return acc
    }

    /// Rotates left.
    private static func rotate(_ value: UInt64, _ amount: UInt64) -> UInt64 {
        return (value << amount) | (value >> (64 - amount))
    }

    /// Reads a 64-bit little-endian integer from the data at the given offset.
    private static func readU64LE(_ data: [UInt8], _ offset: Int) -> UInt64 {
        var value: UInt64 = 0
        for i in 0..<8 {
            value |= UInt64(data[offset + i]) << (8 * i)
        }
        return value
    }

    /// Reads a 32-bit little-endian integer from the data at the given offset.
    private static func readU32LE(_ data: [UInt8], _ offset: Int) -> UInt32 {
        return UInt32(data[offset]) |
               (UInt32(data[offset + 1]) << 8) |
               (UInt32(data[offset + 2]) << 16) |
               (UInt32(data[offset + 3]) << 24)
    }
}
