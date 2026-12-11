@testable import Deflate
import Foundation
import XCTest

final class BitReaderTests: XCTestCase {

    func testReadBitsLSBFirst() throws {
        // RFC 1951 section 3.1.1: bits are read least-significant first.
        // Byte 0xAB = 1010 1011. Bit 0 (LSB) is 1, bit 1 is 1, bit 2 is 0, ...
        var r = BitReader([0xAB])
        XCTAssertEqual(try r.readBits(1), 1)   // bit 0
        XCTAssertEqual(try r.readBits(1), 1)   // bit 1
        XCTAssertEqual(try r.readBits(1), 0)   // bit 2
        XCTAssertEqual(try r.readBits(1), 1)   // bit 3
        XCTAssertEqual(try r.readBits(1), 0)   // bit 4
        XCTAssertEqual(try r.readBits(1), 1)   // bit 5
        XCTAssertEqual(try r.readBits(1), 0)   // bit 6
        XCTAssertEqual(try r.readBits(1), 1)   // bit 7
        XCTAssertFalse(r.hasBits(1))
    }

    func testReadBitsAcrossBytes() throws {
        // Two bytes 0x00, 0x80. Bits 0-7 of the first byte are all 0. The
        // second byte 0x80 has only bit 7 set; reading its 8 bits LSB-first
        // and accumulating first-bit-as-MSB gives 0b00000001 = 1.
        var r = BitReader([0x00, 0x80])
        XCTAssertEqual(try r.readBits(8), 0)
        XCTAssertEqual(try r.readBits(8), 1)
    }

    func testFirstBitReadIsMSBOfResult() throws {
        // Reading 4 bits from 0b0000_1011 (0x0B): bits are 1,1,0,1 -> 0b1101 = 13.
        var r = BitReader([0x0B])
        XCTAssertEqual(try r.readBits(4), 0b1101)
    }

    func testAlignToByte() throws {
        var r = BitReader([0x01, 0x02])
        _ = try r.readBits(3)
        r.alignToByte()
        // After aligning, the next 8 bits are the whole second byte (0x02).
        // Reading 0x02 LSB-first and accumulating first-bit-as-MSB gives
        // 0b01000000 = 64.
        XCTAssertEqual(try r.readBits(8), 64)
    }

    func testHasBits() throws {
        var r = BitReader([0xFF, 0xFF])
        XCTAssertTrue(r.hasBits(16))
        XCTAssertFalse(r.hasBits(17))
        _ = try r.readBits(15)
        XCTAssertTrue(r.hasBits(1))
        XCTAssertFalse(r.hasBits(2))
    }

    func testReadBitsThrowsWhenOutOfBits() {
        var r = BitReader([0x00])
        XCTAssertThrowsError(try r.readBits(9))
    }
}

final class HuffmanCodeTests: XCTestCase {

    func testSingleSymbol() throws {
        // One symbol, length 1.
        let code = try HuffmanCode(codeLengths: [0, 1])
        var r = BitReader([0x00])
        XCTAssertEqual(try code.decode(&r), 1)
    }

    func testRejectsEmpty() {
        XCTAssertThrowsError(try HuffmanCode(codeLengths: [0, 0]))
    }

    func testRejectsOverSubscribed() {
        // Three codes of length 1: Kraft sum = 3 * 2^-1 = 1.5 > 1.
        // (Two 1-bit codes is valid: codewords 0 and 1.)
        XCTAssertThrowsError(try HuffmanCode(codeLengths: [1, 1, 1]))
    }

    func testRejectsIncomplete() {
        // One code of length 2: Kraft sum = 2^(2-2) = 1, but maxLen=2 so
        // 2^maxLen = 4. 1 != 4 -> incomplete.
        XCTAssertThrowsError(try HuffmanCode(codeLengths: [2, 0]))
    }

    func testRejectsLengthOutOfRange() {
        XCTAssertThrowsError(try HuffmanCode(codeLengths: [16]))
    }

