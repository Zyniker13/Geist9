import Foundation

/// LZ77 matching over the 32 KB sliding window (RFC 1951 section 3.2.2).
///
/// A hash chain finds, at each position, the longest back-reference with
/// length 3...258 and distance 1...32768. The level tunes the chain length
/// and the "nice match" cutoff, trading speed for ratio.
enum LZ77 {
    static let windowSize = 32768
    static let hashSize = 1 << 15
    static let maxMatch = 258
    static let minMatch = 3

    /// Find back-references in the input.
    static func match(input: [UInt8], level: Int) -> [Token] {
        let (maxChain, niceMatch) = params(level: level)
        let n = input.count
        guard n >= minMatch else {
            return input.map { Token.literal($0) }
        }
        var head = [Int32](repeating: -1, count: hashSize)
        var prev = [Int32](repeating: -1, count: windowSize)
        var tokens: [Token] = []
        tokens.reserveCapacity(n / 2)

        var pos = 0
        while pos < n {
            let remaining = n - pos
            if remaining < minMatch {
                tokens.append(.literal(input[pos]))
                pos += 1
                continue
            }
            // Insert this position so later positions can chain to it.
            let h = hash3(input, pos)
            prev[pos % windowSize] = head[h]
            head[h] = Int32(pos)

            var matchStart = -1
            var matchLen = 2
            var candidate = head[h]
            var chain = 0
            while candidate >= 0 && chain < maxChain {
                let dist = pos - Int(candidate)
                if dist > windowSize { break }
                if dist >= 1 {
                    let l = matchLength(input, pos: pos, start: Int(candidate),
                                        cap: min(maxMatch, remaining))
                    if l > matchLen {
                        matchLen = l
                        matchStart = Int(candidate)
                        if dist == 1 || l >= niceMatch { break }
                    }
                }
                chain += 1
                candidate = prev[Int(candidate) % windowSize]
            }
            if matchStart >= 0 && matchLen >= minMatch {
                let dist = pos - matchStart
                // Insert every covered position so later positions can chain
                // to it (the match skips past it). Only where 3 bytes remain.
                for p in (pos + 1) ..< (pos + matchLen) where p + 2 < n {
                    let hp = hash3(input, p)
                    prev[p % windowSize] = head[hp]
                    head[hp] = Int32(p)
                }
                tokens.append(.match(length: matchLen, distance: dist))
                pos += matchLen
            } else {
                tokens.append(.literal(input[pos]))
                pos += 1
            }
        }
        return tokens
    }

    /// (max chain length, nice-match cutoff) per level. Higher levels walk
    /// longer chains and stop only at longer matches.
    private static func params(level: Int) -> (Int, Int) {
        switch level {
        case 0: return (4, 16)
        case 1: return (8, 16)
        case 2: return (16, 32)
        case 3: return (32, 32)
        case 4: return (64, 64)
        case 5: return (64, 64)
        case 6: return (128, 128)
        case 7: return (256, 128)
        case 8: return (512, 258)
        default: return (1024, 258)
        }
    }

    /// 3-byte hash into the table.
    private static func hash3(_ input: [UInt8], _ pos: Int) -> Int {
        let b0 = Int(input[pos])
        let b1 = Int(input[pos + 1])
        let b2 = Int(input[pos + 2])
        return ((b0 << 10) ^ (b1 << 5) ^ b2) & (hashSize - 1)
    }

    /// Length of the match at `pos` against `start`, capped at `cap`.
    private static func matchLength(_ input: [UInt8], pos: Int, start: Int,
                                    cap: Int) -> Int {
        let n = input.count
        var i = 0
        while i < cap && pos + i < n && input[pos + i] == input[start + i] {
            i += 1
        }
        return i
    }
}
