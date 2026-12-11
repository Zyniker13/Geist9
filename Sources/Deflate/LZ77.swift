import Foundation

/// LZ77 matching over the 32 KB sliding window (RFC 1951 section 3.2.2).
enum LZ77 {
    /// Find back-references in the input. Stub until levels 1-9 are built.
    static func match(input: [UInt8], level: Int) -> [Token] {
        fatalError("LZ77.match not implemented yet")
    }
}