    func testFixedLiteralCodes() throws {
        // The fixed literal/length code (RFC 1951 section 3.2.6):
        //   00110000-00110111: literals 0-143 (8 bits)
        //   11001000-11111111: literals 144-255 (9 bits)
        //   01110000-01111111: lengths 256-279 (7 bits)
        //   10000000-10001111: lengths 280-287 (8 bits)
        var lengths = [Int](repeating: 0, count: 288)
        for s in 0..<144 { lengths[s] = 8 }
        for s in 144..<256 { lengths[s] = 9 }
        for s in 256..<280 { lengths[s] = 7 }
        for s in 280..<288 { lengths[s] = 8 }
        let code = try HuffmanCode(codeLengths: lengths)
        // Canonical first code for length 8 is 48 (0b00110000), so literal 65
        // gets code value 48 + 65 = 113 (0b01110001). Codes are packed
        // LSB-first into the stream, so the 8 bits (MSB-first) 01110001 are
        // stored as byte 0b10001110.
        var r = BitReader([0b10001110, 0x00])
        XCTAssertEqual(try code.decode(&r), 65)
    }

    func testRFC1951Section322Example() throws {
        // RFC 1951 section 3.2.2 example: alphabet ABCD with code lengths
        // (2, 1, 3, 3). The canonical codes are A=10, B=0, C=110, D=111.
        let code = try HuffmanCode(codeLengths: [2, 1, 3, 3])
        // Pack A, B, C, D (code values 2, 0, 6, 7) LSB-first into the stream:
        // bits (LSB-first) 0,1, 0, 0,1,1, 1,1,1 -> bytes 0xd9, 0x01.
        var r = BitReader([0xd9, 0x01])
        XCTAssertEqual(try code.decode(&r), 0) // A
        XCTAssertEqual(try code.decode(&r), 1) // B
        XCTAssertEqual(try code.decode(&r), 2) // C
        XCTAssertEqual(try code.decode(&r), 3) // D
    }
}

final class ChecksumTests: XCTestCase {

    func testAdler32CheckValue() {
        // Adler-32 of "123456789" is 0x091E01DE (verified against zlib).
        let data = [UInt8]("123456789".utf8)
        XCTAssertEqual(Adler32.checksum(data), 0x091E01DE)
    }

    func testAdler32Empty() {
        XCTAssertEqual(Adler32.checksum([]), 1)
    }

    func testCRC32CheckValue() {
        // CRC-32 of "123456789" is 0xCBF43926.
        let data = [UInt8]("123456789".utf8)
        XCTAssertEqual(CRC32.checksum(data), 0xCBF43926)
    }

    func testCRC32Empty() {
        XCTAssertEqual(CRC32.checksum([]), 0)
    }

    func testChecksumsMatchZlibForFixtureInputs() throws {
        // Adler-32 and CRC-32 must match zlib's values for every fixture input.
        // Reference values computed with Python's zlib 1.2.12 (see
        // Tests/Fixtures/SOURCE.md).
        guard let dir = Bundle.module.url(forResource: "Fixtures", withExtension: nil) else {
            XCTFail("Fixtures resource not found")
            return
        }
        let inputsDir = dir.appendingPathComponent("inputs")
        let reference: [String: (adler: UInt32, crc: UInt32)] = [
            "empty": (0x00000001, 0x00000000),
            "one-byte-ff": (0x01000100, 0xFF000000),
            "one-byte": (0x00010001, 0xD202EF8D),
            "random-100k": (0x732D6C60, 0xE681353C),
            "random-1k": (0x4CB3FC61, 0x41949480),
            "run-a": (0x9FBBCDE3, 0x467ED497),
            "run-abc": (0xC65A7614, 0xE2A6AE25),
            "stored-65535": (0xED2A9ED7, 0x30BD182E),
            "stored-65536": (0x224023B0, 0xA754100E),
            "text-long": (0xC6553813, 0xA93699C2),
            "text": (0xF8A50C03, 0x6C383354),
            "window-32k+1": (0x9A665A8E, 0x86E91665),
            "window-32k": (0x3E15D421, 0xF98B18CA),
        ]
        for (name, ref) in reference {
            let path = inputsDir.appendingPathComponent("\(name).bin")
            guard let data = try? Data(contentsOf: path) else {
                XCTFail("missing fixture input \(name)")
                continue
            }
            let bytes = [UInt8](data)
            XCTAssertEqual(Adler32.checksum(bytes), ref.adler, "Adler-32 of \(name)")
            XCTAssertEqual(CRC32.checksum(bytes), ref.crc, "CRC-32 of \(name)")
        }
    }
}
