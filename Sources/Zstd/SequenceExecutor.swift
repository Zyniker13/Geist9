/// The sequence execution of a Zstandard compressed block.
///
/// This executes the sequences (RFC 8878 section 3.1.3): each sequence has a
/// literal length, a match length, and an offset. The decoder copies the
/// literals, then copies the match from the window (which may overlap the
/// current output, for offsets smaller than the match length).
struct SequenceExecutor {
    /// A decoded sequence.
    struct Sequence {
        /// The literal length.
        var literalLength: Int
        /// The match length.
        var matchLength: Int
        /// The offset back into the output.
        var offset: Int
    }

    /// The repeat offsets, for the offset code 0 case.
    var repeatOffsets: [Int]

    /// Creates an executor with the given initial repeat offsets.
    init(repeatOffsets: [Int] = [0, 1, 4, 8, 16]) {
        self.repeatOffsets = repeatOffsets
    }

    /// Executes one sequence, appending its literals and match to the output.
    ///
    /// - Parameters:
    ///   - sequence: the sequence to execute.
    ///   - literals: the literals buffer to consume from.
    ///   - output: the output buffer to append to.
    /// - Throws: a `ZstdError` if the sequence is malformed.
    mutating func execute(_ sequence: Sequence, literals: inout [UInt8], output: inout [UInt8]) throws {
        // Copy the literals.
        guard literals.count >= sequence.literalLength else {
            throw ZstdError.truncated
        }
        output.append(contentsOf: literals.prefix(sequence.literalLength))
        literals.removeFirst(sequence.literalLength)

        // Copy the match from the window. The offset is into the output
        // built so far (including the literals just copied).
        guard sequence.offset > 0 else {
            throw ZstdError.invalidOffset(sequence.offset)
        }
        guard sequence.offset <= output.count else {
            throw ZstdError.offsetPastWindow(sequence.offset, output.count)
        }
        let start = output.count - sequence.offset
        // The match may overlap the current output, so copy byte by byte.
        for i in 0..<sequence.matchLength {
            output.append(output[start + (i % sequence.offset)])
        }

        // Update the repeat offsets: the most recent offset becomes the
        // first repeat offset.
        repeatOffsets.insert(sequence.offset, at: 0)
        if repeatOffsets.count > 5 {
            repeatOffsets.removeLast()
        }
    }
}
