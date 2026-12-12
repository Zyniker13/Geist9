/// The fixed DEFLATE code tables and the length/distance base tables,
/// shared by the decoders and the encoder (RFC 1951 sections 3.2.5...3.2.7).
///
/// These live in their own file to keep `Inflate.swift` under the 400-line
/// cap; they are plain data with no behavior of their own.
extension Inflate {
    /// Code lengths for the fixed literal/length alphabet (RFC 1951 section
    /// 3.2.6).
    static let fixedLiteralLengths: [Int] = {
        var l = [Int](repeating: 0, count: 288)
        for s in 0...143 { l[s] = 8 }
        for s in 144...255 { l[s] = 9 }
        for s in 256...279 { l[s] = 7 }
        for s in 280...287 { l[s] = 8 }
        return l
    }()

    /// Code lengths for the fixed distance alphabet, all 5 bits (RFC 1951
    /// section 3.2.6).
    static let fixedDistanceLengths: [Int] = {
        var l = [Int](repeating: 0, count: 30)
        for s in 0...29 { l[s] = 5 }
        return l
    }()

    /// The order in which code-length code lengths are stored (RFC 1951
    /// section 3.2.7).
    static let codeLengthOrder = [
        16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15,
    ]

    /// (base length, extra bits) for length codes 257...285 (29 entries).
    /// RFC 1951 section 3.2.5.
    static let lengthBase: [(Int, Int)] = [
        (3, 0), (4, 0), (5, 0), (6, 0), (7, 0), (8, 0), (9, 0), (10, 0),
        (11, 1), (13, 1), (15, 1), (17, 1), (19, 2), (23, 2), (27, 2), (31, 2),
        (35, 3), (43, 3), (51, 3), (59, 3), (67, 4), (83, 4), (99, 4), (115, 4),
        (131, 5), (163, 5), (195, 5), (227, 5), (258, 0),
    ]

    /// (base distance, extra bits) for distance codes 0...29.
    /// RFC 1951 section 3.2.5.
    static let distanceBase: [(Int, Int)] = [
        (1, 0), (2, 0), (3, 0), (4, 0), (5, 1), (7, 1), (9, 2), (13, 2),
        (17, 3), (25, 3), (33, 4), (49, 4), (65, 5), (97, 5), (129, 6), (193, 6),
        (257, 7), (385, 7), (513, 8), (769, 8), (1025, 9), (1537, 9), (2049, 10), (3073, 10),
        (4097, 11), (6145, 11), (8193, 12), (12289, 12), (16385, 13), (24577, 13),
    ]
}