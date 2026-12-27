import Foundation
/// XXH64 hash function for the Zstandard content checksum.
///
/// This is a pure Swift implementation of the XXH64 algorithm, written to
/// match the reference implementation in the vendored zstd sources
/// (lib/common/xxhash.h) exactly. The algorithm is described in the xxHash
/// specification at https://github.com/Cyan4973/xxHash.
enum XXH64 {
    /// The XXH64 prime constants.
    private static let PRIME64_1: UInt64 = 0x9E3779B185EBCA87
    private static let PRIME64_2: UInt64 = 0xC2B2AE3D27D4EB4F
    private static let PRIME64_3: UInt64 = 0x165667B19E3779F9
    private static let PRIME64_4: UInt64 = 0x85EBCA77C2B2AE63
    private static let PRIME64_5: UInt64 = 0x27D4EB2F165667C5

    /// Computes the XXH64 hash of the given data with seed 0.
    ///
    /// - Parameter data: the data to hash.
    /// - Returns: the 64-bit hash.
    static func hash(_ data: [UInt8]) -> UInt64 {
        return hash(data, seed: 0)
    }

    /// Computes the XXH64 hash of the given data.
    ///
    /// - Parameters:
    ///   - data: the data to hash.
    ///   - seed: the seed.
    /// - Returns: the 64-bit hash.
    static func hash(_ data: [UInt8], seed: UInt64) -> UInt64 {
        let length = data.count
        var h64: UInt64

        if length >= 32 {
            // At least 32 bytes: the main loop consumes 32 bytes at a time.
            var v1 = seed &+ PRIME64_1 &+ PRIME64_2
            var v2 = seed &+ PRIME64_2
            var v3 = seed
            var v4 = seed &- PRIME64_1

            var i = 0
            while i + 32 <= length {
                v1 = round(v1, readU64LE(data, i))
                v2 = round(v2, readU64LE(data, i + 8))
                v3 = round(v3, readU64LE(data, i + 16))
                v4 = round(v4, readU64LE(data, i + 24))
                i += 32
            }

            h64 = rotate(v1, 1) &+ rotate(v2, 7) &+ rotate(v3, 12) &+ rotate(v4, 18)
            h64 = mergeRound(h64, v1)
            h64 = mergeRound(h64, v2)
            h64 = mergeRound(h64, v3)
            h64 = mergeRound(h64, v4)
        } else {
            h64 = seed &+ PRIME64_5
        }

        h64 = h64 &+ UInt64(length)

        // Finalize: consume the remaining 0-31 bytes.
        return finalize(h64, data, length)
    }

    // MARK: - Finalize

    /// Consumes the last 0-31 bytes and avalanches.
    private static func finalize(_ hash: UInt64, _ data: [UInt8], _ length: Int) -> UInt64 {
        var h = hash
        // The main loop consumed whole 32-byte blocks; the finalize starts at
        // the first byte the main loop did not consume. For a length that is
        // a multiple of 32 that is the end of the input, so the loop below
        // does not run.
        var i = length - (length & 31)
        var remaining = length & 31

        while remaining >= 8 {
            let k1 = round(0, readU64LE(data, i))
            i += 8
            h = h ^ k1
            h = rotate(h, 27) &* PRIME64_1 &+ PRIME64_4
            remaining -= 8
        }
        if remaining >= 4 {
            h = h ^ (UInt64(readU32LE(data, i)) &* PRIME64_1)
            i += 4
            h = rotate(h, 23) &* PRIME64_2 &+ PRIME64_3
            remaining -= 4
        }
        while remaining > 0 {
            h = h ^ (UInt64(data[i]) &* PRIME64_5)
            i += 1
            h = rotate(h, 11) &* PRIME64_1
            remaining -= 1
        }

        // Avalanche.
        var result = h
        result ^= result >> 33
        result &*= PRIME64_2
        result ^= result >> 29
        result &*= PRIME64_3
        result ^= result >> 32
        return result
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
