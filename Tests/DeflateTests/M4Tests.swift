@testable import Deflate
import Foundation
import XCTest

final class M4Tests: XCTestCase {

    /// RFC 1951 section 3.2.3: a level-0 stream is stored blocks. Encoding
    /// then decoding must return the original bytes for every wrapper.
    func testLevel0RoundTrip_RFC1951_Section323() throws {
        func pattern(_ n: Int) -> [UInt8] {
            (0 ..< n).map { UInt8($0 % 251) }
        }
        let inputs: [[UInt8]] = [
            [],
            [0x41],
            [0x41, 0x42, 0x43, 0x44],
            pattern(100),
            pattern(65535),
            pattern(65536),
            pattern(70000),
            Array(repeating: 0x00, count: 200000),
        ]
        for wrapper in Wrapper.allCases {
            for input in inputs {
                let compressed = try Deflate.deflate(input, level: 0, wrapper: wrapper)
                let decoded = try Deflate.inflate(compressed, wrapper: wrapper)
                XCTAssertEqual(decoded, input, "wrapper \(wrapper), size \(input.count)")
            }
        }
    }

    /// RFC 1951 section 3.2.3: the stored-block header is bfinal (1 bit),
    /// btype 00 (2 bits), then the bit stream is padded to a byte boundary,
    /// then LEN (16, LSB-first) and NLEN (16, LSB-first). For a single stored
    /// block of length L the header is 5 bytes: [bfinal, LEN low, LEN high,
    /// NLEN low, NLEN high].
    func testLevel0StoredHeader_RFC1951_Section323() throws {
        let input = (0 ..< 100).map { UInt8($0) }
        let raw = try Deflate.deflate(input, level: 0, wrapper: .raw)
        // bfinal=1, btype=00 -> first byte 0x01. LEN=100 (0x0064), NLEN=0xFF9B.
        // Bytes: 01 64 00 9B FF.
        XCTAssertEqual(raw.count, 5 + 100)
        XCTAssertEqual(Array(raw.prefix(5)), [0x01, 0x64, 0x00, 0x9B, 0xFF])
        XCTAssertEqual(Array(raw.dropFirst(5)), input)
    }

    /// RFC 1951 section 3.2.3: input longer than 65535 bytes is split into
    /// multiple stored blocks, each with bfinal=0 except the last.
    func testLevel0MultiBlock_RFC1951_Section323() throws {
        let input = (0 ..< 70000).map { UInt8($0 % 251) }
        let raw = try Deflate.deflate(input, level: 0, wrapper: .raw)
        // Block 1: header 5 bytes + 65535 data. Block 2: header 5 + 4465.
        XCTAssertEqual(raw.count, 5 + 65535 + 5 + 4465)
        // Block 1 header: bfinal=0, LEN=65535 (0xFFFF), NLEN=0x0000.
        // Bytes: 00 FF FF 00 00.
        XCTAssertEqual(Array(raw.prefix(5)), [0x00, 0xFF, 0xFF, 0x00, 0x00])
        // Block 2 header starts at 5 + 65535: bfinal=1, LEN=4465 (0x1171).
        let second = 5 + 65535
        XCTAssertEqual(raw[second], 0x01)
        XCTAssertEqual(raw[second + 1], 0x71) // LEN low (4465 = 0x1171)
        XCTAssertEqual(raw[second + 2], 0x11) // LEN high
    }

    /// A level-0 stream must decode with any conforming decoder. Verify the
    /// raw stored stream against the one-shot reference decoder.
    func testLevel0MatchesReferenceDecoder_RFC1951_Section323() throws {
        let input = (0 ..< 5000).map { UInt8($0 % 251) }
        let raw = try Deflate.deflate(input, level: 0, wrapper: .raw)
        let decoded = try Inflate.decode(raw)
        XCTAssertEqual(decoded, input)
    }
}
