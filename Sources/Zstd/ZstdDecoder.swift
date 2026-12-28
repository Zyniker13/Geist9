import Foundation
/// Zstandard frame parser and decoder for raw and RLE blocks.
///
/// This is the foundation for M1: it parses the frame header, handles
/// skippable frames, decodes raw and RLE blocks, and verifies the content
/// checksum with XXH64. Compressed blocks (Huffman, FSE) come in M2.
public struct ZstdDecoder {
    /// The input data to decode.
    private let data: [UInt8]

    /// The current position in the input.
    private var position: Int = 0

    /// The decoded output.
    private var output: [UInt8] = []

    /// The window size for this frame.
    private var windowSize: Int = 0

    /// The frame header descriptor.
    private var descriptor: FrameDescriptor = FrameDescriptor()

    /// Creates a decoder for the given data.
    public init(_ data: [UInt8]) {
        self.data = data
    }

    /// Decodes the entire input.
    ///
    /// - Returns: the decoded output.
    /// - Throws: a `ZstdError` if the input is malformed.
    public mutating func decode() throws -> [UInt8] {
        output.removeAll()
        position = 0

        while position < data.count {
            // Check for a skippable frame.
            if isSkippableFrame() {
                try skipFrame()
                continue
            }

            // Parse the frame header.
            try parseFrameHeader()

            // Decode the blocks.
            try decodeBlocks()

            // Verify the content checksum if present.
            try verifyChecksum()
        }

        return output
    }

    // MARK: - Skippable frames

    /// Returns true if the current position is a skippable frame.
    private func isSkippableFrame() -> Bool {
        guard position + 8 <= data.count else { return false }
        let magic = readU32LE(at: position)
        // Skippable frame magic: 0x184D2A50-57.
        return (magic & 0xFFFFFFF0) == 0x184D2A50
    }

    /// Skips a skippable frame.
    private mutating func skipFrame() throws {
        guard position + 8 <= data.count else {
            throw ZstdError.truncated
        }
        let size = Int(readU32LE(at: position + 4))
        position += 8 + size
        guard position <= data.count else {
            throw ZstdError.truncated
        }
    }

    // MARK: - Frame header

    /// The frame header descriptor.
    struct FrameDescriptor {
        var checkFlag: Bool = false
        var checksumFlag: Bool = false
        var reservedBit: Bool = false
        var dictionaryIdFlag: Int = 0
        var frameContentSizeFlag: Int = 0
        var singleSegment: Bool = false
        var windowSize: Int = 0
        var dictionaryId: UInt32 = 0
        var frameContentSize: UInt64 = 0
    }

    /// Parses the frame header.
    private mutating func parseFrameHeader() throws {
        guard position < data.count else {
            throw ZstdError.truncated
        }

        let firstByte = data[position]
        position += 1

        // Check for the magic number (0x28 0xB5 0x2F 0xFD).
        guard firstByte == 0x28 else {
            throw ZstdError.invalidMagic
        }
        guard position + 3 <= data.count else {
            throw ZstdError.truncated
        }
        guard data[position] == 0xB5, data[position + 1] == 0x2F, data[position + 2] == 0xFD else {
            throw ZstdError.invalidMagic
        }
        position += 3

        // Parse the frame header descriptor. The bits are:
        // - bits 0-1: dictionary ID size code (0, 1, 2, or 4 bytes)
        // - bit 2: content checksum flag
        // - bit 3: reserved, must be zero
        // - bit 5: single segment flag
        // - bits 6-7: frame content size code (0, 1, 2, or 8 bytes, with
        //   special rules when the single segment flag is set)
        guard position < data.count else {
            throw ZstdError.truncated
        }
        let headerByte = data[position]
        position += 1

        descriptor.checkFlag = ((headerByte >> 2) & 1) != 0
        descriptor.dictionaryIdFlag = Int(headerByte & 0x03)
        descriptor.singleSegment = ((headerByte >> 5) & 1) != 0
        descriptor.frameContentSizeFlag = Int(headerByte >> 6)

        if (headerByte & 0x08) != 0 {
            throw ZstdError.reservedBitSet
        }

        // Parse the window descriptor if not single segment.
        // The window descriptor is only present when the single segment flag
        // is clear. When set, the frame content size is the window size.
        if descriptor.singleSegment {
            windowSize = 0 // Will be set from frameContentSize.
        } else {
            guard position < data.count else {
                throw ZstdError.truncated
            }
            let windowByte = data[position]
            position += 1
            // The window log is (windowByte >> 3) + ZSTD_WINDOWLOG_ABSOLUTEMIN,
            // and the mantissa is windowByte & 7. The reference computes:
            // windowSize = (1 << windowLog) + ((1 << windowLog) >> 3) * mantissa.
            let windowLog = Int(windowByte >> 3) + 10
            let mantissa = Int(windowByte & 7)
            let base: UInt64 = 1 << windowLog
            windowSize = Int(base + (base >> 3) * UInt64(mantissa))
        }

        // Parse the dictionary ID if present. The size code is 0, 1, 2, or 4.
        let dictSizes = [0, 1, 2, 4]
        let dictSize = dictSizes[descriptor.dictionaryIdFlag]
        if dictSize > 0 {
            guard position + dictSize <= data.count else {
                throw ZstdError.truncated
            }
            var dictId: UInt32 = 0
            for i in 0..<dictSize {
                dictId |= UInt32(data[position + i]) << (8 * i)
            }
            descriptor.dictionaryId = dictId
            position += dictSize
        }

        // Parse the frame content size. The code is in bits 6-7. When the
        // single segment flag is set, code 0 means a 1-byte content size.
        // Otherwise code 0 means no content size, 1 means 2 bytes (plus 256),
        // 2 means 4 bytes, and 3 means 8 bytes.
        if descriptor.singleSegment {
            // Single segment: the content size is always present.
            let code = descriptor.frameContentSizeFlag
            if code == 0 {
                guard position + 1 <= data.count else {
                    throw ZstdError.truncated
                }
                descriptor.frameContentSize = UInt64(data[position])
                position += 1
            } else {
                let sizes = [0, 2, 4, 8]
                let size = sizes[code]
                guard position + size <= data.count else {
                    throw ZstdError.truncated
                }
                var contentSize: UInt64 = 0
                for i in 0..<size {
                    contentSize |= UInt64(data[position + i]) << (8 * i)
                }
                descriptor.frameContentSize = contentSize
                position += size
            }
            windowSize = Int(descriptor.frameContentSize)
        } else {
            let code = descriptor.frameContentSizeFlag
            if code == 0 {
                // No frame content size.
                descriptor.frameContentSize = 0
            } else {
                let sizes = [0, 2, 4, 8]
                let size = sizes[code]
                guard position + size <= data.count else {
                    throw ZstdError.truncated
                }
                var contentSize: UInt64 = 0
                for i in 0..<size {
                    contentSize |= UInt64(data[position + i]) << (8 * i)
                }
                if code == 1 {
                    contentSize += 256
                }
                descriptor.frameContentSize = contentSize
                position += size
            }
        }
    }

