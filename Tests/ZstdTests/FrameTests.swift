import XCTest
@testable import Zstd

/// Tests for the frame parser and raw/RLE block decoder (M1).
final class FrameTests: XCTestCase {
    /// Builds a frame header with no dictionary, no checksum, and a window
    /// descriptor byte of 0x00 (the smallest window). The frame content size
    /// code is 0, so no content size follows.
    private func plainFrameHeader() -> [UInt8] {
        // Descriptor 0x00: no flags, not single segment, no content size.
        // Window descriptor 0x00: windowLog 10, mantissa 0.
        return [0x00, 0x00]
    }

    func testRawBlock() throws {
        // Build a frame with one raw block containing "Hello".
        let input: [UInt8] = Array("Hello".utf8)
        var frame: [UInt8] = [0x28, 0xB5, 0x2F, 0xFD] // magic
        frame.append(contentsOf: plainFrameHeader())
        // Block header: last block, raw type, size 5.
        // last=1, type=00, size=5 -> (1) | (0 << 1) | (5 << 3) = 0x29
        frame.append(0x29)
        frame.append(0x00)
        frame.append(0x00)
        frame.append(contentsOf: input)

        var decoder = ZstdDecoder(frame)
        let output = try decoder.decode()
        XCTAssertEqual(output, input)
    }

    func testRLEBlock() throws {
        // Build a frame with one RLE block: 10 bytes of 'A'.
        var frame: [UInt8] = [0x28, 0xB5, 0x2F, 0xFD]
        frame.append(contentsOf: plainFrameHeader())
        // Block header: last block, RLE type (01), size 10.
        // (1) | (1 << 1) | (10 << 3) = 0x53
        frame.append(0x53)
        frame.append(0x00)
        frame.append(0x00)
        frame.append(0x41) // 'A'

        var decoder = ZstdDecoder(frame)
        let output = try decoder.decode()
        XCTAssertEqual(output.count, 10)
        XCTAssertEqual(output, Array(repeatElement(0x41, count: 10)))
    }

    func testSingleSegmentFrame() throws {
        // A single-segment frame carries its content size in the descriptor's
        // bits 6-7 and always has a content size field. With code 0 the size
        // is one byte.
        var frame: [UInt8] = [0x28, 0xB5, 0x2F, 0xFD]
        frame.append(0x20) // single segment, content size code 0 (1 byte)
        frame.append(0x05) // content size: 5
        frame.append(0x29) // last, raw, size 5
        frame.append(0x00)
        frame.append(0x00)
        frame.append(contentsOf: Array("Hello".utf8))

        var decoder = ZstdDecoder(frame)
        let output = try decoder.decode()
        XCTAssertEqual(output, Array("Hello".utf8))
    }

    func testSkippableFrame() throws {
        // Build a frame with a skippable frame followed by a raw block.
        var frame: [UInt8] = []
        // Skippable frame: magic 0x184D2A50, size 4, payload "test".
        frame.append(contentsOf: [0x50, 0x2A, 0x4D, 0x18])
        frame.append(contentsOf: [0x04, 0x00, 0x00, 0x00])
        frame.append(contentsOf: Array("test".utf8))
        // Raw block: "World".
        frame.append(contentsOf: [0x28, 0xB5, 0x2F, 0xFD])
        frame.append(contentsOf: plainFrameHeader())
        frame.append(0x29) // last, raw, size 5
        frame.append(0x00)
        frame.append(0x00)
        frame.append(contentsOf: Array("World".utf8))

        var decoder = ZstdDecoder(frame)
        let output = try decoder.decode()
        XCTAssertEqual(output, Array("World".utf8))
    }

    func testInvalidMagic() {
        var decoder = ZstdDecoder([0x00, 0x00, 0x00, 0x00])
        XCTAssertThrowsError(try decoder.decode()) { error in
            guard let zstdError = error as? ZstdError else {
                XCTFail("expected ZstdError")
                return
            }
            // Should be invalidMagic or truncated.
            XCTAssertTrue(zstdError == .invalidMagic || zstdError == .truncated)
        }
    }
}
