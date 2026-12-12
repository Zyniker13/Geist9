import Foundation

/// Compressed-block emission: fixed and dynamic Huffman blocks (RFC 1951
/// sections 3.2.4 and 3.2.6). For each block the encoder emits the fixed
/// and the dynamic variant and keeps the smaller.
enum CompressedBlocks {
    static let maxCodeLength = 15
    static let maxBlockTokens = 65535

    /// Encode tokens as one or more compressed blocks. `finalBlock` controls
    /// the `bfinal` flag on the last block: `true` ends the DEFLATE stream,
    /// `false` leaves it open for more blocks (used by the streaming encoder
    /// on a `flush`).
    static func encode(tokens: [Token], finalBlock: Bool = true) -> [UInt8] {
        var w = BitWriter()
        encodeInto(w: &w, tokens: tokens, finalBlock: finalBlock)
        return w.finalized()
    }

    /// Encode tokens into an existing `BitWriter`, continuing from its current
    /// bit position. Used by the streaming encoder so the empty stored block
    /// on a `flush` lands in the zero-padding of a mid-byte compressed block.
    static func encodeInto(w: inout BitWriter, tokens: [Token], finalBlock: Bool = true) {
        let blocks = split(tokens: tokens)
        for (i, block) in blocks.enumerated() {
            let isLast = (i == blocks.count - 1)
            let bfinal = (isLast && finalBlock) ? 1 : 0
            emitBlock(w: &w, tokens: block, bfinal: bfinal)
        }
    }

    /// Split tokens into blocks of at most `maxBlockTokens`.
    private static func split(tokens: [Token]) -> [[Token]] {
        if tokens.count <= maxBlockTokens { return [tokens] }
        var blocks: [[Token]] = []
        var start = 0
        while start < tokens.count {
            let end = min(start + maxBlockTokens, tokens.count)
            blocks.append(Array(tokens[start ..< end]))
            start = end
        }
        return blocks
    }

    /// Emit one block, choosing fixed or dynamic by encoded size.
    ///
    /// The winner is decided by an exact analytic bit count (header plus the
    /// sum of the code lengths over the symbol frequencies, plus the extra
    /// bits), so only the chosen variant's symbols are ever emitted. This is
    /// the same comparison the two-encoding approach made on
    /// `bitCountWritten`, so the output is byte-identical.
    private static func emitBlock(w: inout BitWriter, tokens: [Token], bfinal: Int) {
        let (litFreq, distFreq, extraBits) = frequencies(tokens: tokens)
        let litLengths = HuffmanBuilder.buildLengthLimited(frequencies: litFreq, maxLen: maxCodeLength)
        var distLengths = HuffmanBuilder.buildLengthLimited(frequencies: distFreq, maxLen: maxCodeLength)
        // A DEFLATE distance code must have at least one symbol (RFC 1951
        // section 3.2.4). When a block has no matches the distance table is
        // all-zero; give symbol 0 a single 1-bit code so the code is valid.
        if !distLengths.contains(where: { $0 > 0 }) {
            distLengths[0] = 1
        }
        let fixedBits = 3 + weightedBits(freq: litFreq, lengths: Inflate.fixedLiteralLengths)
            + weightedBits(freq: distFreq, lengths: Inflate.fixedDistanceLengths) + extraBits
        let dynamicBits = 3 + headerBits(litLengths: litLengths, distLengths: distLengths)
            + weightedBits(freq: litFreq, lengths: litLengths)
            + weightedBits(freq: distFreq, lengths: distLengths) + extraBits
        if dynamicBits <= fixedBits {
            var out = BitWriter()
            out.writeBits(bfinal, count: 1)
            out.writeBits(10, count: 2)
            emitHeader(out: &out, litLengths: litLengths, distLengths: distLengths)
            let litCodes = HuffmanCode.codes(lengths: litLengths)
            let distCodes = HuffmanCode.codes(lengths: distLengths)
            emitSymbols(out: &out, tokens: tokens, litCodes: litCodes,
                        distCodes: distCodes, litLengths: litLengths,
                        distLengths: distLengths)
            w.appendState(from: out)
        } else {
            var out = BitWriter()
            out.writeBits(bfinal, count: 1)
            out.writeBits(01, count: 2)
            let litCodes = HuffmanCode.codes(lengths: Inflate.fixedLiteralLengths)
            let distCodes = HuffmanCode.codes(lengths: Inflate.fixedDistanceLengths)
            emitSymbols(out: &out, tokens: tokens, litCodes: litCodes,
                        distCodes: distCodes,
                        litLengths: Inflate.fixedLiteralLengths,
                        distLengths: Inflate.fixedDistanceLengths)
            w.appendState(from: out)
        }
    }