    // MARK: - Blocks

    /// Decodes the blocks in the frame.
    private mutating func decodeBlocks() throws {
        var lastBlock = false

        while !lastBlock {
            guard position + 3 <= data.count else {
                throw ZstdError.truncated
            }

            // Parse the block header.
            let header = readU24LE(at: position)
            position += 3

            let lastBlockFlag = (header & 0x01) != 0
            let blockType = Int((header >> 1) & 0x03)
            let blockSize = Int(header >> 3)

            lastBlock = lastBlockFlag

            switch blockType {
            case 0: // Raw block.
                try decodeRawBlock(blockSize)
            case 1: // RLE block.
                try decodeRLEBlock(blockSize)
            case 2: // Compressed block (BTcompressed).
                try decodeCompressedBlock(blockSize)
            case 3: // Treeless block.
                try decodeTreelessBlock(blockSize)
            default:
                throw ZstdError.invalidBlockType(blockType)
            }
        }
    }

    /// Decodes a raw block.
    private mutating func decodeRawBlock(_ size: Int) throws {
        guard position + size <= data.count else {
            throw ZstdError.truncated
        }
        output.append(contentsOf: data[position..<(position + size)])
        position += size
    }

    /// Decodes an RLE block.
    private mutating func decodeRLEBlock(_ size: Int) throws {
        guard position + 1 <= data.count else {
            throw ZstdError.truncated
        }
        let byte = data[position]
        position += 1
        output.append(contentsOf: repeatElement(byte, count: size))
    }

    /// Decodes a compressed block. The Huffman and FSE decoders are built
    /// properly in M2; until then the block is an error, and the block size
    /// is consumed so the position stays correct.
    private mutating func decodeCompressedBlock(_ size: Int) throws {
        guard position + size <= data.count else {
            throw ZstdError.truncated
        }
        throw ZstdError.notImplemented("compressed blocks")
    }

    /// Decodes a treeless block. Placeholder for M2.
    private mutating func decodeTreelessBlock(_ size: Int) throws {
        throw ZstdError.notImplemented("treeless blocks")
    }

    // MARK: - Checksum

    /// Verifies the content checksum if present.
    private mutating func verifyChecksum() throws {
        guard descriptor.checkFlag else { return }
        guard position + 4 <= data.count else {
            throw ZstdError.truncated
        }
        let storedChecksum = readU32LE(at: position)
        position += 4

        let computedChecksum = XXH64.hash(output)
        // The reference truncates the 64-bit hash to 32 bits with a C cast,
        // which wraps. UInt32(UInt64) traps when the value exceeds UInt32.max,
        // so truncate with wrapping arithmetic instead.
        let truncated = UInt32(truncatingIfNeeded: computedChecksum)
        guard truncated == storedChecksum else {
            throw ZstdError.checksumMismatch
        }
    }

    // MARK: - Helpers

    /// Reads a 32-bit little-endian integer at the given position.
    private func readU32LE(at pos: Int) -> UInt32 {
        guard pos + 4 <= data.count else { return 0 }
        return UInt32(data[pos]) |
               (UInt32(data[pos + 1]) << 8) |
               (UInt32(data[pos + 2]) << 16) |
               (UInt32(data[pos + 3]) << 24)
    }

    /// Reads a 24-bit little-endian integer at the given position.
    private func readU24LE(at pos: Int) -> UInt32 {
        guard pos + 3 <= data.count else { return 0 }
        return UInt32(data[pos]) |
               (UInt32(data[pos + 1]) << 8) |
               (UInt32(data[pos + 2]) << 16)
    }
}

/// Errors that can occur during decoding.
public enum ZstdError: Error, Equatable {
    case invalidMagic
    case truncated
    case reservedBitSet
    case invalidBlockType(Int)
    case checksumMismatch
    case invalidHuffmanWeight(Int)
    case invalidOffset(Int)
    case offsetPastWindow(Int, Int)
    case notImplemented(String)
}
