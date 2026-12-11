import XCTest
import Deflate

/// Benchmark compress and decompress throughput on generated mixed data,
/// next to the same run of Python's zlib (scripts/bench-zlib.py).
///
/// The data recipe must match scripts/bench-zlib.py exactly:
///   - `size` bytes total (50 MiB full, 1 MiB quick)
///   - first third: the 44-byte string
///     "The quick brown fox jumps over the lazy dog. " repeated
///   - second third: words drawn from a fixed vocabulary of 300 English words,
///     picked by xorshift32 with seed 0x5EED (word index = state % 300), so
///     repeats are long, overlapping, and at many distances
///   - last third: xorshift32 with seed 0x5EED, 4 bytes per round, big-endian
///
/// Both compress and decompress are reported in uncompressed MiB/s (both
/// divide by the uncompressed size), so the two columns measure the same
/// thing and the two scripts are directly comparable.
///
/// The test runs only when BENCH_QUICK=1 (1 MiB) or BENCH_FULL=1 (50 MiB)
/// is set, so a plain `swift test` stays fast. scripts/check.sh sets
/// BENCH_QUICK=1.
final class BenchmarkTests: XCTestCase {
    func testBenchmarkCompressDecompress_RFC1951_Section324() throws {
        let env = ProcessInfo.processInfo.environment
        let quick = env["BENCH_QUICK"] != nil
        let full = env["BENCH_FULL"] != nil
        guard quick || full else {
            print("skip: set BENCH_QUICK=1 (1 MiB) or BENCH_FULL=1 (50 MiB)")
            return
        }
        let size = quick ? 1024 * 1024 : 50 * 1024 * 1024
        let data = makeMixedData(size: size)
        print("swift-deflate benchmark, \(size / (1024 * 1024)) MiB mixed data")
        for level in [1, 6, 9] {
            let t0 = Date()
            let comp = try Deflate.deflate(data, level: level, wrapper: .zlib)
            let t1 = Date()
            let tc = t1.timeIntervalSince(t0)
            let t2 = Date()
            let out = try Deflate.inflate(comp, wrapper: .zlib)
            let t3 = Date()
            let td = t3.timeIntervalSince(t2)
            XCTAssertEqual(out, data, "round trip at level \(level)")
            let compMiBs = Double(size) / tc / 1048576
            let decompMiBs = Double(size) / td / 1048576
            print("level \(level): compress \(String(format: "%.1f", compMiBs)) MiB/s (\(data.count) -> \(comp.count) bytes), decompress \(String(format: "%.1f", decompMiBs)) MiB/s")
        }
    }
}

/// First third repeated text, second third words from a fixed vocabulary
/// (picked by xorshift32, seed 0x5EED), last third xorshift32
/// (seed 0x5EED, 4 bytes/round, big-endian).
/// Must match scripts/bench-zlib.py make_data exactly.
func makeMixedData(size: Int) -> [UInt8] {
    let text = Array("The quick brown fox jumps over the lazy dog. ".utf8)
    let p1 = size / 3
    let p2 = size / 3
    let p3 = size - p1 - p2
    var data = [UInt8]()
    data.reserveCapacity(size)
    // first third: repeated text
    for i in 0 ..< p1 {
        data.append(text[i % text.count])
    }
    // second third: words from the vocabulary, picked by xorshift32
    var state: UInt32 = 0x5EED
    while data.count < p1 + p2 {
        state ^= (state << 13)
        state ^= state >> 17
        state ^= (state << 5)
        let word = VOCAB[Int(state % 300)]
        for b in word.utf8 {
            data.append(b)
        }
    }
    data.removeLast(data.count - (p1 + p2))
    // last third: xorshift32
    state = 0x5EED
    while data.count < size {
        state ^= (state << 13)
        state ^= state >> 17
        state ^= (state << 5)
        data.append(UInt8((state >> 24) & 0xFF))
        data.append(UInt8((state >> 16) & 0xFF))
        data.append(UInt8((state >> 8) & 0xFF))
        data.append(UInt8(state & 0xFF))
    }
    data.removeLast(data.count - size)
    return data
}

/// Fixed vocabulary of 300 common English words, identical to
/// scripts/bench-zlib.py. Order matters: the word index is state % 300, so
/// both scripts must list the words in the same order.
let VOCAB: [String] = [
    "the", "be", "to", "of", "and", "a", "in", "that", "have", "it",
    "for", "not", "on", "with", "he", "as", "you", "do", "at", "this",
    "but", "his", "by", "from", "they", "we", "say", "her", "she", "or",
    "an", "will", "my", "one", "all", "would", "there", "their", "what", "so",
    "up", "out", "if", "about", "who", "get", "which", "go", "me", "when",
    "make", "can", "like", "time", "no", "just", "him", "know", "take", "people",
    "into", "year", "your", "good", "some", "could", "them", "see", "other", "than",
    "then", "now", "look", "only", "come", "its", "over", "think", "also", "back",
    "after", "use", "two", "how", "our", "work", "first", "well", "way", "even",
    "new", "want", "because", "any", "these", "give", "day", "most", "us", "man",
    "great", "water", "little", "old", "big", "small", "large", "next", "early", "young",
    "few", "public", "same", "another", "must", "state", "high", "each", "right", "far",
    "night", "life", "world", "house", "school", "family", "friend", "hand", "part", "place",
    "case", "week", "company", "system", "program", "question", "government", "number", "point", "type",
    "line", "end", "member", "air", "car", "money", "story", "fact", "month", "lot",
    "study", "book", "eye", "job", "word", "business", "issue", "side", "kind", "head",
    "black", "white", "red", "blue", "green", "yellow", "brown", "pink", "purple", "orange",
    "gray", "light", "dark", "hot", "cold", "warm", "cool", "fast", "slow", "quick",
    "easy", "hard", "strong", "weak", "tall", "deep", "wide", "narrow", "long", "thick",
    "thin", "heavy", "full", "empty", "open", "close", "start", "stop", "begin", "move",
    "run", "walk", "jump", "fly", "swim", "drive", "ride", "sit", "stand", "lie",
    "sleep", "wake", "eat", "drink", "read", "write", "speak", "talk", "listen", "hear",
    "watch", "feel", "touch", "taste", "smell", "learn", "understand", "remember", "forget", "believe",
    "hope", "wish", "need", "love", "hate", "fear", "enjoy", "prefer", "choose", "decide",
    "plan", "prepare", "build", "create", "design", "fix", "repair", "break", "turn", "push",
    "pull", "lift", "carry", "hold", "keep", "save", "spend", "pay", "buy", "sell",
    "send", "bring", "lead", "follow", "reach", "pass", "cross", "enter", "leave", "arrive",
    "stay", "remain", "change", "grow", "develop", "improve", "increase", "decrease", "share", "divide",
    "count", "measure", "compare", "connect", "separate", "combine", "mix", "sort", "order", "arrange",
    "fill", "cover", "hide", "show", "reveal", "protect", "defend", "attack", "fight", "win",
]
