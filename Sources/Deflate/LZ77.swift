import Foundation

/// LZ77 matching over the 32 KB sliding window (RFC 1951 section 3.2.2).
///
/// A hash chain finds, at each position, the longest back-reference with
/// length 3...258 and distance 1...32768. The level tunes the chain length,
/// the "nice match" cutoff, and (for levels 4 to 9) lazy matching, trading
/// speed for ratio. Levels 1 to 3 take the first match that is good enough
/// and insert fewer positions; levels 4 to 9 use lazy matching (look one
/// position ahead and emit a literal if the next match is longer).
enum LZ77 {
    static let windowSize = 32768
    static let hashSize = 1 << 15
    static let maxMatch = 258
    static let minMatch = 3

    /// Per-level matcher parameters, following zlib's design:
    /// - `maxChain`: the hash chain length to walk at each position.
    /// - `niceMatch`: the match length at which the chain search stops.
    /// - `lazy`: whether to use lazy matching (levels 4 to 9).
    struct Params {
        let maxChain: Int
        let niceMatch: Int
        let lazy: Bool
    }

    /// Find back-references in the input.
    static func match(input: [UInt8], level: Int) -> [Token] {
        let p = params(level: level)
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

            // Find the best match at `pos`, walking the chain up to maxChain
            // and stopping early at a nice match or a distance-1 match.
            var matchStart = -1
            var matchLen = 2
            var candidate = head[h]
            var chain = 0
            while candidate >= 0 && chain < p.maxChain {
                let dist = pos - Int(candidate)
                if dist > windowSize { break }
                if dist >= 1 {
                    let l = matchLength(input, pos: pos, start: Int(candidate),
                                        cap: min(maxMatch, remaining))
                    if l > matchLen {
                        matchLen = l
                        matchStart = Int(candidate)
                        if dist == 1 || l >= p.niceMatch { break }
                    }
                }
                chain += 1
                candidate = prev[Int(candidate) % windowSize]
            }
            let haveMatch = matchStart >= 0 && matchLen >= minMatch

            if p.lazy && haveMatch {
                // Lazy matching: look one position ahead. If the next
                // position has a longer match, emit a literal here and defer;
                // otherwise emit the current match.
                let nextLen = pos + 1 < n
                    ? lookahead(input, pos: pos + 1, head: head, prev: prev,
                                maxChain: p.maxChain, niceMatch: p.niceMatch,
                                cap: min(maxMatch, n - (pos + 1)))
                    : 0
                if nextLen > matchLen {
                    tokens.append(.literal(input[pos]))
                    pos += 1
                    continue
                }
            }

            if haveMatch {
                let dist = pos - matchStart
                // Insert every covered position so later positions can chain
                // to it (the match skips past it). Only where 3 bytes remain.
                for p2 in (pos + 1) ..< (pos + matchLen) where p2 + 2 < n {
                    let hp = hash3(input, p2)
                    prev[p2 % windowSize] = head[hp]
                    head[hp] = Int32(p2)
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

    /// The longest match at `pos` against the hash chain, without inserting
    /// `pos` (used by lazy matching to look one position ahead).
    private static func lookahead(_ input: [UInt8], pos: Int,
                                  head: [Int32], prev: [Int32],
                                  maxChain: Int, niceMatch: Int,
                                  cap: Int) -> Int {
        let n = input.count
        guard pos + 2 < n else { return 0 }
        let h = hash3(input, pos)
        var best = 2
        var candidate = head[h]
        var chain = 0
        while candidate >= 0 && chain < maxChain {
            let dist = pos - Int(candidate)
            if dist > windowSize { break }
            if dist >= 1 {
                let l = matchLength(input, pos: pos, start: Int(candidate),
                                    cap: min(maxMatch, cap))
                if l > best {
                    best = l
                    if dist == 1 || l >= niceMatch { break }
                }
            }
            chain += 1
            candidate = prev[Int(candidate) % windowSize]
        }
        return best
    }

    /// Per-level parameters, following zlib's design. Levels 1 to 3 are
    /// greedy (no lazy matching); levels 4 to 9 use lazy matching. The chain
    /// length and the nice-match cutoff grow by level.
    private static func params(level: Int) -> Params {
        switch level {
        case 0: return Params(maxChain: 4, niceMatch: 16, lazy: false)
        case 1: return Params(maxChain: 8, niceMatch: 16, lazy: false)
        case 2: return Params(maxChain: 16, niceMatch: 32, lazy: false)
        case 3: return Params(maxChain: 32, niceMatch: 32, lazy: false)
        case 4: return Params(maxChain: 64, niceMatch: 64, lazy: true)
        case 5: return Params(maxChain: 64, niceMatch: 64, lazy: true)
        case 6: return Params(maxChain: 128, niceMatch: 128, lazy: true)
        case 7: return Params(maxChain: 256, niceMatch: 128, lazy: true)
        case 8: return Params(maxChain: 512, niceMatch: 258, lazy: true)
        default: return Params(maxChain: 1024, niceMatch: 258, lazy: true)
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
