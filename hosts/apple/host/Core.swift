import Foundation
import os

let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "bor", category: "host")

struct Frame {
    var state: Data
    var title: String?
    var persist: Bool
    var tree: Node
    var fx: [[String: Any]]
}

@MainActor
enum Core {
    static let redraw: UInt32 = 4_294_967_295
    private static var buffer = [UInt8](repeating: 0, count: 64 * 1024)

    static func start() -> Frame? {
        let (now, tz, seed) = clock()
        return call { bor_start(now, tz, seed, $0, $1) }
    }

    static func step(_ state: Data, _ target: UInt32, _ value: String) -> Frame? {
        let (now, tz, seed) = clock()
        return [UInt8](state).withUnsafeBufferPointer { s in
            Array(value.utf8).withUnsafeBufferPointer { v in
                call { bor_step(s.isEmpty ? nil : s.baseAddress, s.count, target,
                                v.isEmpty ? nil : v.baseAddress, v.count, now, tz, seed, $0, $1) }
            }
        }
    }

    private static func clock() -> (UInt64, Int32, UInt64) {
        (UInt64(max(0, Date().timeIntervalSince1970 * 1000)),
         Int32(TimeZone.current.secondsFromGMT() / 60),
         UInt64.random(in: .min ... .max))
    }

    private static func call(_ body: (UnsafeMutablePointer<UInt8>, Int) -> UInt64) -> Frame? {
        while true {
            let n = buffer.withUnsafeMutableBufferPointer { Int(clamping: body($0.baseAddress!, $0.count)) }
            if n == 0 {
                let why = blood_last_trap_msg().map { String(cString: $0) } ?? "unknown"
                log.error("core trapped: \(why, privacy: .public)")
                return nil
            }
            if n <= buffer.count { return parse(n) }
            buffer = [UInt8](repeating: 0, count: n)
        }
    }

    private static func parse(_ n: Int) -> Frame? {
        guard n >= 4 else { return bad("short frame") }
        let len = (0..<4).reduce(0) { $0 | Int(buffer[$1]) << (8 * $1) }
        guard len <= n - 4 else { return bad("state length") }
        guard let json = try? JSONSerialization.jsonObject(with: Data(buffer[(4 + len)..<n])) as? [String: Any],
              let tree = json["tree"] as? [String: Any] else { return bad("JSON") }
        return Frame(state: Data(buffer[4..<(4 + len)]),
                     title: json["title"] as? String,
                     persist: json["persist"] as? Bool ?? false,
                     tree: Node(tree),
                     fx: json["fx"] as? [[String: Any]] ?? [])
    }

    private static func bad(_ what: String) -> Frame? {
        log.error("core sent a bad frame: \(what, privacy: .public)")
        return nil
    }
}
