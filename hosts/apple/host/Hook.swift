#if DEBUG
import Foundation

// BOR_FIRE="More;New todo=milk;New todo!=milk;tabs=Form" fires controls by label (or type); `!` means submit.
@MainActor
enum Hook {
    static func run(_ store: Store) async {
        let env = ProcessInfo.processInfo.environment
        for item in (env["BOR_FIRE"] ?? "").split(separator: ";") {
            try? await Task.sleep(for: .milliseconds(500))
            let parts = item.split(separator: "=", maxSplits: 1).map(String.init)
            let submit = parts[0].hasSuffix("!")
            let name = submit ? String(parts[0].dropLast()) : parts[0]
            guard let root = store.tree, let (path, node) = find(name, root, []) else {
                print("hook: no \(name)")
                continue
            }
            store.fire(path, node, submit ? "submit" : "on", parts.count > 1 ? parts[1] : "")
        }
    }

    private static func find(_ name: String, _ node: Node, _ path: [Int]) -> ([Int], Node)? {
        if node.target("on") != nil, node.label == name || node.t == name { return (path, node) }
        for (i, kid) in node.kids.enumerated() {
            if let hit = find(name, kid, path + [i]) { return hit }
        }
        return nil
    }
}
#endif