    /// Sum of `freq[i] * lengths[i]` over the overlapping prefix.
    private static func weightedBits(freq: [Int], lengths: [Int]) -> Int {
        var total = 0
        let count = min(freq.count, lengths.count)
        for i in 0 ..< count { total += freq[i] * lengths[i] }
        return total
    }

    /// Symbol frequencies for a block. Every compressed block ends with the
    /// end-of-block symbol 256 (RFC 1951 section 3.2.3), so it is counted once.
    /// Also returns the total number of extra bits the matches carry, so the
    /// fixed/dynamic size comparison can be done analytically.
    private static func frequencies(tokens: [Token]) -> ([Int], [Int], Int) {
        var lit = [Int](repeating: 0, count: 288)
        var dist = [Int](repeating: 0, count: 30)
        var extra = 0
        for t in tokens {
            switch t {
            case .literal(let b):
                lit[Int(b)] += 1
            case .match(let length, let distance):
                let lc = lengthCode(length)
                let dc = distanceCode(distance)
                lit[lc] += 1
                dist[dc] += 1
                extra += Inflate.lengthBase[lc - 257].1
                extra += Inflate.distanceBase[dc].1
            }
        }
        lit[256] += 1
        return (lit, dist, extra)
    }

    /// The exact bit count of the dynamic header (RFC 1951 section 3.2.7),
    /// mirroring `emitHeader` so the fixed/dynamic choice is exact.
    private static func headerBits(litLengths: [Int], distLengths: [Int]) -> Int {
        var hlit = litLengths.count
        while hlit > 257 && litLengths[hlit - 1] == 0 { hlit -= 1 }
        var hdist = distLengths.count
        while hdist > 1 && distLengths[hdist - 1] == 0 { hdist -= 1 }
        var seq = Array(litLengths[0 ..< hlit])
        seq.append(contentsOf: distLengths[0 ..< hdist])
        let plan = rlePlan(seq)
        let clLengths = codeLengths(plan: plan)
        var hclen = 4
        for i in 0 ..< 19 {
            if clLengths[Inflate.codeLengthOrder[i]] > 0 { hclen = i + 1 }
        }
        var bits = 14 + hclen * 3
        for (sym, _, extraBits) in plan {
            bits += clLengths[sym] + extraBits
        }
        return bits
    }

    // MARK: - Dynamic header (RFC 1951 section 3.2.7)

    /// Emit the dynamic header: HLIT, HDIST, HCLEN, then the code-length
    /// code lengths (RFC 1951 section 3.2.7).
    private static func emitHeader(out: inout BitWriter,
                                   litLengths: [Int], distLengths: [Int]) {
        // Trim trailing zero lengths.
        var hlit = litLengths.count
        while hlit > 257 && litLengths[hlit - 1] == 0 { hlit -= 1 }
        var hdist = distLengths.count
        while hdist > 1 && distLengths[hdist - 1] == 0 { hdist -= 1 }
        var seq = Array(litLengths[0 ..< hlit])
        seq.append(contentsOf: distLengths[0 ..< hdist])
        // Plan the RLE sequence, then build the code-length code from the
        // actual symbol frequencies it uses (RFC 1951 section 3.2.7).
        let plan = rlePlan(seq)
        let clLengths = codeLengths(plan: plan)
        let clCodes = HuffmanCode.codes(lengths: clLengths)
        // Transmit only the code-length code lengths that are non-zero, in
        // codeLengthOrder, trimming trailing zeros (RFC 1951 section 3.2.7:
        // HCLEN = number transmitted, minimum 4).
        var hclen = 4
        for i in 0 ..< 19 {
            if clLengths[Inflate.codeLengthOrder[i]] > 0 { hclen = i + 1 }
        }
        out.writeBits(hlit - 257, count: 5)
        out.writeBits(hdist - 1, count: 5)
        out.writeBits(hclen - 4, count: 4)
        for i in 0 ..< hclen {
            let sym = Inflate.codeLengthOrder[i]
            out.writeBits(clLengths[sym], count: 3)
        }
        // The code-length code itself, with run-length encoding.
        for (sym, extra, bits) in plan {
            out.writeCode(clCodes[sym], length: clLengths[sym])
            if bits > 0 { out.writeBits(extra, count: bits) }
        }
    }

