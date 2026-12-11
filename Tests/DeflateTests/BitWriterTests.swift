@testable import Deflate
import Foundation
import XCTest

final class BitWriterTests: XCTestCase {

    /// RFC 1951 section 3.1.1: fixed-width fields and extra bits are written
    /// least-significant bit first. Writing then reading the same bits must
    /// return the original value.
    func testWriteBitsLSBFirst_RFC1951_Section311() throws {
        var w = BitWriter()
        w.writeBits(0xAB, count: 8)
        let bytes = w.finalized()
        XCTAssertEqual(bytes, [0xAB])
        var r = BitReader(bytes)
        XCTAssertEqual(try r.readBitsLSB(8), 0xAB)
    }

    /// A value written LSB-first must round-trip through the reader's
    /// LSB-first read for widths that do not fill a byte.
    func testWriteBitsRoundTrip_RFC1951_Section311() throws {
        for count in 1...16 {
            let value = Int.random(in: 0 ..< (1 << count))
            var w = BitWriter()
            w.writeBits(value, count: count)
            w.writeBits(0, count: 8 - (count % 8)) // pad to a byte
            let bytes = w.finalized()
            var r = BitReader(bytes)
            XCTAssertEqual(try r.readBitsLSB(count), UInt32(value), "count \(count)")
        }
    }

    /// RFC 1951 section 3.1.1: a Huffman code is written most-significant bit
    /// first, so the code's top bit becomes the least significant bit of the
    /// output byte. The decoder reads it back with its MSB-first read.
    func testWriteCodeMSBFirst_RFC1951_Section311() throws {
        // Code 0b101 (5) of length 3, then pad to a byte.
        var w = BitWriter()
        w.writeCode(0b101, length: 3)
        w.writeBits(0, count: 5)
        let bytes = w.finalized()
        // Bits written, LSB-first into the byte: 1,0,1,0,0,0,0,0
        // Byte = 0b00000101 = 0x05.
        XCTAssertEqual(bytes, [0x05])
        var r = BitReader(bytes)
        // The decoder reads a 3-bit code MSB-first: first bit read is the top.
        XCTAssertEqual(try r.readBits(3), 0b101)
    }

    /// A stored block header (bfinal, btype, LEN, NLEN) written by the writer
    /// must be read back by the reader in the order the decoder expects.
    func testStoredBlockHeader_RFC1951_Section323() throws {
        let len = 100
        var w = BitWriter()
        w.writeBits(1, count: 1)            // bfinal
        w.writeBits(0, count: 2)            // btype = stored
        w.writeBits(len, count: 16)         // LEN, LSB-first
        w.writeBits(~len & 0xFFFF, count: 16) // NLEN, LSB-first
        let bytes = w.finalized()
        var r = BitReader(bytes)
        XCTAssertEqual(try r.readBits(1), 1)
        XCTAssertEqual(try r.readBits(2), 0)
        XCTAssertEqual(try r.readBitsLSB(16), UInt32(len))
        XCTAssertEqual(try r.readBitsLSB(16), UInt32(~len & 0xFFFF))
    }

    /// The bit count and byte count must track the partial byte correctly.
    func testBitAndByteCount() {
        var w = BitWriter()
        w.writeBits(0xFF, count: 8)
        XCTAssertEqual(w.byteCount, 1)
        XCTAssertEqual(w.bitCountWritten, 8)
        w.writeBits(0, count: 3)
        XCTAssertEqual(w.byteCount, 1)
        XCTAssertEqual(w.bitCountWritten, 11)
        XCTAssertEqual(w.finalized().count, 2)
    }
}
