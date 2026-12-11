import Foundation

/// Length-limited Huffman code construction via the package-merge algorithm
/// (RFC 1951 section 3.2.4 requires code lengths of at most 15 bits).
///
/// Given symbol frequencies, this produces canonical code lengths that are
/// optimal subject to the maximum-length constraint. The algorithm follows
/// the package-merge method: at each of `maxLen` levels the lightest two
/// packages are merged, and an odd trailing package is carried over. A leaf's
/// code length is the number of levels at which its package is merged.
enum HuffmanBuilder {
    /// Build code lengths (1...maxLen) for the given frequencies.
    /// `frequencies[symbol]` is the count; 0 means the symbol is unused.
    static func buildLengthLimited(frequencies: [Int], maxLen: Int) -> [Int] {
        let n = frequencies.count
        var lengths = [Int](repeating: 0, count: n)
        var items: [(freq: Int, sym: Int)] = []
        for (s, f) in frequencies.enumerated() where f > 0 {
            items.append((f, s))
        }
        guard !items.isEmpty else { return lengths }
        items.sort { $0.freq < $1.freq }
        let m = items.count
        if m == 1 {
            lengths[items[0].sym] = 1
            return lengths
        }

        // A package carries its total weight and the leaf indices it holds.
        var packages: [(weight: Int, leaves: [Int])] = items.map { ($0.freq, [$0.sym]) }
        var counts = [Int](repeating: 0, count: n)

        // Merge levels 1...maxLen. At each level the packages are sorted by
        // weight; the lightest are paired and merged, and an odd trailing
        // (heaviest) package is carried over unmerged. A leaf's code length is
        // the number of levels at which it is merged. Running maxLen levels
        // (not maxLen - 1) is what makes the lengths correct: with fewer,
        // every code comes out one bit too short.
        for _ in 0 ..< maxLen {
            packages.sort { $0.weight < $1.weight }
            var next: [(weight: Int, leaves: [Int])] = []
            var i = 0
            while i < packages.count {
                if i + 1 < packages.count {
                    let a = packages[i], b = packages[i + 1]
                    let leaves = a.leaves + b.leaves
                    next.append((a.weight + b.weight, leaves))
                    for s in leaves { counts[s] += 1 }
                    i += 2
                } else {
                    next.append(packages[i])
                    i += 1
                }
            }
            packages = next
        }
        for (s, c) in counts.enumerated() where c > 0 {
            lengths[s] = min(c, maxLen)
        }
        return lengths
    }
}