    /// The RLE plan for a code-length sequence: (symbol, extra, extraBits).
    private static func rlePlan(_ seq: [Int]) -> [(Int, Int, Int)] {
        var plan: [(Int, Int, Int)] = []
        var i = 0
        while i < seq.count {
            let len = seq[i]
            if len == 0 {
                var run = 0
                while i < seq.count && seq[i] == 0 { run += 1; i += 1 }
                // Symbol 18 repeats 11–38 zeros (7 extra bits); use maximal
                // runs so a long zero stretch costs few symbols (RFC 1951
                // section 3.2.7). Symbol 17 covers 3–10, symbol 0 one zero.
                while run >= 11 {
                    let take = min(run, 38)
                    plan.append((18, take - 11, 7))
                    run -= take
                }
                if run >= 3 { plan.append((17, run - 3, 3)); run = 0 }
                while run > 0 { plan.append((0, 0, 0)); run -= 1 }
            } else {
                plan.append((len, 0, 0))
                i += 1
            }
        }
        return plan
    }

    /// The 19 code-length code lengths (symbols 0...18), built from the
    /// actual RLE symbol frequencies (RFC 1951 section 3.2.7).
    private static func codeLengths(plan: [(Int, Int, Int)]) -> [Int] {
        var freq = [Int](repeating: 0, count: 19)
        for (sym, _, _) in plan { freq[sym] += 1 }
        return HuffmanBuilder.buildLengthLimited(frequencies: freq, maxLen: 7)
    }

    // MARK: - Symbol emission

    private static func emitSymbols(out: inout BitWriter, tokens: [Token],
                                    litCodes: [Int], distCodes: [Int],
                                    litLengths: [Int], distLengths: [Int]) {
        for t in tokens {
            switch t {
            case .literal(let b):
                let sym = Int(b)
                out.writeCode(litCodes[sym], length: litLengths[sym])
            case .match(let length, let distance):
                let lsym = lengthCode(length)
                out.writeCode(litCodes[lsym], length: litLengths[lsym])
                let (lBase, lExtra) = Inflate.lengthBase[lsym - 257]
                if lExtra > 0 { out.writeBits(length - lBase, count: lExtra) }
                let dsym = distanceCode(distance)
                out.writeCode(distCodes[dsym], length: distLengths[dsym])
                let (dBase, dExtra) = Inflate.distanceBase[dsym]
                if dExtra > 0 { out.writeBits(distance - dBase, count: dExtra) }
            }
        }
        // End-of-block symbol 256.
        let eob = 256
        out.writeCode(litCodes[eob], length: litLengths[eob])
    }

    // MARK: - Code tables

    /// O(1) length-code lookup: index 0...258 maps a match length to its
    /// symbol 257...285 (RFC 1951 section 3.2.5). Built once from the same
    /// base/extra table the decoder uses, so it agrees with it exactly.
    private static let lengthCodeTable: [Int] = {
        var t = [Int](repeating: 0, count: 259)
        for i in 0 ..< Inflate.lengthBase.count {
            let (base, extra) = Inflate.lengthBase[i]
            let next = i + 1 < Inflate.lengthBase.count ? Inflate.lengthBase[i + 1].0 : 259
            for l in base ..< next { t[l] = 257 + i }
        }
        return t
    }()

    /// O(1) distance-code lookup: index 1...32768 maps a distance to its
    /// symbol 0...29 (RFC 1951 section 3.2.5). Built once from the same
    /// base/extra table the decoder uses, so it agrees with it exactly.
    private static let distanceCodeTable: [Int] = {
        var t = [Int](repeating: 0, count: 32769)
        for i in 0 ..< Inflate.distanceBase.count {
            let (base, extra) = Inflate.distanceBase[i]
            let next = i + 1 < Inflate.distanceBase.count ? Inflate.distanceBase[i + 1].0 : 32769
            for d in base ..< next { t[d] = i }
        }
        return t
    }()

    /// Length code for a match length 3...258 (symbol 257...285).
    private static func lengthCode(_ length: Int) -> Int {
        return lengthCodeTable[length]
    }

    /// Distance code for a distance 1...32768 (symbol 0...29).
    private static func distanceCode(_ distance: Int) -> Int {
        return distanceCodeTable[distance]
    }
}
