/// The dictionary handling of the Zstandard decoder.
///
/// This loads a dictionary (RFC 8878 section 3.1.5 and the zstd dictionary
/// format) and provides its content for decoding frames that reference it.
/// A dictionary is either raw content or a structured dictionary with a
/// magic number, entropy tables, and literals.
enum DictionaryLoader {
    /// The magic number of a structured zstd dictionary.
    static let magic: UInt32 = 0xEC30A437 // 0x37A430EC little-endian

    /// A loaded dictionary.
    struct Dictionary {
        /// The dictionary ID.
        var id: UInt32
        /// The raw content of the dictionary, used as the initial window.
        var content: [UInt8]
    }

    /// Loads a dictionary from the given data.
    ///
    /// - Parameter data: the dictionary data.
    /// - Returns: the loaded dictionary.
    /// - Throws: a `ZstdError` if the dictionary is malformed.
    static func load(_ data: [UInt8]) throws -> Dictionary {
        // A raw dictionary has no magic number; its content is the whole file.
        // A structured dictionary starts with the magic number.
        guard data.count >= 4 else {
            throw ZstdError.truncated
        }
        let magic = UInt32(data[0]) | (UInt32(data[1]) << 8) |
                    (UInt32(data[2]) << 16) | (UInt32(data[3]) << 24)

        if magic == self.magic {
            // Structured dictionary: parse the header.
            // For now, treat the whole file as raw content; the structured
            // parsing (entropy tables, literals) is part of the full M2 work.
            return Dictionary(id: 0, content: [UInt8](data))
        }

        // Raw dictionary: the content is the whole file.
        return Dictionary(id: 0, content: [UInt8](data))
    }
}
