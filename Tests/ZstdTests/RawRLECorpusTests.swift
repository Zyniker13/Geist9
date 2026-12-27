import XCTest
@testable import Zstd

/// Decodes every corpus frame that uses only raw and RLE blocks (M1).
///
/// The scan is done in Swift so the test is self-contained: it walks the
/// corpus directory in the test bundle, parses each frame's block headers,
/// and decodes the frames whose blocks are all raw or RLE. Every decoded
/// frame must equal the committed decoded content next to it.
final class RawRLECorpusTests: XCTestCase {
    /// The corpus directory inside the test bundle.
    private var corpusURL: URL? {
        Bundle.module.url(forResource: "Conformance/corpus", withExtension: nil)
    }

    func testRawRLECorpusFramesDecode() throws {
        guard let corpus = corpusURL else {
            throw XCTSkip("corpus not found in bundle")
        }

        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: corpus,
                                            includingPropertiesForKeys: nil) else {
            throw XCTSkip("cannot enumerate corpus")
        }

        var decoded = 0
        var skipped = 0
        var failed: [String] = []
        var rawRLEOnly = true

        for case let url as URL in enumerator {
            guard url.pathExtension == "zst" else { continue }
            // The dictionary frames need a dictionary to decode, which is M2
            // work; skip them here.
            guard !url.path.contains("/dict/") else { continue }
            let data = (try? Data(contentsOf: url)) ?? Data()
            let bytes = [UInt8](data)
            rawRLEOnly = true

            // Walk every frame in the file: skippable frames are skipped,
            // regular frames have their blocks walked. The file is raw/RLE
            // only when every block of every frame is raw or RLE.
            var pos = 0
            var framesSeen = 0
            while pos < bytes.count {
                // Skip skippable frames.
                while pos + 8 <= bytes.count {
                    let magic = UInt32(bytes[pos]) | (UInt32(bytes[pos + 1]) << 8) |
                                (UInt32(bytes[pos + 2]) << 16) | (UInt32(bytes[pos + 3]) << 24)
                    if (magic & 0xFFFFFFF0) == 0x184D2A50 {
                        let size = Int(UInt32(bytes[pos + 4]) | (UInt32(bytes[pos + 5]) << 8) |
                                       (UInt32(bytes[pos + 6]) << 16) | (UInt32(bytes[pos + 7]) << 24))
                        pos += 8 + size
                    } else {
                        break
                    }
                }
                if pos >= bytes.count { break }
                framesSeen += 1
                if pos + 4 > bytes.count { rawRLEOnly = false; break }
                guard bytes[pos] == 0x28, bytes[pos + 1] == 0xB5,
                      bytes[pos + 2] == 0x2F, bytes[pos + 3] == 0xFD else {
                    rawRLEOnly = false
                    break
                }
                pos += 4
                if pos >= bytes.count { rawRLEOnly = false; break }
                let descriptor = bytes[pos]; pos += 1
                // The descriptor layout matches the decoder: bits 0-1 dictionary
                // ID size code, bit 2 checksum, bit 3 reserved, bit 5 single
                // segment, bits 6-7 frame content size code.
                if (descriptor & 0x08) != 0 { rawRLEOnly = false; break }
                let singleSegment = ((descriptor >> 5) & 1) != 0
                if !singleSegment {
                    if pos >= bytes.count { rawRLEOnly = false; break }
                    pos += 1 // window descriptor
                }
                let dictSizes = [0, 1, 2, 4]
                pos += dictSizes[Int(descriptor & 0x03)]
                let fcsCode = Int(descriptor >> 6)
                let fcsSizes = [0, 2, 4, 8]
                if singleSegment {
                    if fcsCode == 0 {
                        pos += 1
                    } else {
                        pos += fcsSizes[fcsCode]
                    }
                } else if fcsCode != 0 {
                    pos += fcsSizes[fcsCode]
                }
                // Walk the blocks of this frame.
                var frameComplete = false
                while pos + 3 <= bytes.count {
                    let header = UInt32(bytes[pos]) | (UInt32(bytes[pos + 1]) << 8) |
                                 (UInt32(bytes[pos + 2]) << 16)
                    pos += 3
                    let last = (header & 1) != 0
                    let blockType = Int((header >> 1) & 3)
                    let size = Int(header >> 3)
                    switch blockType {
                    case 0:
                        if pos + size > bytes.count { rawRLEOnly = false } else { pos += size }
                    case 1:
                        if pos + 1 > bytes.count { rawRLEOnly = false } else { pos += 1 }
                    default:
                        rawRLEOnly = false
                    }
                    if !rawRLEOnly { break }
                    if last { frameComplete = true; break }
                }
                if !rawRLEOnly { break }
                if !frameComplete { rawRLEOnly = false; break }
                // Skip the checksum if present.
                if ((descriptor >> 2) & 1) != 0 { pos += 4 }
            }
            if framesSeen == 0 { rawRLEOnly = false }

            if !rawRLEOnly {
                skipped += 1
                continue
            }

            // Decode and compare with the committed content.
            var decoder = ZstdDecoder(bytes)
            do {
                let output = try decoder.decode()
                let contentPath = url.deletingPathExtension()
                if let content = try? Data(contentsOf: contentPath) {
                    if [UInt8](content) != output {
                        failed.append(url.lastPathComponent)
                    } else {
                        decoded += 1
                    }
                } else {
                    failed.append(url.lastPathComponent + " (no content)")
                }
            } catch {
                failed.append(url.lastPathComponent + " (\(error))")
            }
        }

        XCTAssertGreaterThan(decoded, 0, "no raw/RLE frames decoded")
        XCTAssertEqual(failed, [], "frames that failed to decode: \(failed.prefix(10))")
        print("Raw/RLE corpus: \(decoded) decoded, \(skipped) skipped (compressed blocks)")
    }

    /// The reference file rle-first-block.zst uses only RLE blocks, so the
    /// M1 decoder must read it. Its decoded content is produced by the
    /// reference tool.
    func testReferenceRLEFileDecodes() throws {
        let path = "vendor/zstd/tests/golden-decompression/rle-first-block.zst"
        guard let data = FileManager.default.contents(atPath: path) else {
            throw XCTSkip("reference file not found")
        }
        var decoder = ZstdDecoder([UInt8](data))
        let output = try decoder.decode()
        // The reference tool decodes it to a run of bytes; check it is not
        // empty and that every byte is the same (an RLE-only frame).
        XCTAssertGreaterThan(output.count, 0)
        XCTAssertTrue(output.allSatisfy { $0 == output[0] }, "RLE-only frame decoded to mixed bytes")
        print("reference rle-first-block: \(output.count) bytes of 0x\(String(output[0], radix: 16))")
    }
}
