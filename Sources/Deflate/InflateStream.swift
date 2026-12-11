import Foundation

/// A streaming DEFLATE decoder that accepts input in chunks of any size.
///
/// Keeps only the 32 KB window it needs (RFC 1951 section 3.2.5: max
/// distance 32768), so memory use is bounded regardless of output size.
/// Reports how many input bytes it used.
///
/// Usage:
///     var stream = InflateStream()
///     for chunk in chunks {
///         try stream.feed(chunk)
///         let out = stream.drain()
///     }
///     if !stream.isComplete {
///         throw DeflateError.malformed("stream incomplete")
///     }
struct InflateStream {
    private var reader: BitReader
    private var window: [UInt8]
    private var windowPos: Int
    private var totalOutput: Int
    private var endOfStream = false
    private var outputBuffer: [UInt8]

    /// The phase of the current block (for resuming after "need more input").
    private var phase: Phase = .header
    private var blockBfinal: UInt32 = 0

    /// Optional output-size limit in bytes.
    private let maxOutput: Int?
    /// Optional max expansion ratio (output / input). 0 means no limit.
    private let maxRatio: Double

    private enum Phase {
        case header
        case stored(remaining: Int)
        case fixed
        case dynamic
        case symbols(litLen: HuffmanCode, dist: HuffmanCode)
    }

    /// A generation counter that increments on every phase assignment,
    /// used to detect whether the phase changed at all.
    private var phaseGen: Int = 0

    /// Assign a new phase and bump the generation counter.
    private mutating func setPhase(_ newPhase: Phase) {
        phase = newPhase
        phaseGen += 1
    }

    /// Create a streaming decoder.
    /// - Parameters:
    ///   - maxOutput: Maximum output size in bytes, or nil for no limit.
    ///   - maxRatio: Maximum output/input ratio, or 0 for no limit.
    init(maxOutput: Int? = nil, maxRatio: Double = 0) {
        self.reader = BitReader()
        self.window = [UInt8](repeating: 0, count: Inflate.windowSize)
        self.windowPos = 0
        self.totalOutput = 0
        self.outputBuffer = []
        self.maxOutput = maxOutput
        self.maxRatio = maxRatio
    }

    /// Feed more input bytes and decode as much as possible.
    ///
    /// - Throws: `DeflateError.malformed` if the input is malformed or a
    ///   limit is exceeded.
    mutating func feed(_ bytes: [UInt8]) throws {
        reader.append(bytes)
        try decodeAvailable()
    }

    /// Return and clear the output buffer.
    mutating func drain() -> [UInt8] {
        let out = outputBuffer
        outputBuffer = []
        return out
    }

    /// Whether the stream is complete (bfinal block decoded).
    var isComplete: Bool { endOfStream }

    /// The number of input bytes consumed so far (whole bytes).
    var bytesConsumed: Int { reader.bytesConsumed }

    /// The bytes from the current position to the end (for extracting
    /// trailer data after the DEFLATE stream ends).
    var remainingBytes: [UInt8] { reader.remainingBytes }

    /// The total number of output bytes produced so far.
    var totalOutputCount: Int { totalOutput }

    // MARK: - Decoding

    private mutating func decodeAvailable() throws {
        while !endOfStream {
            let genBefore = phaseGen
            switch phase {
            case .header:
                guard reader.hasBits(3) else { return }
                let bfinal = try reader.readBits(1)
                let btype = try reader.readBitsLSB(2)
                blockBfinal = bfinal
                switch btype {
                case 0:
                    setPhase(.stored(remaining: -1))
                case 1:
                    setPhase(.fixed)
                case 2:
                    setPhase(.dynamic)
                default:
                    throw DeflateError.malformed("invalid block type \(btype)")
                }
            case .stored(let remaining):
                try decodeStored(remaining: remaining)
            case .fixed:
                try decodeFixed()
            case .dynamic:
                try decodeDynamic()
            case .symbols(let litLen, let dist):
                try decodeSymbols(litLen: litLen, dist: dist)
            }
            if case .header = phase {
                if blockBfinal == 1 { endOfStream = true }
            }
            // Break if no progress was made (phase unchanged and not
            // end-of-stream), to avoid spinning when we need more input.
            if phaseGen == genBefore && !endOfStream {
                return
            }
        }
    }

    // MARK: - Stored blocks (RFC 1951 section 3.2.3)

