import Foundation

final class Node {
    let t: String
    let kids: [Node]
    private let f: [String: Any]

    init(_ json: [String: Any]) {
        t = json["t"] as? String ?? ""
        kids = (json["kids"] as? [[String: Any]] ?? []).map(Node.init)
        f = json.filter { $0.key != "kids" }
    }

    private init(_ node: Node, kids: [Node]) {
        t = node.t
        f = node.f
        self.kids = kids
    }

    func string(_ key: String) -> String? { f[key] as? String }
    func bool(_ key: String) -> Bool { f[key] as? Bool ?? false }
    func target(_ key: String) -> UInt32? { (f[key] as? NSNumber).flatMap { UInt32(exactly: $0.int64Value) } }

    func number(_ key: String) -> Double? {
        guard let n = f[key] as? Double, n.isFinite else { return nil }
        return n
    }

    func length(_ key: String) -> CGFloat? { number(key).map { CGFloat(max(0, $0)) } }

    var label: String { string("label") ?? "" }
    var options: [String] { f["options"] as? [String] ?? [] }

    // Keeping unchanged nodes by identity lets SwiftUI skip them.
    func reusing(_ old: Node?) -> Node {
        guard let old, old.t == t else { return self }
        let merged = kids.enumerated().map { i, kid in
            kid.reusing(i < old.kids.count ? old.kids[i] : nil)
        }
        let same = merged.count == old.kids.count && zip(merged, old.kids).allSatisfy { $0 === $1 }
        return same && NSDictionary(dictionary: f).isEqual(to: old.f) ? old : Node(self, kids: merged)
    }

    func at(_ path: [Int]) -> Node? {
        path.reduce(self as Node?) { node, i in
            node.flatMap { i < $0.kids.count ? $0.kids[i] : nil }
        }
    }
}
