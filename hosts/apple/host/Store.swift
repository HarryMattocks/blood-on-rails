import Foundation
import Observation

@MainActor @Observable
final class Store {
    private(set) var tree: Node?
    private(set) var title = ""
    // Controls watch this to fall back to the core's value when it refuses an edit.
    private(set) var revision = 0
    @ObservationIgnored private var state = Data()

    init() {
        if let saved = Saved.load(), let frame = Core.step(saved, Core.redraw, ""), frame.persist {
            show(frame, effects: false)
        } else if let frame = Core.start() {
            show(frame, effects: true)
        }
    }

    // The view may be a frame behind, so the handler number is read from the current tree.
    func fire(_ path: [Int], _ seen: Node, _ key: String = "on", _ value: String = "") {
        guard let node = tree?.at(path), node.t == seen.t, node.label == seen.label,
              let target = node.target(key) else { return }
        send(target, value)
    }

    func send(_ target: UInt32, _ value: String) {
        if let frame = Core.step(state, target, value) {
            show(frame, effects: true)
        } else {
            revision += 1
        }
    }

    private func show(_ frame: Frame, effects: Bool) {
        state = frame.state
        tree = frame.tree.reusing(tree)
        title = frame.title ?? ""
        revision += 1
        Saved.store(frame.persist ? state : nil)
        guard effects, !frame.fx.isEmpty else { return }
        nonisolated(unsafe) let fx = frame.fx
        DispatchQueue.main.async {
            MainActor.assumeIsolated { fx.forEach { Effects.run($0, self) } }
        }
    }
}

enum Saved {
    private static let id = Bundle.main.bundleIdentifier ?? "bor"

    #if os(tvOS)
    // Apple TV apps have no durable files, only about 500 KB of defaults.
    private static let limit = 400_000
    private static let key = "bor.state"
    #endif

    private static var file: URL {
        #if os(tvOS)
        let root = URL.cachesDirectory
        #else
        let root = URL.applicationSupportDirectory
        #endif
        return root.appending(path: id, directoryHint: .isDirectory).appending(path: "state.bin")
    }

    static func load() -> Data? {
        #if os(tvOS)
        if let data = UserDefaults.standard.data(forKey: key) { return data }
        #endif
        return try? Data(contentsOf: file)
    }

    static func store(_ data: Data?) {
        #if os(tvOS)
        let small = data.flatMap { $0.count <= limit ? $0 : nil }
        UserDefaults.standard.set(small, forKey: key)
        if data == nil || small != nil {
            try? FileManager.default.removeItem(at: file)
            return
        }
        #endif
        guard let data else {
            try? FileManager.default.removeItem(at: file)
            return
        }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
        } catch {
            log.error("could not save state: \(error.localizedDescription, privacy: .public)")
        }
    }
}