    /// `remaining` is -1 on first entry (header not yet read),
    /// or the number of data bytes left to read.
    private mutating func decodeStored(remaining: Int) throws {
        if remaining < 0 {
            // First entry: read and validate the 4-byte header.
            reader.alignToByte()
            guard reader.bytesRemaining >= 4 else { return }
            let b0 = try reader.peekByte(0)
            let b1 = try reader.peekByte(1)
            let b2 = try reader.peekByte(2)
            let b3 = try reader.peekByte(3)
            let len = Int(b0) | Int(b1) << 8
            let nlen = Int(b2) | Int(b3) << 8
            guard nlen == (~len & 0xFFFF) else {
                throw DeflateError.malformed("stored block LEN/NLEN mismatch")
            }
            try reader.skipBytes(4)
            if len == 0 {
                setPhase(.header)
            } else {
                setPhase(.stored(remaining: len))
            }
            return
        }
        // Read as many data bytes as available.
        let available = reader.bytesRemaining
        let toRead = min(remaining, available)
        if toRead == 0 { return }
        for _ in 0..<toRead {
            try emit(try reader.peekByte(0))
            try reader.skipBytes(1)
        }
        let newRemaining = remaining - toRead
        if newRemaining == 0 {
            setPhase(.header)
        } else {
            setPhase(.stored(remaining: newRemaining))
        }
    }

    // MARK: - Fixed and dynamic Huffman blocks

    /// Decode a Huffman code, rewinding to the start if the input runs out
    /// mid-code. Returns the symbol, or nil if more input is needed.
    ///
    /// This is what makes the streaming decoder resumable: a code that spans
    /// a chunk boundary is not consumed until it is complete.
    private mutating func decodeCode(_ code: HuffmanCode) throws -> Int? {
        let start = reader.bitPosition
        do {
            return try code.decode(&reader)
        } catch DeflateError.malformed(let msg) where msg == "ran out of bits in Huffman code" {
            reader.rewindTo(start)
            return nil
        }
    }

    private mutating func decodeFixed() throws {
        let litLen = try HuffmanCode(codeLengths: Inflate.fixedLiteralLengths)
        let dist = try HuffmanCode(codeLengths: Inflate.fixedDistanceLengths)
        setPhase(.symbols(litLen: litLen, dist: dist))
    }

    private mutating func decodeDynamic() throws {
        // The dynamic header is a variable-length run of bits. If the input
        // runs out mid-parse, rewind to the start of the block and wait for
        // more input; the re-parse is idempotent because the reader position
        // is the source of truth.
        let start = reader.bitPosition
        do {
            guard reader.hasBits(14) else { return }
            let hlit = Int(try reader.readBitsLSB(5)) + 257
            let hdist = Int(try reader.readBitsLSB(5)) + 1
            let hclen = Int(try reader.readBitsLSB(4)) + 4
            guard hlit <= 286, hdist <= 30 else {
                throw DeflateError.malformed("dynamic block code counts out of range")
            }
            guard reader.hasBits(hclen * 3) else {
                reader.rewindTo(start)
                return
            }
            var clLengths = [Int](repeating: 0, count: 19)
            for i in 0..<hclen {
                clLengths[Inflate.codeLengthOrder[i]] = Int(try reader.readBitsLSB(3))
            }
            let clCode = try HuffmanCode(codeLengths: clLengths)

            var litLenLengths = [Int](repeating: 0, count: hlit + hdist)
            var i = 0
            while i < hlit + hdist {
                guard let sym = try decodeCode(clCode) else {
                    reader.rewindTo(start)
                    return
                }
                switch sym {
                case 0...15:
                    litLenLengths[i] = sym
                    i += 1
                case 16:
                    guard i > 0 else {
                        throw DeflateError.malformed("code-length repeat with no previous length")
                    }
                    let prev = litLenLengths[i - 1]
                    guard reader.hasBits(2) else {
                        reader.rewindTo(start)
                        return
                    }
                    let n = Int(try reader.readBitsLSB(2)) + 3
                    guard i + n <= hlit + hdist else {
                        throw DeflateError.malformed("code-length repeat overruns table")
                    }
                    for _ in 0..<n {
                        litLenLengths[i] = prev
                        i += 1
                    }
                case 17:
                    guard reader.hasBits(3) else {
                        reader.rewindTo(start)
                        return
                    }
                    let n = Int(try reader.readBitsLSB(3)) + 3
                    guard i + n <= hlit + hdist else {
                        throw DeflateError.malformed("code-length repeat overruns table")
                    }
                    for _ in 0..<n {
                        litLenLengths[i] = 0
                        i += 1
                    }
                case 18:
                    guard reader.hasBits(7) else {
                        reader.rewindTo(start)
                        return
                    }
                    let n = Int(try reader.readBitsLSB(7)) + 11
                    guard i + n <= hlit + hdist else {
                        throw DeflateError.malformed("code-length repeat overruns table")
                    }
                    for _ in 0..<n {
                        litLenLengths[i] = 0
                        i += 1
                    }
                default:
                    throw DeflateError.malformed("invalid code-length symbol \(sym)")
                }
            }
            guard i == hlit + hdist else {
                throw DeflateError.malformed("code-length table incomplete")
            }
            let litLen = try HuffmanCode(codeLengths: Array(litLenLengths.prefix(hlit)))
            let dist = try HuffmanCode(codeLengths: Array(litLenLengths.dropFirst(hlit)))
            setPhase(.symbols(litLen: litLen, dist: dist))
        } catch DeflateError.malformed(let msg) where msg == "ran out of bits" {
            reader.rewindTo(start)
        }
    }

