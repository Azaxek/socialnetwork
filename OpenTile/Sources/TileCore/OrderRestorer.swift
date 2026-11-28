import Foundation

/// Puts windows back in the order they had before OpenTile (or the Mac) restarted.
public enum OrderRestorer {
    /// Sorts `items` by their position in `saved` (a list of keys such as
    /// "bundle.id|Window title"). Duplicate keys are matched in order. Items that
    /// were not saved go last, ordered by `fallback` (e.g. their current x position).
    public static func order<T>(
        _ items: [T], key: (T) -> String, fallback: (T) -> Double, saved: [String]
    ) -> [T] {
        var positions: [String: [Int]] = [:]
        for (i, k) in saved.enumerated() { positions[k, default: []].append(i) }

        // Assign saved positions to items, earliest fallback first, so two windows with
        // the same key keep their left-to-right order.
        let byFallback = items.enumerated().sorted { fallback($0.element) < fallback($1.element) }
        var rank: [Int: Double] = [:]
        for (index, item) in byFallback {
            let k = key(item)
            if var list = positions[k], !list.isEmpty {
                rank[index] = Double(list.removeFirst())
                positions[k] = list
            }
        }

        return items.enumerated().sorted { a, b in
            switch (rank[a.offset], rank[b.offset]) {
            case let (ra?, rb?): return ra < rb
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil):
                let fa = fallback(a.element), fb = fallback(b.element)
                return fa != fb ? fa < fb : a.offset < b.offset
            }
        }.map(\.element)
    }
}