    /// Decode literal/length and distance symbols until the end-of-block
    /// symbol (256).
    private mutating func decodeSymbols(litLen: HuffmanCode, dist: HuffmanCode) throws {
        while true {
            // Save the position before the length symbol so that if the
            // copy's extra bits or distance run out of input, we can rewind
            // to before the length symbol and retry on the next feed.
            let start = reader.bitPosition
            guard let sym = try decodeCode(litLen) else { return }
            if sym < 256 {
                try emit(UInt8(sym))
            } else if sym == 256 {
                setPhase(.header)
                return
            } else {
                do {
                    try emitCopy(sym: sym, dist: dist)
                } catch DeflateError.malformed(let msg) where msg == "ran out of bits" {
                    reader.rewindTo(start)
                    return
                }
            }
        }
    }

    /// Emit a back-reference copy (RFC 1951 section 3.2.5).
    private mutating func emitCopy(sym: Int, dist: HuffmanCode) throws {
        // Length codes are 257...285 (29 codes); 286 and 287 are reserved
        // (RFC 1951 section 3.2.5) but the fixed table still assigns them
        // codes, so a corrupted stream can decode them. Reject them.
        guard (257...285).contains(sym) else {
            throw DeflateError.malformed("invalid length code \(sym)")
        }
        let (length, extraLenBits) = Inflate.lengthBase[sym - 257]
        var len = length
        if extraLenBits > 0 {
            guard reader.hasBits(extraLenBits) else {
                throw DeflateError.malformed("ran out of bits")
            }
            len += Int(try reader.readBitsLSB(extraLenBits))
        }
        let dSym = try decodeCode(dist)
        guard let dSym = dSym else {
            throw DeflateError.malformed("ran out of bits")
        }
        let (dBase, extraDistBits) = Inflate.distanceBase[dSym]
        var distance = dBase
        if extraDistBits > 0 {
            guard reader.hasBits(extraDistBits) else {
                throw DeflateError.malformed("ran out of bits")
            }
            distance += Int(try reader.readBitsLSB(extraDistBits))
        }
        guard distance <= totalOutput else {
            throw DeflateError.malformed("distance \(distance) exceeds output so far")
        }
        let start = (totalOutput - distance) % Inflate.windowSize
        for j in 0..<len {
            let src = (start + j) % Inflate.windowSize
            try emit(window[src])
        }
    }

    // MARK: - Output

    /// Write a single byte to the window and output buffer.
    private mutating func emit(_ byte: UInt8) throws {
        if let max = maxOutput, totalOutput >= max {
            throw DeflateError.malformed("output size limit exceeded (\(max) bytes)")
        }
        if maxRatio > 0 {
            let consumed = reader.bytesConsumed
            if consumed > 0 {
                let ratio = Double(totalOutput + 1) / Double(consumed)
                if ratio > maxRatio {
                    throw DeflateError.malformed(
                        "expansion ratio \(String(format: "%.1f", ratio)) exceeds limit \(String(format: "%.1f", maxRatio))"
                    )
                }
            }
        }
        window[windowPos] = byte
        windowPos += 1
        if windowPos == Inflate.windowSize { windowPos = 0 }
        totalOutput += 1
        outputBuffer.append(byte)
    }
}
